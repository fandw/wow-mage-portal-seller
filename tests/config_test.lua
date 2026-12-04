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
-- the five word lists, four of them handed over straight from Matcher.
-- Every list is the seller's once it exists.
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
        weakBlockTerms = Matcher.defaultLists.weakBlockTerms,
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
expectArray("fresh install copies weakBlockTerms",
    freshDatabase.weakBlockTerms, Matcher.defaultLists.weakBlockTerms)
expectArray("fresh install starts with an empty veto list",
    freshDatabase.vetoTerms, {})

-- The copies must be independent: a runtime "/mps weak add" writes into the
-- DB, and if that were an alias it would edit the list the matcher ships.
local shippedWeakBlockCount = #Matcher.defaultLists.weakBlockTerms
freshDatabase.weakBlockTerms[#freshDatabase.weakBlockTerms + 1] = "mutation-probe"
freshDatabase.subjectKeywords[1] = "mutation-probe"
expectEqual("editing the DB weak block list does not touch the shipped list",
    #Matcher.defaultLists.weakBlockTerms, shippedWeakBlockCount)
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

-- Every word list is the seller's once it exists. The options screen edits
-- subject keywords and buy markers in game, so a load must not put the
-- shipped list back over them.
local databaseWithEditedWordLists = {
    subjectKeywords = { "portal", "taxi" },
    buyMarkers = { "wtb" },
}
Config.BackfillDefaults(databaseWithEditedWordLists, ShippedDefaults())
expectArray("an edited buyMarkers list survives a load",
    databaseWithEditedWordLists.buyMarkers, { "wtb" })
expectArray("an edited subjectKeywords list survives a load",
    databaseWithEditedWordLists.subjectKeywords, { "portal", "taxi" })

-- The deletion path, which is why the user-owned lists are not merged. The
-- seller ran "/mps weak del sell"; the next login must not put it back.
local defaultsWithKnownVeto = ShippedDefaults()
defaultsWithKnownVeto.weakBlockTerms = { "wts", "sell", "recruiting" }
defaultsWithKnownVeto.watchedChannelPrefixes = { "trade", "general" }
local databaseWithDeletions = {
    weakBlockTerms = { "wts", "recruiting" },
    watchedChannelPrefixes = { "trade" },
}
Config.BackfillDefaults(databaseWithDeletions, defaultsWithKnownVeto)
expectArray("a deleted weak block term stays deleted",
    databaseWithDeletions.weakBlockTerms, { "wts", "recruiting" })
expectArray("a deleted channel prefix stays deleted",
    databaseWithDeletions.watchedChannelPrefixes, { "trade" })

-- "enabled = false" is a saved value, not a missing one. Backfill tests for
-- nil rather than falsiness so "/mps off" survives a reload.
local disabledDatabase = { enabled = false }
Config.BackfillDefaults(disabledDatabase, ShippedDefaults())
expectEqual("a saved false is not stomped back to the default true",
    disabledDatabase.enabled, false)

-- The old veto list (wts, sell, ...) was renamed to weak block when a new,
-- stronger veto list took its key. Left under vetoTerms it would start
-- blocking every buyer who types "anyone selling port".
local databaseFromBeforeTheRename = { vetoTerms = { "wts", "sell", "from uc" } }
Config.MigrateVetoToWeakBlock(databaseFromBeforeTheRename)
Config.BackfillDefaults(databaseFromBeforeTheRename, ShippedDefaults())
expectArray("the old veto list moves to weak block",
    databaseFromBeforeTheRename.weakBlockTerms, { "wts", "sell", "from uc" })
expectArray("the veto list starts empty after the move",
    databaseFromBeforeTheRename.vetoTerms, {})

-- Once moved, a later load must leave the new veto list alone.
databaseFromBeforeTheRename.vetoTerms = { "from uc" }
Config.MigrateVetoToWeakBlock(databaseFromBeforeTheRename)
expectArray("a second load keeps the new veto list",
    databaseFromBeforeTheRename.vetoTerms, { "from uc" })
expectArray("a second load keeps weak block",
    databaseFromBeforeTheRename.weakBlockTerms, { "wts", "sell", "from uc" })

local freshDatabaseForMigration = {}
Config.MigrateVetoToWeakBlock(freshDatabaseForMigration)
expectEqual("a fresh install has nothing to move",
    freshDatabaseForMigration.weakBlockTerms, nil)

-- ParseTermList turns an options-screen box into a word list. The matcher
-- lowercases chat before comparing, so an uppercase term would never match.
expectArray("ParseTermList trims, lowercases and drops blanks and repeats",
    Config.ParseTermList("  WTB \n\nlf port\n wtb\n   \nLF Port"),
    { "wtb", "lf port" })
expectArray("ParseTermList of an empty box is an empty list",
    Config.ParseTermList(""), {})
expectArray("ParseTermList keeps pattern characters as plain text",
    Config.ParseTermList("s>\n%port"), { "s>", "%port" })
expectEqual("FormatTermList puts one term per line",
    Config.FormatTermList({ "wtb", "lf port" }), "wtb\nlf port")
expectArray("FormatTermList output parses back to the same list",
    Config.ParseTermList(Config.FormatTermList(Matcher.defaultLists.buyMarkers)),
    Matcher.defaultLists.buyMarkers)

-- ParseSentenceList reads the quick whispers box: whole sentences are
-- whispered as typed, so case and punctuation must survive.
expectArray("ParseSentenceList trims and drops blanks and repeats, keeping case",
    Config.ParseSentenceList("  Portal is up, click it! \n\nThanks\nThanks\n  "),
    { "Portal is up, click it!", "Thanks" })
expectArray("ParseSentenceList of an empty box is an empty list",
    Config.ParseSentenceList(""), {})
expectArray("ParseSentenceList only drops exact repeats",
    Config.ParseSentenceList("thanks\nThanks"), { "thanks", "Thanks" })

-- The quick whispers list ships empty and is the seller's once saved.
local quickWhisperDefaults = { quickWhispers = {} }
local databaseWithoutQuickWhispers = {}
Config.BackfillDefaults(databaseWithoutQuickWhispers, quickWhisperDefaults)
expectArray("a missing quick whispers list is filled in empty",
    databaseWithoutQuickWhispers.quickWhispers, {})
expectEqual("the filled-in list is a copy, not the defaults table",
    databaseWithoutQuickWhispers.quickWhispers ~= quickWhisperDefaults.quickWhispers, true)
local databaseWithQuickWhispers = { quickWhispers = { "Hi" } }
Config.BackfillDefaults(databaseWithQuickWhispers, quickWhisperDefaults)
expectArray("a saved quick whispers list is kept",
    databaseWithQuickWhispers.quickWhispers, { "Hi" })

-- Asserts both returns of ParseBoundedInteger for one input.
local function expectParsedInteger(label, text, minimum, maximum,
        expectedNumber, expectedReason)
    checkCount = checkCount + 1
    local number, reason = Config.ParseBoundedInteger(text, minimum, maximum)
    if number ~= expectedNumber or reason ~= expectedReason then
        fail(string.format("%s\n  want %s, %s\n  got  %s, %s", label,
            tostring(expectedNumber), tostring(expectedReason),
            tostring(number), tostring(reason)))
    end
end

expectParsedInteger("the lower bound is accepted", "1", 1, 60, 1, nil)
expectParsedInteger("the upper bound is accepted", "60", 1, 60, 60, nil)
expectParsedInteger("below the minimum is rejected", "0", 1, 60,
    nil, "must be at least 1")
expectParsedInteger("above the maximum is rejected", "61", 1, 60,
    nil, "must be at most 60")
expectParsedInteger("no maximum accepts any size", "86400", 0, nil, 86400, nil)
expectParsedInteger("a fraction is rejected", "2.5", 0, nil,
    nil, "not a whole number")
expectParsedInteger("text is rejected", "abc", 0, nil,
    nil, "not a whole number")
expectParsedInteger("an empty box is rejected", "", 0, nil,
    nil, "not a whole number")
expectParsedInteger("an overflow to infinity is rejected", "1e999", 0, nil,
    nil, "not a whole number")

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
