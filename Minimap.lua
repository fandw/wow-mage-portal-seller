-- The minimap button. Left click toggles the addon; the icon is green while
-- the addon is actually watching chat and red whenever it is not, for either
-- reason. WoW UI glue, so it carries no offline tests -- see README.
local _, MagePortalSeller = ...

-- The icon sits on the minimap ring, at a radius that clears the border art.
local MINIMAP_RING_RADIUS = 80

local button = CreateFrame("Button", "MagePortalSellerMinimapButton", Minimap)
button:SetSize(31, 31)
button:SetFrameStrata("MEDIUM")
button:SetFrameLevel(8)
button:RegisterForClicks("LeftButtonUp")
button:RegisterForDrag("LeftButton")
button:SetMovable(true)

-- WHITE8X8 is a plain white square (file id 130871, verified in the live
-- client), so a vertex colour is the whole icon. A missing texture path
-- renders blank rather than erroring, so the border is cosmetic-only risk.
local iconTexture = button:CreateTexture(nil, "BACKGROUND")
iconTexture:SetTexture("Interface\\Buttons\\WHITE8X8")
iconTexture:SetSize(15, 15)
iconTexture:SetPoint("CENTER", button, "CENTER", -1, 1)

local borderTexture = button:CreateTexture(nil, "OVERLAY")
borderTexture:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
borderTexture:SetSize(53, 53)
borderTexture:SetPoint("TOPLEFT")

-- Places the button on the ring from the saved angle, in degrees.
local function ApplySavedAngle()
    local angleRadians = math.rad(MagePortalSellerDB.minimapIconAngle)
    button:SetPoint("CENTER", Minimap, "CENTER",
        math.cos(angleRadians) * MINIMAP_RING_RADIUS,
        math.sin(angleRadians) * MINIMAP_RING_RADIUS)
end

-- Green only when the addon is both switched on and allowed to run on this
-- character. Two colours, three underlying states; the tooltip says which.
local function RefreshMinimapIcon()
    local watching = MagePortalSellerDB.enabled
        and MagePortalSeller.IsCharacterEligible()
    if watching then
        iconTexture:SetVertexColor(0.10, 0.85, 0.15)
    else
        iconTexture:SetVertexColor(0.85, 0.12, 0.12)
    end
end
MagePortalSeller.RefreshMinimapIcon = RefreshMinimapIcon

local function FollowCursorAroundRing()
    local minimapCenterX, minimapCenterY = Minimap:GetCenter()
    local cursorX, cursorY = GetCursorPosition()
    local uiScale = Minimap:GetEffectiveScale()
    MagePortalSellerDB.minimapIconAngle = math.deg(math.atan2(
        cursorY / uiScale - minimapCenterY,
        cursorX / uiScale - minimapCenterX))
    ApplySavedAngle()
end

button:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", FollowCursorAroundRing)
end)
button:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
end)

button:SetScript("OnClick", function()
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
    GameTooltip:AddLine("Left click to toggle. Drag to move.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Built at file scope but positioned and coloured at login, because both read
-- MagePortalSellerDB, which ADDON_LOADED populates first.
local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    ApplySavedAngle()
    RefreshMinimapIcon()
    self:UnregisterEvent("PLAYER_LOGIN")
end)
