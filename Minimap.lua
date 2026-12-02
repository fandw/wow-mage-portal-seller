-- The minimap button. Left click toggles the addon, shift + left click
-- opens the main window, right click opens the options page; the icon shows at full colour while the addon is actually
-- watching chat and is tinted red whenever it is not, for either reason. WoW UI glue, so it carries no
-- offline tests -- the placement arithmetic lives in MinimapPlacement.lua,
-- which does.
local _, MagePortalSeller = ...
local MinimapPlacement = MagePortalSeller.MinimapPlacement

local button = CreateFrame("Button", "MagePortalSellerMinimapButton", Minimap)
button:SetSize(31, 31)
button:SetFrameStrata("MEDIUM")
button:SetFrameLevel(8)
button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
button:RegisterForDrag("LeftButton")
button:SetMovable(true)

-- Numeric file ids resolve on this client -- the WHITE8X8 probe came back as
-- 130871, which is one. The tex coords crop the icon art's own baked-in
-- border, which would otherwise read as a frame inside the button's frame.
local iconTexture = button:CreateTexture(nil, "BACKGROUND")
iconTexture:SetTexture(135745)
iconTexture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
iconTexture:SetSize(18, 18)
iconTexture:SetPoint("CENTER", button, "CENTER", -1, 1)

local borderTexture = button:CreateTexture(nil, "OVERLAY")
borderTexture:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
borderTexture:SetSize(53, 53)
borderTexture:SetPoint("TOPLEFT")

-- Places the button on the minimap's edge from the saved angle, in degrees.
-- Shape and size are read live rather than assumed: ElvUI and the other
-- minimap replacements resize and square the frame, and GetMinimapShape is
-- the convention they all publish.
local function ApplySavedAngle()
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    local offsetX, offsetY = MinimapPlacement.Evaluate(
        MagePortalSellerDB.minimapIconAngle, shape,
        Minimap:GetWidth(), Minimap:GetHeight())
    button:SetPoint("CENTER", Minimap, "CENTER", offsetX, offsetY)
end

-- Full colour only when the addon is both switched on and allowed to run on
-- this character; red for either off state. Two colours, three underlying
-- states; the tooltip says which.
local function RefreshMinimapIcon()
    local watching = MagePortalSellerDB.enabled
        and MagePortalSeller.IsCharacterEligible()
    if watching then
        iconTexture:SetVertexColor(1, 1, 1)
    else
        iconTexture:SetVertexColor(1, 0.25, 0.25)
    end
end
MagePortalSeller.RefreshMinimapIcon = RefreshMinimapIcon

local function FollowCursorAroundEdge()
    local minimapCenterX, minimapCenterY = Minimap:GetCenter()
    local cursorX, cursorY = GetCursorPosition()
    local uiScale = Minimap:GetEffectiveScale()
    MagePortalSellerDB.minimapIconAngle = math.deg(math.atan2(
        cursorY / uiScale - minimapCenterY,
        cursorX / uiScale - minimapCenterX))
    ApplySavedAngle()
end

button:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", FollowCursorAroundEdge)
end)
button:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
end)

button:SetScript("OnClick", function(self, mouseButton)
    if mouseButton == "RightButton" then
        MagePortalSeller.OpenOptions()
        return
    end
    -- Opens, never toggles: shift-clicking while the window is up does nothing.
    if IsShiftKeyDown() then
        MagePortalSeller.OpenMainWindow()
        return
    end
    MagePortalSellerDB.enabled = not MagePortalSellerDB.enabled
    RefreshMinimapIcon()
    print("|cff33ff99MPS|r " .. (MagePortalSellerDB.enabled and "enabled" or "disabled"))
end)

button:SetScript("OnEnter", function(self)
    local eligible, eligibilityReason = MagePortalSeller.IsCharacterEligible()
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Mage Portal Seller")
    if not MagePortalSellerDB.enabled then
        GameTooltip:AddLine("Off - switched off", 1, 0.4, 0.4)
    elseif not eligible then
        GameTooltip:AddLine("Off - " .. eligibilityReason, 1, 0.4, 0.4)
    elseif MagePortalSellerDB.dryRun then
        GameTooltip:AddLine("Watching (dry run - no invites)", 0.4, 1, 0.4)
    else
        GameTooltip:AddLine("Watching and inviting", 0.4, 1, 0.4)
    end
    GameTooltip:AddLine("Left click to toggle. Shift click for the window. Right click for options. Drag to move.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Built at file scope but positioned and coloured once the world is up,
-- because both read MagePortalSellerDB, which ADDON_LOADED populates first.
-- This stays registered rather than firing once: a minimap addon may resize
-- the frame after login, and a stale size would strand the button off the
-- edge. Re-running after each loading screen is self-healing and costs a
-- couple of multiplications.
local worldFrame = CreateFrame("Frame")
worldFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
worldFrame:SetScript("OnEvent", function()
    ApplySavedAngle()
    RefreshMinimapIcon()
end)
