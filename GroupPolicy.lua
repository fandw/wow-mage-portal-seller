-- Pure invite eligibility for whatever group the seller is currently in.
-- MUST NOT reference any WoW global: Core.lua gathers the live state and
-- hands it in as a plain table, so the raid and party rules are testable
-- outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local GroupPolicy = {}
MagePortalSeller.GroupPolicy = GroupPolicy

-- WoW caps a party at five and a raid at forty. Using the party cap for both
-- is what stopped the addon working in a raid.
local PARTY_CAPACITY = 5
local RAID_CAPACITY = 40

-- Returns allowed, reason for one candidate against the current group.
-- state carries: inRaid, canInvite, memberCount, memberNames, senderShortName.
function GroupPolicy.Evaluate(state)
    -- Only a raid restricts who may invite, and only to leader or assistant.
    -- In a party anyone can, so canInvite is not consulted outside a raid.
    if state.inRaid and not state.canInvite then
        return false, "no-invite-privilege"
    end

    local capacity = state.inRaid and RAID_CAPACITY or PARTY_CAPACITY
    if state.memberCount >= capacity then
        return false, "group-full"
    end

    local loweredSenderName = state.senderShortName:lower()
    for _, memberName in ipairs(state.memberNames) do
        if memberName:lower() == loweredSenderName then
            return false, "already-grouped"
        end
    end

    return true, "ok"
end

return GroupPolicy
