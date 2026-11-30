-- Pure text classification for portal-buy requests.
-- MUST NOT reference any WoW global: this file is unit-tested outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local Matcher = {}
MagePortalSeller.Matcher = Matcher

-- The word lists shipped as defaults. Config copies these into SavedVariables,
-- and the offline tests run against these exact lists rather than fixtures.
Matcher.defaultLists = {
    subjectKeywords = {
        "portal", "portals", "port", "ports", "porting", "prt", "prts",
        "teleport", "teleports",
    },
    -- Every marker is portal-adjacent. A bare "lf mage" or "any mage" reads
    -- as a group forming at the Dark Portal at least as often as a customer.
    buyMarkers = {
        "wtb", "lf port", "lf a port", "lf mage port", "lf a mage port",
        "looking for a port", "looking for port", "need port", "need a port",
        "anyone selling port", "anyone sell port", "who sells port",
        "who is selling port", "can i get a port", "any mage port",
        "any mage with a port", "any mage for a port",
        "sell me a port", "sells port", "who sell port",
    },
    -- Blocks a line outright, even one carrying a buy marker. Ships empty:
    -- what belongs here, such as the city the seller does not sell from,
    -- depends on where they stand.
    vetoTerms = {},
    -- Blocks only lines without a buy marker, which is what lets "anyone
    -- selling port" through despite containing "sell".
    weakBlockTerms = {
        "wts", "s>", "sell", "for sale", "portals up", "port up",
        "offering port", "offering ports", "dark portal", "portal room",
        "recruiting",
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

-- Returns the first term found as a plain substring starting on a word
-- boundary, or nil.
-- Plain search, never patterns: "s>" and any term the user adds containing
-- "-", "%", "(" or "." would otherwise be misparsed as a Lua pattern. The
-- boundary is therefore checked against the character before the match rather
-- than expressed in the pattern, which is what stops "any mage" firing inside
-- "many mages". Only the start is anchored: "sell" must still cover "selling".
function Matcher.FindPlainTerm(loweredText, terms)
    for _, term in ipairs(terms) do
        local searchStart = 1
        while true do
            local matchStart = loweredText:find(term, searchStart, true)
            if not matchStart then break end
            local indexBefore = matchStart - 1
            if not loweredText:sub(indexBefore, indexBefore):match("%a") then
                return term
            end
            searchStart = matchStart + 1
        end
    end
    return nil
end

-- Most extra words allowed in front of a buy marker's last word. Two covers
-- "lf uc port" and "lf a uc port"; three already lets "lf 3 more for portal"
-- through, which is a group forming, not a customer.
local maxExtraWordsInsideMarker = 2

-- Returns the first multi-word marker found with up to
-- maxExtraWordsInsideMarker extra words before its last word, or nil.
-- "lf port" matches "lf uc port". Like FindPlainTerm, the marker's text is
-- compared plainly, never as a pattern, and its start must be on a word
-- boundary.
function Matcher.FindMarkerWithExtraWords(loweredText, markers)
    for _, marker in ipairs(markers) do
        local markerHead, markerLastWord = marker:match("^(.-)%s+(%S+)$")
        if markerHead then
            local searchStart = 1
            while true do
                local headStart, headEnd = loweredText:find(markerHead, searchStart, true)
                if not headStart then break end
                local indexBefore = headStart - 1
                if not loweredText:sub(indexBefore, indexBefore):match("%a") then
                    local position = headEnd + 1
                    for _ = 1, maxExtraWordsInsideMarker do
                        local _, extraWordEnd = loweredText:find("^%s+%S+", position)
                        if not extraWordEnd then break end
                        local _, spaceEnd = loweredText:find("^%s+", extraWordEnd + 1)
                        if not spaceEnd then break end
                        local lastWordStart = spaceEnd + 1
                        local lastWordEnd = spaceEnd + #markerLastWord
                        if loweredText:sub(lastWordStart, lastWordEnd) == markerLastWord then
                            return marker
                        end
                        position = extraWordEnd + 1
                    end
                end
                searchStart = headStart + 1
            end
        end
    end
    return nil
end

-- Returns matched, reason, confidence for one line of chat text.
-- lists is any table carrying subjectKeywords, vetoTerms, buyMarkers and
-- weakBlockTerms. The checks run in that order and the first decisive one
-- wins.
function Matcher.Evaluate(text, lists)
    local loweredText = text:lower()

    if not Matcher.HasSubjectToken(loweredText, lists.subjectKeywords) then
        return false, "no-subject", "weak"
    end

    local vetoTerm = Matcher.FindPlainTerm(loweredText, lists.vetoTerms)
    if vetoTerm then
        return false, "veto:" .. vetoTerm, "weak"
    end

    if Matcher.FindPlainTerm(loweredText, lists.buyMarkers) then
        return true, "buy-marker", "strong"
    end

    local weakBlockTerm = Matcher.FindPlainTerm(loweredText, lists.weakBlockTerms)
    if weakBlockTerm then
        return false, "weak-block:" .. weakBlockTerm, "weak"
    end

    -- After weak block on purpose: an exact marker overrides weak block, but
    -- a gap would let "lf dark portal" bridge into a weak block phrase.
    if Matcher.FindMarkerWithExtraWords(loweredText, lists.buyMarkers) then
        return true, "buy-marker-gap", "strong"
    end

    return true, "loose-subject", "weak"
end

-- Returns matched, reason, confidence like Evaluate, but runs only the
-- subject and veto checks. Used for whispers, the General channel and yell,
-- where a portal word alone is enough to invite: buy markers and weak block
-- are skipped.
function Matcher.EvaluateSubjectAndVeto(text, lists)
    local loweredText = text:lower()

    if not Matcher.HasSubjectToken(loweredText, lists.subjectKeywords) then
        return false, "no-subject", "weak"
    end

    local vetoTerm = Matcher.FindPlainTerm(loweredText, lists.vetoTerms)
    if vetoTerm then
        return false, "veto:" .. vetoTerm, "weak"
    end

    return true, "subject", "strong"
end

return Matcher
