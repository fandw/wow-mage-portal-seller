-- Pure saved-variable helpers: how shipped defaults reach MagePortalSellerDB.
-- MUST NOT reference any WoW global: this file is unit-tested outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local Config = {}
MagePortalSeller.Config = Config

-- Lists the seller edits in game. Copied wholesale when absent and NEVER
-- merged key-by-key: indices shift on removal, so a merge would resurrect a
-- deleted veto term on the next login.
local userOwnedListKeys = {
    watchedChannelPrefixes = true,
    vetoTerms = true,
}

-- Lists the seller edits in Matcher.lua, never in game. Overwritten from the
-- defaults on every load, so a shipped word-list change actually takes effect.
-- Left alone they would freeze at whatever shipped on the seller's first
-- login, and every later tuning edit to Matcher.lua would be inert.
local codeOwnedListKeys = {
    subjectKeywords = true,
    buyMarkers = true,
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
-- Runs on every load, not just the first. Code-owned lists are the one thing
-- it overwrites rather than backfills.
function Config.BackfillDefaults(target, source)
    for key, value in pairs(source) do
        if codeOwnedListKeys[key] then
            target[key] = Config.CopyArray(value)
        elseif userOwnedListKeys[key] then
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
