-- The loose match window: lines with a portal word but no buy phrase, each
-- with an invite button. Attached to the main window's right edge and moved
-- with it; it cannot be dragged on its own. WoW UI glue, so it carries no
-- offline tests -- the list rules live in LooseList.lua, which has them.
local _, MagePortalSeller = ...
local Display = MagePortalSeller.Display

local WINDOW_WIDTH = 360
local TITLE_BAR_HEIGHT = 26
local ROW_HEIGHT = 18
local MAXIMUM_MESSAGE_CHARACTERS = 30

-- Left edge and width of each table column, shared by the header and rows.
local columnLayout = {
    name = { left = 4, width = 110 },
    message = { left = 118, width = 180 },
    invite = { left = 300, width = 44 },
}

local mainWindow = MagePortalSeller.mainWindow

-- A child of the main window, so closing the main window hides it too.
local looseWindow = CreateFrame("Frame", "MagePortalSellerLooseWindow", mainWindow)
looseWindow:SetWidth(WINDOW_WIDTH)
looseWindow:SetPoint("TOPLEFT", mainWindow, "TOPRIGHT", 2, 0)
looseWindow:SetPoint("BOTTOMLEFT", mainWindow, "BOTTOMRIGHT", 2, 0)
looseWindow:Hide()

local windowBackground = looseWindow:CreateTexture(nil, "BACKGROUND")
windowBackground:SetAllPoints()
windowBackground:SetColorTexture(0, 0, 0, 0.8)

local titleBarBackground = looseWindow:CreateTexture(nil, "BORDER")
titleBarBackground:SetPoint("TOPLEFT")
titleBarBackground:SetPoint("TOPRIGHT")
titleBarBackground:SetHeight(TITLE_BAR_HEIGHT)
titleBarBackground:SetColorTexture(0.2, 0.2, 0.2, 0.9)

local titleText = looseWindow:CreateFontString(nil, "ARTWORK", "GameFontNormal")
titleText:SetPoint("TOPLEFT", 8, -7)
titleText:SetText("Loose matches")

-- Places one column's header label.
local function CreateHeaderLabel(columnKey, text)
    local column = columnLayout[columnKey]
    local label = looseWindow:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 8 + column.left, -TITLE_BAR_HEIGHT - 6)
    label:SetWidth(column.width)
    label:SetJustifyH("LEFT")
    label:SetText(text)
end
CreateHeaderLabel("name", "Name")
CreateHeaderLabel("message", "Message")

-- The template's scroll bar sits just outside the right edge, hence the
-- wider right inset.
local scrollFrame = CreateFrame("ScrollFrame", nil, looseWindow, "UIPanelScrollFrameTemplate")
scrollFrame:SetPoint("TOPLEFT", 8, -TITLE_BAR_HEIGHT - 22)
scrollFrame:SetPoint("BOTTOMRIGHT", -30, 8)
local tableContent = CreateFrame("Frame", nil, scrollFrame)
tableContent:SetSize(WINDOW_WIDTH - 38, ROW_HEIGHT)
scrollFrame:SetScrollChild(tableContent)

-- Shows the full text of a truncated cell while the mouse is over it.
local function ShowFullTextTooltip(cell)
    if not cell.fullText then return end
    GameTooltip:SetOwner(cell, "ANCHOR_TOP")
    GameTooltip:SetText(cell.fullText, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

local function OnInviteClick(button)
    local entry = button:GetParent().boundEntry
    if not entry then return end
    local invited, reason = MagePortalSeller.InviteLooseMatch(entry.guid)
    if not invited then
        print("|cff33ff99MPS|r could not invite " .. entry.name .. ": " .. reason)
    end
end

-- Row frames, reused across refreshes; the pool only grows, to at most
-- LooseList.MAXIMUM_ENTRIES.
local rowFrames = {}

local function CreateRowFrame(rowIndex)
    local rowFrame = CreateFrame("Frame", nil, tableContent)
    rowFrame:SetSize(WINDOW_WIDTH - 38, ROW_HEIGHT)
    rowFrame:SetPoint("TOPLEFT", 0, -(rowIndex - 1) * ROW_HEIGHT)

    rowFrame.nameText = rowFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    rowFrame.nameText:SetPoint("LEFT", columnLayout.name.left, 0)
    rowFrame.nameText:SetWidth(columnLayout.name.width)
    rowFrame.nameText:SetJustifyH("LEFT")
    rowFrame.nameText:SetWordWrap(false)

    -- The message cell is a frame so it can take the mouse for its tooltip.
    local messageCell = CreateFrame("Frame", nil, rowFrame)
    messageCell:SetPoint("LEFT", columnLayout.message.left, 0)
    messageCell:SetSize(columnLayout.message.width, ROW_HEIGHT)
    messageCell:EnableMouse(true)
    messageCell.text = messageCell:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    messageCell.text:SetAllPoints()
    messageCell.text:SetJustifyH("LEFT")
    messageCell.text:SetWordWrap(false)
    messageCell:SetScript("OnEnter", ShowFullTextTooltip)
    messageCell:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rowFrame.messageCell = messageCell

    local inviteButton = CreateFrame("Button", nil, rowFrame, "UIPanelButtonTemplate")
    inviteButton:SetSize(columnLayout.invite.width, ROW_HEIGHT - 2)
    inviteButton:SetPoint("LEFT", columnLayout.invite.left, 0)
    inviteButton:SetText("Invite")
    inviteButton:SetScript("OnClick", OnInviteClick)

    return rowFrame
end

-- Fills one row frame from a LooseList entry.
local function BindRow(rowFrame, entry)
    rowFrame.boundEntry = entry
    rowFrame.nameText:SetText(Display.ShortenName(entry.name))
    local plainMessage = Display.StripChatEscapes(entry.message)
    local shownText, wasTruncated = Display.TruncateText(plainMessage, MAXIMUM_MESSAGE_CHARACTERS)
    rowFrame.messageCell.text:SetText(shownText)
    rowFrame.messageCell.fullText = wasTruncated and plainMessage or nil
    rowFrame:Show()
end

local function RefreshLooseWindow()
    if not looseWindow:IsShown() then return end
    local entries = MagePortalSeller.looseMatches
    for rowIndex, entry in ipairs(entries) do
        rowFrames[rowIndex] = rowFrames[rowIndex] or CreateRowFrame(rowIndex)
        BindRow(rowFrames[rowIndex], entry)
    end
    for rowIndex = #entries + 1, #rowFrames do
        rowFrames[rowIndex].boundEntry = nil
        rowFrames[rowIndex]:Hide()
    end
    tableContent:SetHeight(math.max(#entries, 1) * ROW_HEIGHT)
end

-- Every refresh of the main window also redraws this one.
local refreshMainWindow = MagePortalSeller.RefreshWindows
function MagePortalSeller.RefreshWindows()
    refreshMainWindow()
    RefreshLooseWindow()
end

looseWindow:SetScript("OnShow", RefreshLooseWindow)

MagePortalSeller.SetLooseWindowToggleHandler(function()
    looseWindow:SetShown(not looseWindow:IsShown())
end)
