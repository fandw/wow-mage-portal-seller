-- Offline test for Config.lua. Run from the project root:
--   luajit tests/config_test.lua
-- Exits 1 if any expectation fails.
local Matcher = dofile("Matcher.lua")
local Config = dofile("Config.lua")

local checkCount = 0
local failureCount = 0

local function fail(message)
    failureCount = failureCount + 1
    print("FAIL: " .. message)
end

local function expectEqual(label, actual, expected)
    checkCount = checkCount + 1
    if actual ~= expected then
        fail(string.format("%s\n  want %s\n  got  %s",
            label, tostring(expected), tostring(actual)))
    end
end

-- Asserts an array holds exactly these entries in this order, which is what
-- catches a resurrected or duplicated term rather than just a missing one.
local function expectArray(label, actual, expected)
    checkCount = checkCount + 1
    if type(actual) ~= "table" then
        fail(label .. "\n  want an array\n  got  " .. type(actual))
        return
    end
    local mismatch = #actual ~= #expected
    for index = 1, #expected do
        if actual[index] ~= expected[index] then mismatch = true end
    end
    if mismatch then
        fail(string.format("%s\n  want {%s}\n  got  {%s}", label,
            table.concat(expected, ", "), table.concat(actual, ", ")))
    end
end

-- The same shape Core.lua builds: scalars, one nested table of scalars, and
-- the four word lists, three of them handed over straight from Matcher.
local function ShippedDefaults()
    return {
        enabled = true,
        inviteCooldownSeconds = 300,
        maxInvitesPerMinute = 6,
        sources = { channel = true, say = true, yell = true, whisper = true },
        watchedChannelPrefixes = { "trade", "general", "lookingforgroup" },
        subjectKeywords = Matcher.defaultLists.subjectKeywords,
        buyMarkers = Matcher.defaultLists.buyMarkers,
        vetoTerms = Matcher.defaultLists.vetoTerms,
    }
end

-- Fresh install: an empty DB comes out complete.
local freshDatabase = {}
Config.BackfillDefaults(freshDatabase, ShippedDefaults())
expectEqual("fresh install copies scalars",
    freshDatabase.inviteCooldownSeconds, 300)
expectEqual("fresh install copies nested scalars",
    freshDatabase.sources.whisper, true)
expectArray("fresh install copies buyMarkers",
    freshDatabase.buyMarkers, Matcher.defaultLists.buyMarkers)
expectArray("fresh install copies vetoTerms",
    freshDatabase.vetoTerms, Matcher.defaultLists.vetoTerms)

-- The copies must be independent: a runtime "/mps veto add" writes into the
-- DB, and if that were an alias it would edit the list the matcher ships.
local shippedVetoCount = #Matcher.defaultLists.vetoTerms
freshDatabase.vetoTerms[#freshDatabase.vetoTerms + 1] = "mutation-probe"
freshDatabase.subjectKeywords[1] = "mutation-probe"
expectEqual("editing the DB veto list does not touch the shipped list",
    #Matcher.defaultLists.vetoTerms, shippedVetoCount)
expectEqual("editing DB subject keywords does not touch the shipped list",
    Matcher.defaultLists.subjectKeywords[1], "portal")

-- A setting added in a later version backfills without disturbing the rest.
local upgradedDatabase = {
    enabled = true,
    inviteCooldownSeconds = 45,
    sources = { channel = false },
}
Config.BackfillDefaults(upgradedDatabase, ShippedDefaults())
expectEqual("a missing scalar is added",
    upgradedDatabase.maxInvitesPerMinute, 6)
expectEqual("an existing scalar is left alone",
    upgradedDatabase.inviteCooldownSeconds, 45)
expectEqual("a missing nested scalar is added",
    upgradedDatabase.sources.yell, true)
expectEqual("an existing nested scalar is left alone",
    upgradedDatabase.sources.channel, false)

-- The C1 regression. Word lists the seller edits in Matcher.lua must reach a
-- database that already has an older copy of them, or every shipped tuning
-- change is inert from the second login onwards.
local databaseWithOldWordLists = {
    subjectKeywords = { "portal" },
    buyMarkers = { "wtb" },
}
Config.BackfillDefaults(databaseWithOldWordLists, ShippedDefaults())
expectArray("a shipped buyMarkers change reaches an existing database",
    databaseWithOldWordLists.buyMarkers, Matcher.defaultLists.buyMarkers)
expectArray("a shipped subjectKeywords change reaches an existing database",
    databaseWithOldWordLists.subjectKeywords,
    Matcher.defaultLists.subjectKeywords)

-- ...and the refreshed list must still be a copy, not an alias.
databaseWithOldWordLists.buyMarkers[1] = "mutation-probe"
expectEqual("the refreshed list is a copy, not an alias",
    Matcher.defaultLists.buyMarkers[1], "wtb")

-- The deletion path, which is why the user-owned lists are not merged. The
-- seller ran "/mps veto del sell"; the next login must not put it back.
local defaultsWithKnownVeto = ShippedDefaults()
defaultsWithKnownVeto.vetoTerms = { "wts", "sell", "recruiting" }
defaultsWithKnownVeto.watchedChannelPrefixes = { "trade", "general" }
local databaseWithDeletions = {
    vetoTerms = { "wts", "recruiting" },
    watchedChannelPrefixes = { "trade" },
}
Config.BackfillDefaults(databaseWithDeletions, defaultsWithKnownVeto)
expectArray("a deleted veto term stays deleted",
    databaseWithDeletions.vetoTerms, { "wts", "recruiting" })
expectArray("a deleted channel prefix stays deleted",
    databaseWithDeletions.watchedChannelPrefixes, { "trade" })

-- "enabled = false" is a saved value, not a missing one. Backfill tests for
-- nil rather than falsiness so "/mps off" survives a reload.
local disabledDatabase = { enabled = false }
Config.BackfillDefaults(disabledDatabase, ShippedDefaults())
expectEqual("a saved false is not stomped back to the default true",
    disabledDatabase.enabled, false)

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
