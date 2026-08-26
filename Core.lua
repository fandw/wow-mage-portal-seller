local addonName, MagePortalSeller = ...
local Matcher = MagePortalSeller.Matcher

-- Settings copied into MagePortalSellerDB the first time the addon loads.
-- alertSoundId has been verified in-game: see Task 8 for the probe results.
local defaultSettings = {
    enabled = true,
    inviteCooldownSeconds = 300,
    maxInvitesPerMinute = 6,
    alertSoundId = SOUNDKIT.IG_QUEST_LIST_COMPLETE,
    sources = { channel = true, say = true, yell = true, whisper = true },
    watchedChannelPrefixes = { "trade", "general", "lookingforgroup" },
    subjectKeywords = Matcher.defaultLists.subjectKeywords,
    buyMarkers = Matcher.defaultLists.buyMarkers,
    vetoTerms = Matcher.defaultLists.vetoTerms,
}

-- Settings that are user-edited arrays. They are copied wholesale when absent
-- and NEVER merged key-by-key: array indices shift when an entry is removed,
-- so a merge would silently resurrect a deleted veto term on the next login.
local atomicListKeys = {
    watchedChannelPrefixes = true,
    subjectKeywords = true,
    buyMarkers = true,
    vetoTerms = true,
}

-- Returns a shallow copy of an array, so edits to the DB never mutate the
-- defaults table that Matcher also hands to the test suite.
local function CopyArray(source)
    local copy = {}
    for index = 1, #source do
        copy[index] = source[index]
    end
    return copy
end

-- Fills in settings the saved database is missing, leaving existing values
-- alone, so adding a setting in a later version needs no variable wipe.
local function BackfillDefaults(target, source)
    for key, value in pairs(source) do
        if atomicListKeys[key] then
            if type(target[key]) ~= "table" then
                target[key] = CopyArray(value)
            end
        elseif type(value) == "table" then
            if type(target[key]) ~= "table" then
                target[key] = {}
            end
            BackfillDefaults(target[key], value)
        elseif target[key] == nil then
            target[key] = value
        end
    end
end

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
local function IsGroupUnavailable(shortName)
    if IsInRaid() then return true end
    if GetNumGroupMembers() >= 5 then return true end
    for memberIndex = 1, 4 do
        local memberName = UnitName("party" .. memberIndex)
        if memberName and memberName:lower() == shortName:lower() then
            return true
        end
    end
    return false
end

-- Runs the matcher on one message and, if it matches and every guard passes,
-- invites the sender to the party.
local function HandleCandidate(sourceKey, text, sender)
    local db = MagePortalSellerDB
    if not db.enabled then return end
    if not db.sources[sourceKey] then return end
    if not text or not sender then return end

    local shortName = StripRealm(sender)
    if shortName:lower() == UnitName("player"):lower() then return end

    local matched, reason, confidence = Matcher.Evaluate(text, db)
    if not matched then return end

    local now = GetTime()
    if PruneAndCheckThrottle(shortName, now) then return end
    if IsGroupUnavailable(shortName) then return end

    C_PartyInfo.InviteUnit(sender)
    RecordInvite(shortName, now)
    PlaySound(MagePortalSellerDB.alertSoundId)
    Print(string.format("invited %s (%s/%s) via %s: %s",
        sender, reason, confidence, sourceKey, text))
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("CHAT_MSG_CHANNEL")
eventFrame:RegisterEvent("CHAT_MSG_SAY")
eventFrame:RegisterEvent("CHAT_MSG_YELL")
eventFrame:RegisterEvent("CHAT_MSG_WHISPER")
eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local loadedAddonName = ...
        if loadedAddonName ~= addonName then return end
        MagePortalSellerDB = MagePortalSellerDB or {}
        BackfillDefaults(MagePortalSellerDB, defaultSettings)
        Print("loaded. /mps for status.")
        return
    end

    local text, sender = ...
    if event == "CHAT_MSG_CHANNEL" then
        local channelBaseName = select(9, ...)
        if IsWatchedChannel(channelBaseName) then
            HandleCandidate("channel", text, sender)
        end
    elseif event == "CHAT_MSG_SAY" then
        HandleCandidate("say", text, sender)
    elseif event == "CHAT_MSG_YELL" then
        HandleCandidate("yell", text, sender)
    elseif event == "CHAT_MSG_WHISPER" then
        HandleCandidate("whisper", text, sender)
    end
end)
