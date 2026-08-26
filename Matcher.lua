-- Pure text classification for portal-buy requests.
-- MUST NOT reference any WoW global: this file is unit-tested outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local Matcher = {}
MagePortalSeller.Matcher = Matcher

-- The word lists shipped as defaults. Core copies these into SavedVariables,
-- and the offline tests run against these exact lists rather than fixtures.
Matcher.defaultLists = {
    subjectKeywords = { "portal", "portals", "port", "ports", "prt", "prts" },
    buyMarkers = {},
    vetoTerms = {
        "wts", "s>", "sell", "for sale", "portals up", "port up",
        "offering", "dark portal", "portal room", "recruiting",
    },
}

-- True when the text contains any subject token as a whole word.
-- The %f frontier patterns are what stop "important" and "teleporter"
-- from registering as portal requests.
function Matcher.HasSubjectToken(loweredText, subjectKeywords)
    for _, token in ipairs(subjectKeywords) do
        if loweredText:find("%f[%a]" .. token .. "%f[%A]") then
            return true
        end
    end
    return false
end

-- Returns the first term found as a plain substring, or nil.
-- Plain search, never patterns: "s>" and any term the user adds containing
-- "-", "%", "(" or "." would otherwise be misparsed as a Lua pattern.
function Matcher.FindPlainTerm(loweredText, terms)
    for _, term in ipairs(terms) do
        if loweredText:find(term, 1, true) then
            return term
        end
    end
    return nil
end

-- Returns matched, reason, confidence for one line of chat text.
-- lists is any table carrying subjectKeywords, buyMarkers and vetoTerms.
function Matcher.Evaluate(text, lists)
    local loweredText = text:lower()

    if not Matcher.HasSubjectToken(loweredText, lists.subjectKeywords) then
        return false, "no-subject", "weak"
    end

    local vetoTerm = Matcher.FindPlainTerm(loweredText, lists.vetoTerms)
    if vetoTerm then
        return false, "veto:" .. vetoTerm, "weak"
    end

    return true, "loose-subject", "weak"
end

return Matcher
