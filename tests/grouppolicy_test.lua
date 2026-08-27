-- Offline test for GroupPolicy.lua. Run from the project root:
--   luajit tests/grouppolicy_test.lua
-- Exits 1 if any expectation fails.
local GroupPolicy = dofile("GroupPolicy.lua")

local checkCount = 0
local failureCount = 0

local function fail(message)
    failureCount = failureCount + 1
    print("FAIL: " .. message)
end

-- Asserts the verdict for one group state. expectedReason may be nil to
-- assert only on the allowed boolean.
local function expect(label, state, expectedAllowed, expectedReason)
    checkCount = checkCount + 1
    local allowed, reason = GroupPolicy.Evaluate(state)
    local reasonMismatch = expectedReason ~= nil and reason ~= expectedReason
    if allowed ~= expectedAllowed or reasonMismatch then
        fail(string.format("%s\n  want allowed=%s reason=%s\n  got  allowed=%s reason=%s",
            label, tostring(expectedAllowed), tostring(expectedReason),
            tostring(allowed), tostring(reason)))
    end
end

-- Builds a member-name list of the given size, so a full-group test does not
-- need forty literals.
local function names(count, prefix)
    local list = {}
    for index = 1, count do list[index] = (prefix or "Member") .. index end
    return list
end

-- Solo and party.
expect("solo, nobody grouped",
    { inRaid = false, canInvite = true, memberCount = 0, memberNames = {}, senderShortName = "Buyer" },
    true, "ok")

expect("party of two has room",
    { inRaid = false, canInvite = true, memberCount = 2, memberNames = names(2), senderShortName = "Buyer" },
    true, "ok")

expect("party of five is full",
    { inRaid = false, canInvite = true, memberCount = 5, memberNames = names(5), senderShortName = "Buyer" },
    false, "group-full")

expect("sender already in the party",
    { inRaid = false, canInvite = true, memberCount = 2, memberNames = { "Someone", "Buyer" }, senderShortName = "Buyer" },
    false, "already-grouped")

expect("sender already in the party, different case",
    { inRaid = false, canInvite = true, memberCount = 2, memberNames = { "Someone", "BUYER" }, senderShortName = "buyer" },
    false, "already-grouped")

-- Raid. The party cap must not leak into raid handling: a ten-man raid has
-- room, and blocking it was the reported defect.
expect("raid of ten with assist has room",
    { inRaid = true, canInvite = true, memberCount = 10, memberNames = names(10), senderShortName = "Buyer" },
    true, "ok")

expect("raid without invite privileges",
    { inRaid = true, canInvite = false, memberCount = 10, memberNames = names(10), senderShortName = "Buyer" },
    false, "no-invite-privilege")

expect("raid of forty is full",
    { inRaid = true, canInvite = true, memberCount = 40, memberNames = names(40), senderShortName = "Buyer" },
    false, "group-full")

expect("sender already in the raid",
    { inRaid = true, canInvite = true, memberCount = 10, memberNames = { "A", "B", "Buyer" }, senderShortName = "Buyer" },
    false, "already-grouped")

-- Privileges are irrelevant outside a raid: a party member with no group at
-- all must never be blocked for lacking raid assist.
expect("solo canInvite false is not a raid privilege check",
    { inRaid = false, canInvite = false, memberCount = 0, memberNames = {}, senderShortName = "Buyer" },
    true, "ok")

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
