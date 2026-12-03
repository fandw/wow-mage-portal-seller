-- Offline test for LooseList.lua. Run from the project root:
--   luajit tests/looselist_test.lua
-- Exits 1 if any expectation fails.
local LooseList = dofile("LooseList.lua")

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

do
    local list = {}
    LooseList.Add(list, "G1", "Song Yan", "port", 0)
    LooseList.Add(list, "G2", "Ebull", "portal", 0)
    expectEqual("newest is first", list[1].guid, "G2")
    expectEqual("an entry carries the name", list[1].name, "Ebull")
    expectEqual("an entry carries the message", list[1].message, "portal")
end

do
    local list = {}
    LooseList.Add(list, "G1", "Song Yan", "a", 0)
    LooseList.Add(list, "G2", "Ebull", "b", 0)
    LooseList.Add(list, "G1", "Song Yan", "c", 0)
    expectEqual("a second match from the same player replaces the first", #list, 2)
    expectEqual("the replacement moves to the top", list[1].guid, "G1")
    expectEqual("the replacement carries the new message", list[1].message, "c")

    local removed = LooseList.Remove(list, "G1")
    expectEqual("remove returns the entry", removed and removed.message, "c")
    expectEqual("remove drops the entry", #list, 1)
    expectEqual("the other entry stays", list[1].guid, "G2")
    expectEqual("removing an absent player returns nil", LooseList.Remove(list, "G9"), nil)
end

do
    local list = {}
    for index = 1, 51 do
        LooseList.Add(list, "G" .. index, "Name" .. index, "port", 0)
    end
    expectEqual("the cap is 50", LooseList.MAXIMUM_ENTRIES, 50)
    expectEqual("the cap drops the oldest", #list, 50)
    expectEqual("the newest stays first", list[1].guid, "G51")
    expectEqual("the second oldest is now last", list[50].guid, "G2")
end

do
    local list = {}
    LooseList.Add(list, "G1", "Song Yan", "old", 100)
    LooseList.Add(list, "G2", "Ebull", "new", 130)
    expectEqual("expiry lasts one minute", LooseList.EXPIRY_SECONDS, 60)
    expectEqual("nothing expires before a minute",
        LooseList.RemoveExpired(list, 160), 0)
    expectEqual("an entry exactly a minute old stays", #list, 2)
    expectEqual("one expired entry is reported",
        LooseList.RemoveExpired(list, 160.5), 1)
    expectEqual("the expired entry is gone", #list, 1)
    expectEqual("the younger entry stays", list[1].guid, "G2")

    LooseList.Add(list, "G2", "Ebull", "again", 200)
    expectEqual("a newer line restarts the player's minute",
        LooseList.RemoveExpired(list, 250), 0)
end

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
