-- Offline test for Matcher.lua. Run from the project root:
--   luajit tests/matcher_test.lua
-- Exits 1 if any expectation fails.
local Matcher = dofile("Matcher.lua")

local checkCount = 0
local failureCount = 0

-- Asserts the verdict Evaluate returns for one line of chat text.
-- expectedReason may be nil to assert only on the matched boolean.
-- lists defaults to the shipped lists.
local function expect(text, expectedMatched, expectedReason, lists)
    checkCount = checkCount + 1
    local matched, reason = Matcher.Evaluate(text, lists or Matcher.defaultLists)
    local reasonMismatch = expectedReason ~= nil and reason ~= expectedReason
    if matched ~= expectedMatched or reasonMismatch then
        failureCount = failureCount + 1
        print(string.format(
            "FAIL: %q\n  want matched=%s reason=%s\n  got  matched=%s reason=%s",
            text, tostring(expectedMatched), tostring(expectedReason),
            tostring(matched), tostring(reason)))
    end
end

-- Stage 1: a portal token must be present, on word boundaries.
expect("portal to darnassus? will tip", true, "loose-subject")
expect("375 Tailor LFW blahblah", false, "no-subject")
expect("that quest is important", false, "no-subject")
expect("need a teleporter for the machine", false, "no-subject")
expect("wtb teleport to undercity", true, "buy-marker")

-- Stage 4: sell-intent and location terms on the weak block list suppress
-- a match that carries no buy marker.
expect("WTS Portals to Undercity 3g pst", false, "weak-block:wts")
expect("selling ports to any city, 4g", false, "weak-block:sell")
expect("anyone at the dark portal yet", false, "weak-block:dark portal")
expect("meet me in the portal room", false, "weak-block:portal room")
expect("<Portal> is recruiting raiders", false, "weak-block:recruiting")
expect("offering ports 3g pst", false, "weak-block:offering port")

-- Buy markers must not fire mid-word: "any mage" lives inside "many mages",
-- which is ordinary Trade chatter, not a customer.
expect("how many mages are selling ports rn", false, "weak-block:sell")
-- This one carries no sell verb, so loose matching still claims it. What the
-- word-boundary rule buys is the demotion from a strong buy-marker invite to
-- the weak tier the seller blocks by hand; pin that, not a false it cannot
-- reach without a new weak block term.
expect("so many mages doing ports today", true, "loose-subject")

-- Groups form at the Dark Portal constantly. A bare "lf mage"/"any mage"
-- marker jumped the weak block list and invited the group leader.
expect("LF mage for Ramparts, summon at the dark portal", false, "weak-block:dark portal")
expect("any mage able to summon us to the dark portal", false, "weak-block:dark portal")

-- Stage 3: an explicit buy marker matches and overrides the weak block list.
expect("wtb portal to uc", true, "buy-marker")
expect("lf mage port to org, paying 5g", true, "buy-marker")
expect("need a port to thunder bluff pst", true, "buy-marker")
expect("any mage for a port to IF?", true, "buy-marker")
expect("anyone selling portals to org?", true, "buy-marker")

-- Stage 5: buyers name the city inside the phrase ("lf uc port"), which
-- splits an exact marker apart. Up to two words may sit before a marker's
-- last word.
expect("lf uc port", true, "buy-marker-gap")
expect("LF UC port pls", true, "buy-marker-gap")
expect("need a sw port, tipping", true, "buy-marker-gap")
expect("lf a uc port", true, "buy-marker-gap")
-- Three words is too many: this reads as a group, not a customer.
expect("lf 3 more for portal", true, "loose-subject")
-- The marker's first word still has to start on a word boundary.
expect("self uc port", true, "loose-subject")
-- The gap tier runs after weak block, so a gap cannot bridge into a
-- weak block phrase the way an exact marker overrides one.
expect("lf dark portal group", false, "weak-block:dark portal")

-- The seller's best customers say "sell" and "offering" too. These lines are
-- the highest-intent ones in the channel and the weak block list used to
-- eat them.
expect("offering 10g for a portal to stormwind", true, "loose-subject")
expect("can someone sell me a port to ironforge", true, "buy-marker")
expect("which mage sells ports?", true, "buy-marker")

-- Stage 2: the veto list blocks outright, buy marker or not. It ships empty;
-- the seller fills it with things like the city they do not sell from.
local listsWithVeto = {
    subjectKeywords = Matcher.defaultLists.subjectKeywords,
    vetoTerms = { "from uc" },
    buyMarkers = Matcher.defaultLists.buyMarkers,
    weakBlockTerms = Matcher.defaultLists.weakBlockTerms,
}
expect("WTB port from UC to Org", false, "veto:from uc", listsWithVeto)
expect("need a port from uc", false, "veto:from uc", listsWithVeto)
expect("portal from uc pls", false, "veto:from uc", listsWithVeto)
expect("wtb port to uc", true, "buy-marker", listsWithVeto)
expect("the shipped veto list is empty, so this still matches: wtb port from uc",
    true, "buy-marker")

-- A buy marker also raises confidence, which a loose match does not.
local _, _, strongConfidence = Matcher.Evaluate("wtb portal to uc", Matcher.defaultLists)
local _, _, weakConfidence = Matcher.Evaluate("portal to darnassus? will tip", Matcher.defaultLists)
checkCount = checkCount + 2
if strongConfidence ~= "strong" then
    failureCount = failureCount + 1
    print("FAIL: buy marker should yield strong confidence, got " .. tostring(strongConfidence))
end
if weakConfidence ~= "weak" then
    failureCount = failureCount + 1
    print("FAIL: loose match should yield weak confidence, got " .. tostring(weakConfidence))
end

-- Whispers, the General channel and yell skip buy markers and weak block:
-- a portal word invites unless a veto term blocks it.
-- Asserts the verdict EvaluateSubjectAndVeto returns for one line.
local function expectSubjectAndVeto(text, expectedMatched, expectedReason, lists)
    checkCount = checkCount + 1
    local matched, reason = Matcher.EvaluateSubjectAndVeto(text, lists or Matcher.defaultLists)
    if matched ~= expectedMatched or reason ~= expectedReason then
        failureCount = failureCount + 1
        print(string.format(
            "FAIL (subject+veto): %q\n  want matched=%s reason=%s\n  got  matched=%s reason=%s",
            text, tostring(expectedMatched), tostring(expectedReason),
            tostring(matched), tostring(reason)))
    end
end
-- A bare portal word invites here, where the full matcher only prints it.
expectSubjectAndVeto("port to uc?", true, "subject")
-- Weak block terms no longer block.
expectSubjectAndVeto("WTS Portals to Undercity 3g pst", true, "subject")
expectSubjectAndVeto("hi, you around?", false, "no-subject")
expectSubjectAndVeto("need a port from uc", false, "veto:from uc", listsWithVeto)

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
