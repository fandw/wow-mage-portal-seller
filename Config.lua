-- Pure saved-variable helpers: how shipped defaults reach MagePortalSellerDB.
-- MUST NOT reference any WoW global: this file is unit-tested outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local Config = {}
MagePortalSeller.Config = Config

-- Every word list. Copied wholesale when absent and NEVER merged key-by-key
-- or refreshed: indices shift on removal, so a merge would resurrect a
-- deleted term on the next login, and a refresh would throw away what the
-- seller typed on the options screen. Shipped changes to these lists reach
-- an existing install only through the options screen's reset buttons.
local userOwnedListKeys = {
    subjectKeywords = true,
    buyMarkers = true,
    watchedChannelPrefixes = true,
    vetoTerms = true,
    weakBlockTerms = true,
    quickWhispers = true,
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

-- One-time move for databases saved before the rename: the list that was
-- called vetoTerms (wts, sell, ...) is now weakBlockTerms, and vetoTerms is
-- a new list that beats buy markers. Left in place, the old terms would
-- start blocking every buyer who types "anyone selling port". Must run
-- before BackfillDefaults, which would otherwise fill weakBlockTerms first.
function Config.MigrateVetoToWeakBlock(target)
    if target.weakBlockTerms == nil and type(target.vetoTerms) == "table" then
        target.weakBlockTerms = target.vetoTerms
        target.vetoTerms = nil
    end
end

-- Fills in settings the saved database is missing, leaving existing values
-- alone, so adding a setting in a later version needs no variable wipe.
-- Runs on every load, not just the first.
function Config.BackfillDefaults(target, source)
    for key, value in pairs(source) do
        if userOwnedListKeys[key] then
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

-- Turns the text of an options-screen list box into a word list: one term
-- per line, trimmed and lowercased, blank lines and repeats dropped. The
-- matcher lowercases chat before comparing, so an uppercase term would
-- never match anything.
function Config.ParseTermList(text)
    local terms = {}
    local alreadyAdded = {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local term = line:match("^%s*(.-)%s*$"):lower()
        if term ~= "" and not alreadyAdded[term] then
            alreadyAdded[term] = true
            terms[#terms + 1] = term
        end
    end
    return terms
end

-- Turns the quick whispers box into a sentence list: one sentence per line,
-- trimmed, blank lines and exact repeats dropped. Unlike ParseTermList it
-- keeps case and punctuation, because each line is whispered as typed.
function Config.ParseSentenceList(text)
    local sentences = {}
    local alreadyAdded = {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local sentence = line:match("^%s*(.-)%s*$")
        if sentence ~= "" and not alreadyAdded[sentence] then
            alreadyAdded[sentence] = true
            sentences[#sentences + 1] = sentence
        end
    end
    return sentences
end

-- The reverse of ParseTermList, for filling a list box.
function Config.FormatTermList(terms)
    return table.concat(terms, "\n")
end

-- Reads a whole number typed into an options-screen box. Returns the number,
-- or nil and a reason the seller can read. maximum may be nil for no upper
-- bound. "1e999" parses to infinity, which would pass every bound check, so
-- it is rejected with the fractions.
function Config.ParseBoundedInteger(text, minimum, maximum)
    local number = tonumber(text)
    if not number or number ~= math.floor(number) or number == math.huge then
        return nil, "not a whole number"
    end
    if number < minimum then
        return nil, "must be at least " .. minimum
    end
    if maximum and number > maximum then
        return nil, "must be at most " .. maximum
    end
    return number
end

return Config
