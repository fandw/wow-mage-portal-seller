-- Pure list of loose matches for the loose match window: newest first, one
-- entry per player, capped, and each entry dropped a minute after it
-- arrived. Entries are { guid, name, message, addedAt }.
-- MUST NOT reference any WoW global: this file is unit-tested outside the
-- game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local LooseList = {}
MagePortalSeller.LooseList = LooseList

-- An evening in Trade produces far more loose lines than anyone scrolls
-- back through; the oldest drop off past this.
LooseList.MAXIMUM_ENTRIES = 50
-- Seconds an entry stays listed. A buyer who is still looking repeats the
-- line, which lists them again for another minute.
LooseList.EXPIRY_SECONDS = 60

-- Removes and returns the entry for guid, or nil when it is not listed.
function LooseList.Remove(list, guid)
    for index = 1, #list do
        if list[index].guid == guid then
            return table.remove(list, index)
        end
    end
    return nil
end

-- Adds a loose match at the top. A newer line from a player already listed
-- replaces their old one, so each player appears once. now is the current
-- time in seconds (GetTime() in game).
function LooseList.Add(list, guid, name, message, now)
    LooseList.Remove(list, guid)
    table.insert(list, 1, { guid = guid, name = name, message = message, addedAt = now })
    while #list > LooseList.MAXIMUM_ENTRIES do
        table.remove(list)
    end
end

-- Drops every entry older than EXPIRY_SECONDS at time now and returns how
-- many it dropped, so the caller only redraws when something changed.
function LooseList.RemoveExpired(list, now)
    local removedCount = 0
    for index = #list, 1, -1 do
        if now - list[index].addedAt > LooseList.EXPIRY_SECONDS then
            table.remove(list, index)
            removedCount = removedCount + 1
        end
    end
    return removedCount
end

return LooseList
