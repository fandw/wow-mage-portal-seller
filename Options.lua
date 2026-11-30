-- The options page under Esc > Options > AddOns. WoW UI glue, so it carries
-- no offline tests -- the parsing and validation it relies on live in
-- Config.lua, which does. Every control saves straight into
-- MagePortalSellerDB; there is no separate apply step.
local _, MagePortalSeller = ...
local Config = MagePortalSeller.Config

-- Created hidden so the Settings frame's first Show fires OnShow and fills
-- the controls.
local panel = CreateFrame("Frame")
panel:Hide()

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", 16, -16)
title:SetText("Mage Portal Seller")

local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
hint:SetText("One term per line. Changes save when you click out of a box. "
    .. "Veto beats buy markers; buy markers beat weak block.")

-- One function per control that copies its saved value into it; OnShow runs
-- them all so edits made through slash commands appear.
local refreshFunctions = {}
-- Every edit box, so closing the page can force a half-typed edit to save.
local allEditBoxes = {}

local function PrintOptionsMessage(message)
    print("|cff33ff99MPS|r " .. message)
end

-- Builds one labelled, scrollable word-list box with a reset button below
-- it. offsetX/offsetY place the label's top-left corner on the panel.
local function CreateWordListBox(settingKey, labelText, offsetX, offsetY)
    local label = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetPoint("TOPLEFT", offsetX, offsetY)
    label:SetText(labelText)

    local holder = CreateFrame("Frame", nil, panel)
    holder:SetSize(190, 130)
    holder:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
    local background = holder:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0, 0, 0, 0.5)

    -- The template's scroll bar sits just outside the right edge, hence the
    -- wider right inset.
    local scrollFrame = CreateFrame("ScrollFrame", nil, holder, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", 4, -4)
    scrollFrame:SetPoint("BOTTOMRIGHT", -26, 4)

    local editBox = CreateFrame("EditBox", nil, scrollFrame)
    editBox:SetMultiLine(true)
    editBox:SetAutoFocus(false)
    editBox:SetFontObject(ChatFontNormal)
    editBox:SetWidth(160)
    scrollFrame:SetScrollChild(editBox)
    allEditBoxes[#allEditBoxes + 1] = editBox

    -- Clicking empty space below the last line still starts editing.
    scrollFrame:EnableMouse(true)
    scrollFrame:SetScript("OnMouseDown", function() editBox:SetFocus() end)

    -- Keeps the line being typed on visible as the cursor moves past the
    -- bottom or top of the box. y arrives negative, measured from the top.
    editBox:SetScript("OnCursorChanged", function(self, x, y, width, height)
        local cursorTop = -y
        local visibleTop = scrollFrame:GetVerticalScroll()
        local visibleHeight = scrollFrame:GetHeight()
        if cursorTop < visibleTop then
            scrollFrame:SetVerticalScroll(cursorTop)
        elseif cursorTop + height > visibleTop + visibleHeight then
            scrollFrame:SetVerticalScroll(cursorTop + height - visibleHeight)
        end
    end)
    editBox:SetScript("OnEscapePressed", editBox.ClearFocus)
    editBox:SetScript("OnEditFocusLost", function(self)
        MagePortalSellerDB[settingKey] = Config.ParseTermList(self:GetText())
        self:SetText(Config.FormatTermList(MagePortalSellerDB[settingKey]))
    end)

    local resetButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    resetButton:SetSize(140, 22)
    resetButton:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -4)
    resetButton:SetText("Reset to defaults")
    resetButton:SetScript("OnClick", function()
        MagePortalSellerDB[settingKey] =
            Config.CopyArray(MagePortalSeller.defaultSettings[settingKey])
        editBox:SetText(Config.FormatTermList(MagePortalSellerDB[settingKey]))
    end)

    refreshFunctions[#refreshFunctions + 1] = function()
        editBox:SetText(Config.FormatTermList(MagePortalSellerDB[settingKey]))
    end
end

-- Each list block is label 14 + gap 4 + box 130 + gap 4 + button 22 tall;
-- rows are 190 apart to leave a margin. Three 190-wide columns, 200 apart,
-- in the order the matcher checks them.
CreateWordListBox("subjectKeywords", "Subject keywords", 16, -60)
CreateWordListBox("vetoTerms", "Veto", 216, -60)
CreateWordListBox("buyMarkers", "Buy markers", 416, -60)
CreateWordListBox("weakBlockTerms", "Weak block", 16, -250)
CreateWordListBox("watchedChannelPrefixes", "Watched channels", 216, -250)

-- Builds one labelled whole-number box. Saves on Enter or loss of focus;
-- invalid input reverts to the saved value and prints why.
local function CreateNumberBox(settingKey, labelText, minimum, maximum, offsetY)
    local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("TOPLEFT", 16, offsetY)
    label:SetText(labelText)

    local editBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    editBox:SetSize(60, 20)
    editBox:SetPoint("TOPLEFT", 216, offsetY + 3)
    editBox:SetAutoFocus(false)
    editBox:SetNumeric(true)
    allEditBoxes[#allEditBoxes + 1] = editBox

    editBox:SetScript("OnEnterPressed", editBox.ClearFocus)
    editBox:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(MagePortalSellerDB[settingKey]))
        self:ClearFocus()
    end)
    editBox:SetScript("OnEditFocusLost", function(self)
        local number, reason = Config.ParseBoundedInteger(self:GetText(), minimum, maximum)
        if number then
            MagePortalSellerDB[settingKey] = number
            -- The level gate decides the minimap colour.
            MagePortalSeller.RefreshMinimapIcon()
        else
            PrintOptionsMessage(labelText .. ": " .. reason)
        end
        self:SetText(tostring(MagePortalSellerDB[settingKey]))
    end)

    refreshFunctions[#refreshFunctions + 1] = function()
        editBox:SetText(tostring(MagePortalSellerDB[settingKey]))
    end
end

-- Bounds from the spec: Forever's level cap is 60; a zero cooldown is
-- allowed, a zero rate limit would silently stop every invite.
CreateNumberBox("minimumSellerLevel", "Minimum seller level", 1, 60, -440)
CreateNumberBox("inviteCooldownSeconds", "Invite cooldown (seconds)", 0, nil, -470)
CreateNumberBox("maxInvitesPerMinute", "Max invites per minute", 1, nil, -500)

local mismatchHeading = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
mismatchHeading:SetPoint("TOPLEFT", 316, -440)
mismatchHeading:SetText("When a buyer joins from another zone")

-- Both radio buttons, so a click on one can re-sync the pair.
local mismatchRadios = {}

local function RefreshMismatchRadios()
    for _, radio in ipairs(mismatchRadios) do
        radio:SetChecked(MagePortalSellerDB.zoneMismatchAction == radio.actionValue)
    end
end
refreshFunctions[#refreshFunctions + 1] = RefreshMismatchRadios

-- Builds one radio button for a zoneMismatchAction value.
local function CreateMismatchRadio(actionValue, labelText, offsetY)
    local radio = CreateFrame("CheckButton", nil, panel, "UIRadioButtonTemplate")
    radio:SetPoint("TOPLEFT", 316, offsetY)
    radio.actionValue = actionValue
    local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", radio, "RIGHT", 4, 0)
    label:SetText(labelText)
    -- Clicking a checked radio unchecks it by default; re-syncing from the
    -- saved value keeps exactly one checked.
    radio:SetScript("OnClick", function()
        MagePortalSellerDB.zoneMismatchAction = actionValue
        RefreshMismatchRadios()
    end)
    mismatchRadios[#mismatchRadios + 1] = radio
end

CreateMismatchRadio("warn", "Warn", -462)
CreateMismatchRadio("remove", "Warn and show a remove button", -487)

panel:SetScript("OnShow", function()
    for _, refresh in ipairs(refreshFunctions) do
        refresh()
    end
end)
panel:SetScript("OnHide", function()
    for _, editBox in ipairs(allEditBoxes) do
        editBox:ClearFocus()
    end
end)

local category = Settings.RegisterCanvasLayoutCategory(panel, "Mage Portal Seller")
Settings.RegisterAddOnCategory(category)

-- Opens Esc > Options at this addon's page. Used by /mps config and the
-- minimap button's right click.
function MagePortalSeller.OpenOptions()
    Settings.OpenToCategory(category:GetID())
end
