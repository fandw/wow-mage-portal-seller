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

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local loadedAddonName = ...
        if loadedAddonName ~= addonName then return end
        MagePortalSellerDB = MagePortalSellerDB or {}
        BackfillDefaults(MagePortalSellerDB, defaultSettings)
        Print("loaded. /mps for status.")
        return
    end
end)
