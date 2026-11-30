-- The click-to-remove button for invited buyers who joined from another zone.
-- Forever blocks UninviteUnit when an addon calls it from event code
-- ("Interface action failed because of an AddOn") but allows it from a click,
-- so the zone check queues mismatched buyers here and the seller removes each
-- one with a click. WoW UI glue, so it carries no offline tests.
local _, MagePortalSeller = ...

-- Whispered to every buyer removed with the button.
local REMOVAL_WHISPER_TEXT = "sorry, wrong city"

-- Mismatched buyers waiting for the seller's decision, oldest first, as
-- { name = <roster name>, zone = <their zone> }. The button shows the first.
local removalQueue = {}
-- Roster name -> true for buyers the seller clicked to remove who were still
-- in the group at the last roster check. The "removed" line prints only once
-- they are actually gone, never on the click alone.
local awaitingDepartureByName = {}

-- Prefixed chat output, matching Core.lua's.
local function Print(message)
    print("|cff33ff99MPS|r " .. message)
end

-- True when a member with exactly this roster name is in the group. Uses
-- GetRaidRosterInfo because the zone check already proved it returns
-- Forever's spaced names ("Song Yan") as they appear in the roster.
local function IsNameInGroup(name)
    for memberIndex = 1, GetNumGroupMembers() do
        if GetRaidRosterInfo(memberIndex) == name then return true end
    end
    return false
end

local removeButton = CreateFrame("Button", "MagePortalSellerZoneRemoveButton",
    UIParent, "UIPanelButtonTemplate")
removeButton:SetSize(260, 26)
removeButton:SetPoint("TOP", UIParent, "TOP", 0, -180)
removeButton:SetFrameStrata("DIALOG")
removeButton:SetMovable(true)
removeButton:SetClampedToScreen(true)
removeButton:RegisterForDrag("LeftButton")
removeButton:Hide()

-- Skips the head of the queue without removing anyone.
local dismissButton = CreateFrame("Button", nil, removeButton, "UIPanelButtonTemplate")
dismissButton:SetSize(26, 26)
dismissButton:SetPoint("LEFT", removeButton, "RIGHT", 2, 0)
dismissButton:SetText("x")

-- Shows the head of the queue on the button, or hides it when the queue is
-- empty. The count tells the seller more are waiting behind this one.
local function RefreshRemoveButton()
    local nextBuyer = removalQueue[1]
    if not nextBuyer then
        removeButton:Hide()
        return
    end
    local label = string.format("Remove %s (%s)", nextBuyer.name, nextBuyer.zone)
    if #removalQueue > 1 then
        label = label .. string.format(" +%d more", #removalQueue - 1)
    end
    removeButton:SetText(label)
    removeButton:Show()
end

-- Called by Core.lua's zone check for each buyer who joined from another
-- zone while zoneMismatchAction is "remove".
function MagePortalSeller.QueueZoneMismatchRemoval(name, zone)
    removalQueue[#removalQueue + 1] = { name = name, zone = zone }
    RefreshRemoveButton()
end

removeButton:SetScript("OnClick", function()
    local buyer = table.remove(removalQueue, 1)
    if not buyer then return end
    SendChatMessage(REMOVAL_WHISPER_TEXT, "WHISPER", nil, buyer.name)
    UninviteUnit(buyer.name)
    awaitingDepartureByName[buyer.name] = true
    RefreshRemoveButton()
end)

dismissButton:SetScript("OnClick", function()
    local buyer = table.remove(removalQueue, 1)
    if buyer then
        Print("kept " .. buyer.name .. " in the group")
    end
    RefreshRemoveButton()
end)

removeButton:SetScript("OnDragStart", function(self) self:StartMoving() end)
removeButton:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

removeButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Mage Portal Seller")
    GameTooltip:AddLine("Click to remove and whisper \"" .. REMOVAL_WHISPER_TEXT .. "\".", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("x keeps them. Drag to move.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end)
removeButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Confirms removals once the roster no longer lists the buyer, and drops
-- queued buyers who left on their own before the seller clicked.
local rosterFrame = CreateFrame("Frame")
rosterFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
rosterFrame:SetScript("OnEvent", function()
    -- When the seller leaves the group, every name is missing from the
    -- roster; that is not a removal, so forget them without printing.
    if not IsInGroup() then
        awaitingDepartureByName = {}
    end
    for name in pairs(awaitingDepartureByName) do
        if not IsNameInGroup(name) then
            awaitingDepartureByName[name] = nil
            Print("removed " .. name .. " from the group")
        end
    end
    for queueIndex = #removalQueue, 1, -1 do
        if not IsNameInGroup(removalQueue[queueIndex].name) then
            table.remove(removalQueue, queueIndex)
        end
    end
    RefreshRemoveButton()
end)
