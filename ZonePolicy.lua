-- Pure decision for the after-join zone check: which buyers the addon
-- invited have now joined, and which of those are not in the seller's zone.
-- MUST NOT reference any WoW global: Core.lua reads the roster and hands it
-- in as a plain table, so the rules are testable outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local ZonePolicy = {}
MagePortalSeller.ZonePolicy = ZonePolicy

-- Strips "-Realm" and lowercases, so the roster's "Buyer-Nightslayer" and
-- the pending table's "buyer" compare equal. Character names never contain
-- a hyphen, so the first one is always the realm separator.
local function NormalizePlayerName(name)
    return (name:match("^([^%-]+)") or name):lower()
end

-- The roster reports no zone, or an empty one, for a member who has only
-- just joined; an offline member's zone is meaningless. Either way the
-- check waits for the next roster update.
local function HasUsableZone(member)
    return member.online and member.zone ~= nil and member.zone ~= ""
end

-- pendingNames: realm-stripped name -> anything, for buyers the addon
-- invited and has not checked yet.
-- roster: array of { name, zone, online, guid } for the current group.
-- Returns resolved (pendingNames keys now checked, roster order) and
-- mismatched (the resolved members not in sellerZone, as
-- { name, zone, guid }).
function ZonePolicy.Evaluate(pendingNames, roster, sellerZone)
    local pendingKeyByNormalizedName = {}
    for pendingName in pairs(pendingNames) do
        pendingKeyByNormalizedName[NormalizePlayerName(pendingName)] = pendingName
    end

    local resolved = {}
    local mismatched = {}
    for _, member in ipairs(roster) do
        local pendingKey = member.name
            and pendingKeyByNormalizedName[NormalizePlayerName(member.name)]
        if pendingKey and HasUsableZone(member) then
            resolved[#resolved + 1] = pendingKey
            if member.zone ~= sellerZone then
                mismatched[#mismatched + 1] = {
                    name = member.name, zone = member.zone, guid = member.guid,
                }
            end
        end
    end
    return resolved, mismatched
end

return ZonePolicy
