-- Pure bookkeeping for the selling session saved in MagePortalSellerSession:
-- elapsed time, gold earned from trades with group members, and each
-- member's request message, tip and zone mismatch, all keyed by GUID.
-- MUST NOT reference any WoW global: Core.lua and the windows hand in plain
-- values, so the rules are testable outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local Session = {}
MagePortalSeller.Session = Session

-- Every per-member map, so backfill, reset and pruning treat them alike.
local memberMapKeys = { "requestMessageByGuid", "tipCopperByGuid", "zoneMismatchByGuid" }

-- Returns a usable session: a new one for nil, otherwise the same table
-- with any missing field filled in (a first login, or a session saved by an
-- older version).
function Session.Backfill(session)
    session = session or {}
    session.elapsedSeconds = session.elapsedSeconds or 0
    session.goldEarnedCopper = session.goldEarnedCopper or 0
    for _, key in ipairs(memberMapKeys) do
        if type(session[key]) ~= "table" then session[key] = {} end
    end
    return session
end

-- Empties the session in place: the saved-variable global must keep
-- pointing at the same table.
function Session.Reset(session)
    session.elapsedSeconds = 0
    session.goldEarnedCopper = 0
    for _, key in ipairs(memberMapKeys) do
        session[key] = {}
    end
end

function Session.AddElapsed(session, seconds)
    session.elapsedSeconds = session.elapsedSeconds + seconds
end

function Session.RecordRequest(session, guid, message)
    session.requestMessageByGuid[guid] = message
end

-- netCopper is what the member gave minus what the seller gave; negative
-- when the seller paid out.
function Session.RecordTrade(session, guid, netCopper)
    session.tipCopperByGuid[guid] = (session.tipCopperByGuid[guid] or 0) + netCopper
    session.goldEarnedCopper = session.goldEarnedCopper + netCopper
end

function Session.RecordZoneMismatch(session, guid, zone)
    session.zoneMismatchByGuid[guid] = zone
end

-- Drops every per-member record for GUIDs not in the roster (entries
-- { name, level, zone, online, guid }). goldEarnedCopper keeps a departed
-- member's tip. Does nothing when the roster is empty or any member has no
-- GUID yet: a loading screen, a reconnect or a party can report that, and
-- pruning then would wipe records for members who never left.
function Session.PruneDeparted(session, roster)
    if #roster == 0 then return end
    local presentGuidSet = {}
    for _, member in ipairs(roster) do
        if not member.guid then return end
        presentGuidSet[member.guid] = true
    end
    for _, key in ipairs(memberMapKeys) do
        for guid in pairs(session[key]) do
            if not presentGuidSet[guid] then session[key][guid] = nil end
        end
    end
end

-- One row per roster member except the seller, in roster order. roster
-- entries are { name, level, zone, online, guid }.
function Session.BuildRows(session, roster, sellerGuid)
    local rows = {}
    for _, member in ipairs(roster) do
        if member.guid ~= sellerGuid then
            rows[#rows + 1] = {
                guid = member.guid,
                name = member.name,
                level = member.level,
                requestMessage = session.requestMessageByGuid[member.guid],
                tipCopper = session.tipCopperByGuid[member.guid],
                zoneMismatch = session.zoneMismatchByGuid[member.guid],
            }
        end
    end
    return rows
end

return Session
