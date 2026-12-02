-- Pure list of loose matches for the loose match window: newest first, one
-- entry per player, capped. Entries are { guid, name, message }.
-- MUST NOT reference any WoW global: this file is unit-tested outside the
-- game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local LooseList = {}
MagePortalSeller.LooseList = LooseList

-- An evening in Trade produces far more loose lines than anyone scrolls
-- back through; the oldest drop off past this.
LooseList.MAXIMUM_ENTRIES = 50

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
-- replaces their old one, so each player appears once.
function LooseList.Add(list, guid, name, message)
    LooseList.Remove(list, guid)
    table.insert(list, 1, { guid = guid, name = name, message = message })
    while #list > LooseList.MAXIMUM_ENTRIES do
        table.remove(list)
    end
end

return LooseList
