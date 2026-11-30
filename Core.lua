local addonName, MagePortalSeller = ...
local Matcher = MagePortalSeller.Matcher
local Config = MagePortalSeller.Config
local GroupPolicy = MagePortalSeller.GroupPolicy
local ZonePolicy = MagePortalSeller.ZonePolicy

-- The shipped defaults. Config.BackfillDefaults merges these into
-- MagePortalSellerDB on every ADDON_LOADED, not just the first: missing keys
-- are filled in and saved values, word lists included, are left alone. See
-- Config.lua.
-- alertSoundId is the named constant; the value was verified in the live
-- client (SOUNDKIT.IG_QUEST_LIST_COMPLETE = 878).
local defaultSettings = {
    enabled = true,
    minimumSellerLevel = 60,
    minimapIconAngle = 200,
    dryRun = false,
    zoneMismatchAction = "warn",
    inviteCooldownSeconds = 300,
    maxInvitesPerMinute = 6,
    alertSoundId = SOUNDKIT.IG_QUEST_LIST_COMPLETE,
    sources = { channel = true, say = true, yell = true, whisper = true },
    watchedChannelPrefixes = { "trade", "general", "lookingforgroup" },
    subjectKeywords = Matcher.defaultLists.subjectKeywords,
    buyMarkers = Matcher.defaultLists.buyMarkers,
    vetoTerms = Matcher.defaultLists.vetoTerms,
    weakBlockTerms = Matcher.defaultLists.weakBlockTerms,
}
-- Published so the options page's reset buttons copy from the same lists
-- a fresh install gets.
MagePortalSeller.defaultSettings = defaultSettings

-- Prefixed chat output so the seller can tell our lines from everything else.
local function Print(message)
    print("|cff33ff99MPS|r " .. message)
end

-- Channel senders arrive realm-qualified ("Ebull-Nightslayer"). Character names
-- never contain a hyphen, so the first hyphen is always the realm separator.
local function StripRealm(name)
    if not name then return nil end
    return name:match("^([^%-]+)") or name
end

-- The channel base name arrives decorated with its zone, e.g. "Trade - City",
-- never a bare "Trade". An equality test against "trade" would match nothing
-- and the addon would sit silently in Trade looking like it worked.
local function IsWatchedChannel(channelBaseName)
    if not channelBaseName then return false end
    local loweredName = channelBaseName:lower()
    for _, prefix in ipairs(MagePortalSellerDB.watchedChannelPrefixes) do
        if loweredName:find(prefix, 1, true) == 1 then
            return true
        end
    end
    return false
end

-- Realm-stripped name -> GetTime() when we last invited them.
local lastInviteTimeByPlayer = {}
-- GetTime() of every invite sent recently, trimmed to a 60 second window.
local recentInviteTimes = {}
-- Realm-stripped name -> GetTime() of the invite, for buyers the addon
-- invited whose zone has not been checked yet. Players invited by hand are
-- never added, so they are never checked.
local pendingZoneCheckByPlayer = {}

