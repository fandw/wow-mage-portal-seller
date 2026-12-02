-- Offline test for ZonePolicy.lua. Run from the project root:
--   luajit tests/zonepolicy_test.lua
-- Exits 1 if any expectation fails.
local ZonePolicy = dofile("ZonePolicy.lua")

local checkCount = 0
local failureCount = 0

local function fail(message)
    failureCount = failureCount + 1
    print("FAIL: " .. message)
end

-- Builds one roster entry. online defaults to true so most cases read short.
local function member(name, zone, online)
    return { name = name, zone = zone, online = online ~= false }
end

-- Asserts both results of one Evaluate call. Mismatches are compared as
-- "name@zone" strings so a failure prints readably.
local function expect(label, pendingNames, roster, sellerZone,
        expectedResolved, expectedMismatched)
    checkCount = checkCount + 1
    local resolved, mismatched = ZonePolicy.Evaluate(pendingNames, roster, sellerZone)
    local mismatchedText = {}
    for index, entry in ipairs(mismatched) do
        mismatchedText[index] = entry.name .. "@" .. entry.zone
    end
    local gotResolved = table.concat(resolved, ",")
    local gotMismatched = table.concat(mismatchedText, ",")
    local wantResolved = table.concat(expectedResolved, ",")
    local wantMismatched = table.concat(expectedMismatched, ",")
    if gotResolved ~= wantResolved or gotMismatched ~= wantMismatched then
        fail(string.format("%s\n  want resolved={%s} mismatched={%s}\n  got  resolved={%s} mismatched={%s}",
            label, wantResolved, wantMismatched, gotResolved, gotMismatched))
    end
end

expect("a buyer in the seller's zone resolves without a mismatch",
    { Buyer = 10 },
    { member("Seller", "Orgrimmar"), member("Buyer", "Orgrimmar") },
    "Orgrimmar", { "Buyer" }, {})

expect("a buyer in another zone resolves as a mismatch",
    { Buyer = 10 },
    { member("Seller", "Orgrimmar"), member("Buyer", "Undercity") },
    "Orgrimmar", { "Buyer" }, { "Buyer@Undercity" })

expect("an offline buyer stays pending",
    { Buyer = 10 },
    { member("Buyer", "Undercity", false) },
    "Orgrimmar", {}, {})

expect("a buyer whose zone is not known yet stays pending",
    { Buyer = 10, Other = 11 },
    { member("Buyer", ""), member("Other", nil) },
    "Orgrimmar", {}, {})

expect("a member the addon did not invite is never checked",
    {},
    { member("Friend", "Undercity") },
    "Orgrimmar", {}, {})

expect("a roster slot with no name yet is skipped",
    { Buyer = 10 },
    { member(nil, nil), member("Buyer", "Orgrimmar") },
    "Orgrimmar", { "Buyer" }, {})

expect("a cross-realm roster name matches its realm-stripped invite",
    { Buyer = 10 },
    { member("Buyer-Nightslayer", "Undercity") },
    "Orgrimmar", { "Buyer" }, { "Buyer-Nightslayer@Undercity" })

expect("name case does not matter",
    { buyer = 10 },
    { member("Buyer", "Orgrimmar") },
    "Orgrimmar", { "buyer" }, {})

checkCount = checkCount + 1
local _, guidMismatched = ZonePolicy.Evaluate({ Buyer = 10 },
    { { name = "Buyer", zone = "Undercity", online = true, guid = "Player-1-AB" } }, "Orgrimmar")
if not guidMismatched[1] or guidMismatched[1].guid ~= "Player-1-AB" then
    fail("a mismatch carries the roster GUID")
end

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
