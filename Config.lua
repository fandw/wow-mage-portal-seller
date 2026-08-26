-- Pure saved-variable helpers: how shipped defaults reach MagePortalSellerDB.
-- MUST NOT reference any WoW global: this file is unit-tested outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local Config = {}
MagePortalSeller.Config = Config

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
function Config.CopyArray(source)
    local copy = {}
    for index = 1, #source do
        copy[index] = source[index]
    end
    return copy
end

-- Fills in settings the saved database is missing, leaving existing values
-- alone, so adding a setting in a later version needs no variable wipe.
function Config.BackfillDefaults(target, source)
    for key, value in pairs(source) do
        if atomicListKeys[key] then
            if type(target[key]) ~= "table" then
                target[key] = Config.CopyArray(value)
            end
        elseif type(value) == "table" then
            if type(target[key]) ~= "table" then
                target[key] = {}
            end
            Config.BackfillDefaults(target[key], value)
        elseif target[key] == nil then
            target[key] = value
        end
    end
end

return Config