-- Two throttles doing different jobs. The per-player cooldown stops one
-- persistent buyer re-spamming Trade from collecting six invites. The rate
-- limit caps the damage when the matcher misfires during a busy minute.
-- This call prunes both throttle tables as a side effect before checking.
local function PruneAndCheckThrottle(shortName, now)
    local cooldownWindow = MagePortalSellerDB.inviteCooldownSeconds
    for name, timestamp in pairs(lastInviteTimeByPlayer) do
        if now - timestamp > cooldownWindow then
            lastInviteTimeByPlayer[name] = nil
        end
    end
    if lastInviteTimeByPlayer[shortName] then return true end

    local stillRecent = {}
    for _, timestamp in ipairs(recentInviteTimes) do
        if now - timestamp <= 60 then
            stillRecent[#stillRecent + 1] = timestamp
        end
    end
    recentInviteTimes = stillRecent
    return #stillRecent >= MagePortalSellerDB.maxInvitesPerMinute
end

local function RecordInvite(shortName, now)
    lastInviteTimeByPlayer[shortName] = now
    recentInviteTimes[#recentInviteTimes + 1] = now
end

-- True when we cannot usefully invite: in a raid, party already full,
-- or this player is already grouped with us.
-- Reads the live group into the plain table GroupPolicy expects. Raid members
-- are raid1..raidN and party members are party1..party4 -- GetNumGroupMembers
-- counts the player, the party units do not, which is why only the raid branch
-- uses the count as its loop bound.
local function GatherGroupState(senderShortName)
    local inRaid = IsInRaid()
    local memberCount = GetNumGroupMembers()
    local memberNames = {}
    local unitPrefix = inRaid and "raid" or "party"
    local memberLimit = inRaid and memberCount or 4
    for memberIndex = 1, memberLimit do
        local memberName = UnitName(unitPrefix .. memberIndex)
        if memberName then
            memberNames[#memberNames + 1] = memberName
        end
    end
    return {
        inRaid = inRaid,
        canInvite = UnitIsGroupLeader("player") or UnitIsGroupAssistant("player"),
        memberCount = memberCount,
        memberNames = memberNames,
        senderShortName = senderShortName,
    }
end

-- Runs the matcher on one message and, if it matches with a buy marker and
-- every guard passes, invites the sender to the party. A loose match is only
-- printed.
-- Whether this character should be selling portals at all. Kept separate
-- from db.enabled on purpose: writing that flag false on an alt would destroy
-- the seller's own setting and fight the minimap toggle, and it would still be
-- false after they log back onto the mage. This is a live check instead.
local function IsCharacterEligible()
    local _, classFilename = UnitClass("player")
    if classFilename ~= "MAGE" then return false, "not a mage" end
    local minimumLevel = MagePortalSellerDB.minimumSellerLevel
    if UnitLevel("player") < minimumLevel then
        return false, "below level " .. minimumLevel
    end
    return true, "eligible"
end
MagePortalSeller.IsCharacterEligible = IsCharacterEligible

-- True when the chat sender is a mage. GetPlayerInfoByGUID returns nil for a
-- player the client has not cached yet; that counts as not a mage, so an
-- unknown buyer is still invited.
local function IsSenderMage(senderGuid)
    if not senderGuid or senderGuid == "" then return false end
    local _, englishClass = GetPlayerInfoByGUID(senderGuid)
    return englishClass == "MAGE"
end

-- channelBaseName is only set for the "channel" source.
local function HandleCandidate(sourceKey, text, sender, senderGuid, channelBaseName)
    local db = MagePortalSellerDB
    if not db.enabled then return end
    if not IsCharacterEligible() then return end
    if not db.sources[sourceKey] then return end
    if not text or not sender or sender == "" then return end

    local shortName = StripRealm(sender)
    if shortName:lower() == UnitName("player"):lower() then return end

    -- Whispers, the General channel and yell invite on a portal word unless
    -- vetoed. In General and yell, mages are skipped as well: there a portal
    -- word from a mage is a competing advert. Trade, LFG and say keep the
    -- full matcher.
    local isGeneralChannel = sourceKey == "channel"
        and channelBaseName:lower():find("general", 1, true) == 1
    local isPublicSubjectAndVetoSource = sourceKey == "yell" or isGeneralChannel
    local matched, reason, confidence
    if sourceKey == "whisper" or isPublicSubjectAndVetoSource then
        matched, reason, confidence = Matcher.EvaluateSubjectAndVeto(text, db)
    else
        matched, reason, confidence = Matcher.Evaluate(text, db)
    end
    if not matched then return end
    if isPublicSubjectAndVetoSource and IsSenderMage(senderGuid) then return end

    -- A loose match is a bare portal word with no buy phrase, as often a
    -- competing mage's advert as a customer. Show the exact line and let the
    -- seller decide instead of inviting blind.
    if reason == "loose-subject" then
        Print(string.format("loose match, not invited: %s via %s: %s",
            sender, sourceKey, text))
        return
    end

    local now = GetTime()
    if PruneAndCheckThrottle(shortName, now) then return end
    if not GroupPolicy.Evaluate(GatherGroupState(shortName)) then return end

    -- Dry run reports what it would have done and touches nothing else: no
    -- invite, and no throttle entry, so an evening of watching cannot run the
    -- rate limiter out and hide the next misfire.
    if db.dryRun then
        Print(string.format("[dry] would invite %s (%s/%s) via %s: %s",
            sender, reason, confidence, sourceKey, text))
        return
    end

    C_PartyInfo.InviteUnit(sender)
    RecordInvite(shortName, now)
    pendingZoneCheckByPlayer[shortName] = now
    PlaySound(MagePortalSellerDB.alertSoundId)
    Print(string.format("invited %s (%s/%s) via %s: %s",
        sender, reason, confidence, sourceKey, text))
end

-- Seconds an invited buyer stays on the zone-check list. Longer than an
-- invite stays open, so a declined or ignored invite ages out.
local PENDING_ZONE_CHECK_SECONDS = 300

-- Played on a zone mismatch; deliberately not the invite alert, so the two
-- can be told apart by ear. NOT YET VERIFIED in the live client: confirm
-- SOUNDKIT.RAID_WARNING resolves to a number (plan Task 1).
local zoneMismatchSoundId = SOUNDKIT.RAID_WARNING

-- A buyer who has just joined is listed as offline with zone "Offline", and
-- their real zone arriving does not fire GROUP_ROSTER_UPDATE (seen in game:
-- the check only resolved 20s later when another buyer joined). So while
-- anyone is pending, the check also re-runs on this timer.
local ZONE_RECHECK_INTERVAL_SECONDS = 2
-- True while a timer re-check is queued, so roster events and the timer
-- itself never stack more than one.
local isZoneRecheckScheduled = false

-- Runs on every roster change and on the re-check timer. Checks each buyer
-- the addon invited, once, when they show up in the group with a known zone,
-- and warns (or removes, per zoneMismatchAction) when that zone is not the
-- seller's.
local function CheckJoinedBuyersZones()
    local now = GetTime()
    for name, invitedAt in pairs(pendingZoneCheckByPlayer) do
        if now - invitedAt > PENDING_ZONE_CHECK_SECONDS then
            pendingZoneCheckByPlayer[name] = nil
        end
    end
    if next(pendingZoneCheckByPlayer) == nil then return end

    -- GetRaidRosterInfo lists the seller as well, which ZonePolicy ignores
    -- as never pending. NOT YET VERIFIED that it reports zones in a party,
    -- not only in a raid (plan Task 1).
    local roster = {}
    for memberIndex = 1, GetNumGroupMembers() do
        local name, _, _, _, _, _, zone, online = GetRaidRosterInfo(memberIndex)
        roster[#roster + 1] = { name = name, zone = zone, online = online }
    end

    local sellerZone = GetRealZoneText()
    local resolved, mismatched = ZonePolicy.Evaluate(
        pendingZoneCheckByPlayer, roster, sellerZone)
    for _, name in ipairs(resolved) do
        pendingZoneCheckByPlayer[name] = nil
    end
    for _, member in ipairs(mismatched) do
        PlaySound(zoneMismatchSoundId)
        Print(string.format("%s is in %s, you are in %s",
            member.name, member.zone, sellerZone))
        if MagePortalSellerDB.zoneMismatchAction == "remove" then
            -- Forever blocks UninviteUnit from event code, so the removal
            -- waits for the seller's click (ZoneRemoveButton.lua).
            MagePortalSeller.QueueZoneMismatchRemoval(member.name, member.zone)
        end
    end

    if next(pendingZoneCheckByPlayer) ~= nil and not isZoneRecheckScheduled then
        isZoneRecheckScheduled = true
        C_Timer.After(ZONE_RECHECK_INTERVAL_SECONDS, function()
            isZoneRecheckScheduled = false
            CheckJoinedBuyersZones()
        end)
    end
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("CHAT_MSG_CHANNEL")
eventFrame:RegisterEvent("CHAT_MSG_SAY")
eventFrame:RegisterEvent("CHAT_MSG_YELL")
eventFrame:RegisterEvent("CHAT_MSG_WHISPER")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local loadedAddonName = ...
        if loadedAddonName ~= addonName then return end
        MagePortalSellerDB = MagePortalSellerDB or {}
        Config.MigrateVetoToWeakBlock(MagePortalSellerDB)
        Config.BackfillDefaults(MagePortalSellerDB, defaultSettings)
        Print("loaded. /mps for status.")
        return
    end
    if event == "GROUP_ROSTER_UPDATE" then
        CheckJoinedBuyersZones()
        return
    end

    local text, sender = ...
    local senderGuid = select(12, ...)
    if event == "CHAT_MSG_CHANNEL" then
        local channelBaseName = select(9, ...)
        if IsWatchedChannel(channelBaseName) then
            HandleCandidate("channel", text, sender, senderGuid, channelBaseName)
        end
    elseif event == "CHAT_MSG_SAY" then
        HandleCandidate("say", text, sender, senderGuid)
    elseif event == "CHAT_MSG_YELL" then
        HandleCandidate("yell", text, sender, senderGuid)
    elseif event == "CHAT_MSG_WHISPER" then
        HandleCandidate("whisper", text, sender, senderGuid)
    end
end)

-- Names of the currently enabled message sources, for the status line.
local function EnabledSourceNames()
    local names = {}
    for _, sourceKey in ipairs({ "channel", "say", "yell", "whisper" }) do
        if MagePortalSellerDB.sources[sourceKey] then
            names[#names + 1] = sourceKey
        end
    end
    return names
end

-- Removes the first exact match from an array. Returns true if it removed one.
local function RemoveFromArray(array, value)
    for index = 1, #array do
        if array[index] == value then
            table.remove(array, index)
            return true
        end
    end
    return false
end

SLASH_MAGEPORTALSELLER1 = "/mps"
SlashCmdList["MAGEPORTALSELLER"] = function(input)
    local db = MagePortalSellerDB
    local command, rest = input:match("^(%S*)%s*(.-)%s*$")
    command = command:lower()

    if command == "" then
        local eligible, eligibilityReason = IsCharacterEligible()
        Print(string.format(
            "enabled=%s dry=%s eligible=%s (%s) cooldown=%ds rate=%d/min sources=%s",
            tostring(db.enabled), tostring(db.dryRun), tostring(eligible), eligibilityReason,
            db.inviteCooldownSeconds, db.maxInvitesPerMinute,
            table.concat(EnabledSourceNames(), ",")))
    elseif command == "on" then
        db.enabled = true
        MagePortalSeller.RefreshMinimapIcon()
        Print("enabled")
    elseif command == "off" then
        db.enabled = false
        MagePortalSeller.RefreshMinimapIcon()
        Print("disabled")
    elseif command == "dry" then
        local setting = rest:lower()
        if setting == "on" then
            db.dryRun = true
        elseif setting == "off" then
            db.dryRun = false
        elseif setting == "" then
            db.dryRun = not db.dryRun
        else
            Print("usage: /mps dry [on|off]")
            return
        end
        MagePortalSeller.RefreshMinimapIcon()
        Print("dry run " .. (db.dryRun and "on" or "off"))
    elseif command == "test" then
        local matched, reason, confidence = Matcher.Evaluate(rest, db)
        Print(string.format("%q -> matched=%s reason=%s confidence=%s",
            rest, tostring(matched), reason, confidence))
    elseif command == "cd" then
        -- A negative cooldown is worse than none: "now - timestamp > -1" is
        -- always true, so the prune empties the table and the throttle dies.
        local seconds = tonumber(rest)
        if seconds and seconds >= 0 then
            db.inviteCooldownSeconds = seconds
            Print("cooldown set to " .. seconds .. "s")
        else
            Print("usage: /mps cd <seconds>")
        end
    elseif command == "list" then
        Print("veto: " .. table.concat(db.vetoTerms, ", "))
        Print("weak block: " .. table.concat(db.weakBlockTerms, ", "))
    elseif command == "veto" then
        local action, term = rest:match("^(%S*)%s*(.-)%s*$")
        action = action:lower()
        term = term:lower()
        if action == "add" and term ~= "" then
            db.vetoTerms[#db.vetoTerms + 1] = term
            Print("veto added: " .. term)
        elseif action == "del" and term ~= "" then
            if RemoveFromArray(db.vetoTerms, term) then
                Print("veto removed: " .. term)
            else
                Print("not in veto list: " .. term)
            end
        else
            Print("usage: /mps veto add|del <text>")
        end
    elseif command == "weak" then
        local action, term = rest:match("^(%S*)%s*(.-)%s*$")
        action = action:lower()
        term = term:lower()
        if action == "add" and term ~= "" then
            db.weakBlockTerms[#db.weakBlockTerms + 1] = term
            Print("weak block added: " .. term)
        elseif action == "del" and term ~= "" then
            if RemoveFromArray(db.weakBlockTerms, term) then
                Print("weak block removed: " .. term)
            else
                Print("not in weak block list: " .. term)
            end
        else
            Print("usage: /mps weak add|del <text>")
        end
    elseif command == "config" then
        MagePortalSeller.OpenOptions()
    else
        Print("commands: on | off | dry [on|off] | test <text> | " ..
            "veto add|del <text> | weak add|del <text> | list | " ..
            "cd <seconds> | config")
    end
end
