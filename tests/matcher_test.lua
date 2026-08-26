-- Offline test for Matcher.lua. Run from the project root:
--   luajit tests/matcher_test.lua
-- Exits 1 if any expectation fails.
local Matcher = dofile("Matcher.lua")

local checkCount = 0
local failureCount = 0

-- Asserts the verdict Evaluate returns for one line of chat text.
-- expectedReason may be nil to assert only on the matched boolean.
local function expect(text, expectedMatched, expectedReason)
    checkCount = checkCount + 1
    local matched, reason = Matcher.Evaluate(text, Matcher.defaultLists)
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

-- Stage 3: sell-intent and location terms suppress the match.
expect("WTS Portals to Shattrath 3g pst", false, "veto:wts")
expect("selling ports to any city, 4g", false, "veto:sell")
expect("anyone at the dark portal yet", false, "veto:dark portal")
expect("meet me in the portal room", false, "veto:portal room")
expect("<Portal> is recruiting raiders", false, "veto:recruiting")

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
