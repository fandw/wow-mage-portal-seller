-- Offline test for Session.lua. Run from the project root:
--   luajit tests/session_test.lua
-- Exits 1 if any expectation fails.
local Session = dofile("Session.lua")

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

-- The three per-member maps every session carries.
local memberMapKeys = { "requestMessageByGuid", "tipCopperByGuid", "zoneMismatchByGuid" }

do
    local session = Session.Backfill(nil)
    expectEqual("backfill of nil gives zero elapsed", session.elapsedSeconds, 0)
    expectEqual("backfill of nil gives zero gold", session.goldEarnedCopper, 0)
    for _, key in ipairs(memberMapKeys) do
        expectEqual("backfill of nil gives a table for " .. key, type(session[key]), "table")
    end
end

do
    local saved = { elapsedSeconds = 50, goldEarnedCopper = 300 }
    local session = Session.Backfill(saved)
    expectEqual("backfill keeps saved elapsed", session.elapsedSeconds, 50)
    expectEqual("backfill keeps saved gold", session.goldEarnedCopper, 300)
    expectEqual("backfill fills in place", session, saved)
    for _, key in ipairs(memberMapKeys) do
        expectEqual("backfill fills missing " .. key, type(session[key]), "table")
    end
end

do
    local session = Session.Backfill(nil)
    Session.RecordTrade(session, "G1", 10000)
    Session.RecordTrade(session, "G1", -2500)
    Session.RecordTrade(session, "G2", 500)
    expectEqual("two trades with one member accumulate, a negative one subtracts",
        session.tipCopperByGuid.G1, 7500)
    expectEqual("a second member has their own tip", session.tipCopperByGuid.G2, 500)
    expectEqual("the total is the net of every trade", session.goldEarnedCopper, 8000)
end

do
    local session = Session.Backfill(nil)
    for _, guid in ipairs({ "G1", "G2" }) do
        Session.RecordRequest(session, guid, "port pls")
        Session.RecordTrade(session, guid, 100)
        Session.RecordZoneMismatch(session, guid, "Undercity")
    end
    Session.PruneDeparted(session, { { name = "Song Yan", guid = "G2" } })
    for _, key in ipairs(memberMapKeys) do
        expectEqual("pruning drops a departed member from " .. key, session[key].G1, nil)
        expectEqual("pruning keeps a present member in " .. key, session[key].G2 ~= nil, true)
    end
    expectEqual("pruning keeps the total", session.goldEarnedCopper, 200)
end

do
    local session = Session.Backfill(nil)
    Session.RecordRequest(session, "G1", "port pls")
    Session.PruneDeparted(session, {})
    expectEqual("pruning is skipped when the roster is empty",
        session.requestMessageByGuid.G1, "port pls")
    Session.PruneDeparted(session, { { name = "Song Ye", guid = "ME" }, { name = "Song Yan" } })
    expectEqual("pruning is skipped when any member has no guid",
        session.requestMessageByGuid.G1, "port pls")
end

do
    local session = Session.Backfill(nil)
    Session.RecordRequest(session, "G1", "WTB port to TB")
    Session.RecordTrade(session, "G1", 200)
    Session.RecordZoneMismatch(session, "G1", "Undercity")
    local roster = {
        { name = "Song Ye", guid = "ME", level = 60 },
        { name = "Song Yan", guid = "G1", level = 60 },
        { name = "Fkiliyaku Bank", guid = "G2", level = 0 },
    }
    local rows = Session.BuildRows(session, roster, "ME")
    expectEqual("rows skip the seller", #rows, 2)
    expectEqual("rows keep roster order", rows[1].name, "Song Yan")
    expectEqual("a row carries the guid", rows[1].guid, "G1")
    expectEqual("a row carries the level", rows[1].level, 60)
    expectEqual("a row carries the request", rows[1].requestMessage, "WTB port to TB")
    expectEqual("a row carries the tip", rows[1].tipCopper, 200)
    expectEqual("a row carries the mismatch zone", rows[1].zoneMismatch, "Undercity")
    expectEqual("the second row is the next member", rows[2].name, "Fkiliyaku Bank")
    expectEqual("a member without a trade has no tip", rows[2].tipCopper, nil)
    expectEqual("a member without a request has no message", rows[2].requestMessage, nil)
    expectEqual("an offline level stays 0", rows[2].level, 0)
end

do
    local session = Session.Backfill(nil)
    Session.RecordRequest(session, "G1", "port")
    Session.RecordTrade(session, "G1", 100)
    Session.RecordZoneMismatch(session, "G1", "Undercity")
    Session.SetPaused(session, false)
    Session.AddElapsed(session, 12.5)
    local sameTable = session
    Session.Reset(session)
    expectEqual("reset zeroes elapsed", session.elapsedSeconds, 0)
    expectEqual("reset zeroes gold", session.goldEarnedCopper, 0)
    for _, key in ipairs(memberMapKeys) do
        expectEqual("reset empties " .. key, next(session[key]), nil)
    end
    expectEqual("reset keeps the same table", session, sameTable)
end

do
    local session = Session.Backfill(nil)
    Session.SetPaused(session, false)
    Session.AddElapsed(session, 1.5)
    Session.AddElapsed(session, 1.5)
    expectEqual("elapsed accumulates", session.elapsedSeconds, 3)
end

do
    local session = Session.Backfill(nil)
    expectEqual("a new session starts paused", session.isPaused, true)
    Session.AddElapsed(session, 5)
    expectEqual("a paused session does not count time", session.elapsedSeconds, 0)
    Session.SetPaused(session, false)
    Session.AddElapsed(session, 5)
    expectEqual("a resumed session counts time", session.elapsedSeconds, 5)
    Session.Reset(session)
    expectEqual("reset keeps a running session running", session.isPaused, false)
end

do
    local saved = { elapsedSeconds = 50, goldEarnedCopper = 0, isPaused = false }
    expectEqual("backfill keeps a saved running state",
        Session.Backfill(saved).isPaused, false)
end

do
    local session = Session.Backfill(nil)
    Session.SetPaused(session, false)
    Session.PauseForLogout(session)
    expectEqual("logout pauses a running session", session.isPaused, true)
    Session.ResumeAfterReload(session)
    expectEqual("a reload resumes a session that was running", session.isPaused, false)

    Session.SetPaused(session, true)
    Session.PauseForLogout(session)
    Session.ResumeAfterReload(session)
    expectEqual("a reload leaves a paused session paused", session.isPaused, true)

    Session.SetPaused(session, false)
    Session.PauseForLogout(session)
    expectEqual("a real logout leaves the session paused at the next login",
        session.isPaused, true)
end

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
