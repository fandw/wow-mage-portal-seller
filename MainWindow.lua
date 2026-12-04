-- The main window: one row per group member (name, level, the message that
-- got them invited, tip, uninvite button) and the session's gold earned,
-- time and gold per hour. WoW UI glue, so it carries no offline tests -- the
-- formatting lives in Display.lua and the bookkeeping in Session.lua, which
-- have them. Only templates already proven on Forever are used.
local _, MagePortalSeller = ...
local Display = MagePortalSeller.Display
local Session = MagePortalSeller.Session

local WINDOW_WIDTH = 480
local WINDOW_HEIGHT = 360
local TITLE_BAR_HEIGHT = 26
local ROW_HEIGHT = 18
-- Height of the gold and session lines under the table.
local STATS_AREA_HEIGHT = 52
local MAXIMUM_MESSAGE_CHARACTERS = 30
-- Whispered when the seller removes a buyer who joined from another zone.
local ZONE_MISMATCH_WHISPER_TEXT = "sorry, wrong city"
-- Gold coloured text for a tip the seller paid out.
local NEGATIVE_TIP_RED, NEGATIVE_TIP_GREEN, NEGATIVE_TIP_BLUE = 1, 0.82, 0
-- Raid target marker set on a buyer when their name is left clicked
-- (1 star ... 6 square ... 8 skull).
local SQUARE_RAID_TARGET_INDEX = 6
-- Second line of the name cell macro: marks the new target with the square.
-- "!" only sets the marker, never toggles it off, so clicking a buyer who
-- already has it keeps it. SetRaidTarget from addon code does nothing on
-- Forever (seen in game); this macro command works.
local MARK_TARGET_SQUARE_MACRO_LINE = "/tm !" .. SQUARE_RAID_TARGET_INDEX

local function PrintWindowMessage(message)
    print("|cff33ff99MPS|r " .. message)
end

-- The name cells are secure buttons, so while in combat the game blocks
-- showing, hiding or moving the window and changing its rows. Returns true
-- (after telling the seller) when the action must be skipped.
local function RefuseDuringCombat()
    if not InCombatLockdown() then return false end
    PrintWindowMessage("not during combat")
    return true
end

-- Left edge and width of each table column, shared by the header and rows.
local columnLayout = {
    name = { left = 4, width = 110 },
    level = { left = 118, width = 28 },
    request = { left = 150, width = 200 },
    tip = { left = 354, width = 64 },
    uninvite = { left = 420, width = 22 },
}

local mainWindow = CreateFrame("Frame", "MagePortalSellerMainWindow", UIParent)
mainWindow:SetSize(WINDOW_WIDTH, WINDOW_HEIGHT)
mainWindow:SetFrameStrata("MEDIUM")
mainWindow:SetMovable(true)
mainWindow:SetClampedToScreen(true)
mainWindow:Hide()
MagePortalSeller.mainWindow = mainWindow

local windowBackground = mainWindow:CreateTexture(nil, "BACKGROUND")
windowBackground:SetAllPoints()
windowBackground:SetColorTexture(0, 0, 0, 0.8)

-- The draggable strip along the top that carries the title and buttons.
local titleBar = CreateFrame("Frame", nil, mainWindow)
titleBar:SetPoint("TOPLEFT")
titleBar:SetPoint("TOPRIGHT")
titleBar:SetHeight(TITLE_BAR_HEIGHT)
titleBar:EnableMouse(true)
titleBar:RegisterForDrag("LeftButton")
local titleBarBackground = titleBar:CreateTexture(nil, "BACKGROUND")
titleBarBackground:SetAllPoints()
titleBarBackground:SetColorTexture(0.2, 0.2, 0.2, 0.9)

local titleText = titleBar:CreateFontString(nil, "ARTWORK", "GameFontNormal")
titleText:SetPoint("LEFT", 8, 0)
titleText:SetText("Mage Portal Seller")

local closeButton = CreateFrame("Button", nil, titleBar, "UIPanelButtonTemplate")
closeButton:SetSize(24, 20)
closeButton:SetPoint("RIGHT", -3, 0)
closeButton:SetText("X")
closeButton:SetScript("OnClick", function()
    if RefuseDuringCombat() then return end
    mainWindow:Hide()
end)

-- Set by LooseWindow.lua; the ">>" button does nothing until then.
local looseWindowToggleHandler = nil
function MagePortalSeller.SetLooseWindowToggleHandler(handler)
    looseWindowToggleHandler = handler
end

local looseToggleButton = CreateFrame("Button", nil, titleBar, "UIPanelButtonTemplate")
looseToggleButton:SetSize(30, 20)
looseToggleButton:SetPoint("RIGHT", closeButton, "LEFT", -2, 0)
looseToggleButton:SetText(">>")
looseToggleButton:SetScript("OnClick", function()
    if looseWindowToggleHandler then looseWindowToggleHandler() end
end)
looseToggleButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Loose matches")
    GameTooltip:Show()
end)
looseToggleButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- True between the start and end of a title bar drag, so a drag that
-- combat interrupts can be finished before the window becomes protected.
local isWindowBeingDragged = false

-- Drops the window where it is and saves the position. SetUserPlaced(false)
-- keeps the client's own layout cache out of it, so MagePortalSellerDB is
-- the only source of the position.
local function FinishWindowDrag()
    if not isWindowBeingDragged then return end
    isWindowBeingDragged = false
    mainWindow:StopMovingOrSizing()
    mainWindow:SetUserPlaced(false)
    local point, _, relativePoint, x, y = mainWindow:GetPoint(1)
    MagePortalSellerDB.mainWindowPosition = {
        point = point, relativePoint = relativePoint, x = x, y = y,
    }
end

titleBar:SetScript("OnDragStart", function()
    if RefuseDuringCombat() then return end
    isWindowBeingDragged = true
    mainWindow:StartMoving()
end)
titleBar:SetScript("OnDragStop", FinishWindowDrag)

-- Places one column's header label.
local function CreateHeaderLabel(columnKey, text, justify)
    local column = columnLayout[columnKey]
    local label = mainWindow:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 8 + column.left, -TITLE_BAR_HEIGHT - 6)
    label:SetWidth(column.width)
    label:SetJustifyH(justify)
    label:SetText(text)
end
CreateHeaderLabel("name", "Name", "LEFT")
CreateHeaderLabel("level", "Lvl", "RIGHT")
CreateHeaderLabel("request", "Request", "LEFT")
CreateHeaderLabel("tip", "Tip", "RIGHT")

-- The template's scroll bar sits just outside the right edge, hence the
-- wider right inset.
local scrollFrame = CreateFrame("ScrollFrame", nil, mainWindow, "UIPanelScrollFrameTemplate")
scrollFrame:SetPoint("TOPLEFT", 8, -TITLE_BAR_HEIGHT - 22)
scrollFrame:SetPoint("BOTTOMRIGHT", -30, STATS_AREA_HEIGHT)
local tableContent = CreateFrame("Frame", nil, scrollFrame)
tableContent:SetSize(WINDOW_WIDTH - 38, ROW_HEIGHT)
scrollFrame:SetScrollChild(tableContent)

-- Shown in place of the rows outside a raid: party rosters are not verified
-- on Forever, so the table only lists raid members for now.
local notInRaidText = mainWindow:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
notInRaidText:SetPoint("TOPLEFT", scrollFrame, "TOPLEFT", 4, -4)
notInRaidText:SetText("Raid only for now: convert your group to a raid to list buyers here.")
notInRaidText:Hide()

-- Shows the full text of a truncated cell while the mouse is over it.
local function ShowFullTextTooltip(cell)
    if not cell.fullText then return end
    GameTooltip:SetOwner(cell, "ANCHOR_TOP")
    GameTooltip:SetText(cell.fullText, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

-- Removes the row's member; a zone-mismatch row whispers them first.
local function OnUninviteClick(button)
    local row = button:GetParent().boundRow
    if not row then return end
    if row.zoneMismatch then
        SendChatMessage(ZONE_MISMATCH_WHISPER_TEXT, "WHISPER", nil, row.name)
    end
    UninviteUnit(row.name)
end

local function OnUninviteEnter(button)
    local row = button:GetParent().boundRow
    if not row then return end
    GameTooltip:SetOwner(button, "ANCHOR_TOP")
    if row.zoneMismatch then
        GameTooltip:SetText("In " .. row.zoneMismatch
            .. ": removes and whispers \"" .. ZONE_MISMATCH_WHISPER_TEXT .. "\"", 1, 1, 1, 1, true)
    else
        GameTooltip:SetText("Remove from group")
    end
    GameTooltip:Show()
end

-- The raid unit ("raid3") of the member with this GUID right now, or nil
-- if they have left. Looked up at click time because slots shift as people
-- join and leave.
local function FindRaidUnitByGuid(guid)
    for memberIndex, member in ipairs(MagePortalSeller.GatherRoster()) do
        if member.guid == guid then return "raid" .. memberIndex end
    end
    return nil
end

-- True for the one half of a click the addon's own part runs on. Newer
-- secure templates act only on the press or the release, chosen by the
-- ActionButtonUseKeyDown setting; older ones act on every registered half.
-- The name button listens to both so the macro always runs, and this keeps
-- the marker and trade from running twice.
local function IsActingHalfOfClick(isDown)
    local isKeyDownSettingOn = GetCVarBool("ActionButtonUseKeyDown") and true or false
    return (isDown and true or false) == isKeyDownSettingOn
end

-- Runs after the secure part of a name cell click. Left: the macro has just
-- targeted and square-marked the member, so open a trade. Right: the game's
-- player menu for them.
local function OnNameButtonPostClick(nameButton, mouseButton, isDown)
    if not IsActingHalfOfClick(isDown) then return end
    local row = nameButton:GetParent().boundRow
    if not row or not row.name then return end
    if mouseButton == "LeftButton" then
        -- The macro targets by name, and /target also takes partial names;
        -- never trade someone else if it did not land on this member.
        if not row.guid or UnitGUID("target") ~= row.guid then
            PrintWindowMessage("could not target " .. row.name)
            return
        end
        InitiateTrade("target")
    elseif mouseButton == "RightButton" and row.guid then
        local unit = FindRaidUnitByGuid(row.guid)
        if unit then
            UnitPopup_OpenMenu("RAID", { unit = unit, name = row.name })
        end
    end
end

-- Right click on a request cell: a menu of the seller's quick whispers for
-- that member; clicking one whispers it as typed.
local function OnRequestCellMouseUp(requestCell, mouseButton)
    if mouseButton ~= "RightButton" then return end
    local row = requestCell:GetParent().boundRow
    if not row or not row.name then return end
    local memberName = row.name
    MenuUtil.CreateContextMenu(requestCell, function(_, rootDescription)
        rootDescription:CreateTitle("Whisper " .. memberName)
        local sentences = MagePortalSellerDB.quickWhispers
        if #sentences == 0 then
            rootDescription:CreateTitle("No quick whispers: add them in /mps config")
            return
        end
        for _, sentence in ipairs(sentences) do
            rootDescription:CreateButton(sentence, function()
                SendChatMessage(sentence, "WHISPER", nil, memberName)
            end)
        end
    end)
end

-- Row frames, reused across refreshes; the pool only grows, to the largest
-- group seen (a raid holds at most 39 other members).
local rowFrames = {}

local function CreateRowFrame(rowIndex)
    local rowFrame = CreateFrame("Frame", nil, tableContent)
    rowFrame:SetSize(WINDOW_WIDTH - 38, ROW_HEIGHT)
    rowFrame:SetPoint("TOPLEFT", 0, -(rowIndex - 1) * ROW_HEIGHT)

    local function CreateCellText(columnKey, justify)
        local column = columnLayout[columnKey]
        local text = rowFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        text:SetPoint("LEFT", column.left, 0)
        text:SetWidth(column.width)
        text:SetJustifyH(justify)
        text:SetWordWrap(false)
        return text
    end

    -- The name cell is an invisible secure button that looks like the other
    -- cells: targeting is protected, so only a secure button's hidden
    -- "/target <name>" macro can do it. BindRow sets the macro.
    local nameButton = CreateFrame("Button", nil, rowFrame, "SecureActionButtonTemplate")
    nameButton:SetPoint("LEFT", columnLayout.name.left, 0)
    nameButton:SetSize(columnLayout.name.width, ROW_HEIGHT)
    nameButton:RegisterForClicks("LeftButtonUp", "LeftButtonDown",
        "RightButtonUp", "RightButtonDown")
    nameButton:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    nameButton.text = nameButton:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    nameButton.text:SetAllPoints()
    nameButton.text:SetJustifyH("LEFT")
    nameButton.text:SetWordWrap(false)
    nameButton:SetScript("PostClick", OnNameButtonPostClick)
    rowFrame.nameButton = nameButton
    rowFrame.levelText = CreateCellText("level", "RIGHT")
    rowFrame.tipText = CreateCellText("tip", "RIGHT")

    -- The request cell is a frame so it can take the mouse for its tooltip.
    local requestCell = CreateFrame("Frame", nil, rowFrame)
    requestCell:SetPoint("LEFT", columnLayout.request.left, 0)
    requestCell:SetSize(columnLayout.request.width, ROW_HEIGHT)
    requestCell:EnableMouse(true)
    requestCell.text = requestCell:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    requestCell.text:SetAllPoints()
    requestCell.text:SetJustifyH("LEFT")
    requestCell.text:SetWordWrap(false)
    requestCell:SetScript("OnEnter", ShowFullTextTooltip)
    requestCell:SetScript("OnLeave", function() GameTooltip:Hide() end)
    requestCell:SetScript("OnMouseUp", OnRequestCellMouseUp)
    rowFrame.requestCell = requestCell

    local uninviteButton = CreateFrame("Button", nil, rowFrame, "UIPanelButtonTemplate")
    uninviteButton:SetSize(columnLayout.uninvite.width, ROW_HEIGHT - 2)
    uninviteButton:SetPoint("LEFT", columnLayout.uninvite.left, 0)
    uninviteButton:SetScript("OnClick", OnUninviteClick)
    uninviteButton:SetScript("OnEnter", OnUninviteEnter)
    uninviteButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rowFrame.uninviteButton = uninviteButton

    return rowFrame
end

-- Fills one row frame from a Session.BuildRows row.
local function BindRow(rowFrame, row)
    rowFrame.boundRow = row
    rowFrame.nameButton.text:SetText(Display.ShortenName(row.name or "?"))
    -- A member with no name yet gets no macro, never "/target ?".
    if row.name then
        rowFrame.nameButton:SetAttribute("type1", "macro")
        rowFrame.nameButton:SetAttribute("macrotext1",
            "/target " .. row.name .. "\n" .. MARK_TARGET_SQUARE_MACRO_LINE)
    else
        rowFrame.nameButton:SetAttribute("type1", nil)
    end
    rowFrame.levelText:SetText((row.level and row.level > 0) and row.level or "-")

    local requestText, wasTruncated = "", false
    if row.requestMessage then
        local plainMessage = Display.StripChatEscapes(row.requestMessage)
        requestText, wasTruncated = Display.TruncateText(plainMessage, MAXIMUM_MESSAGE_CHARACTERS)
        rowFrame.requestCell.fullText = wasTruncated and plainMessage or nil
    else
        rowFrame.requestCell.fullText = nil
    end
    rowFrame.requestCell.text:SetText(requestText)

    if row.tipCopper then
        rowFrame.tipText:SetText(Display.FormatCopper(row.tipCopper))
        if row.tipCopper < 0 then
            rowFrame.tipText:SetTextColor(NEGATIVE_TIP_RED, NEGATIVE_TIP_GREEN, NEGATIVE_TIP_BLUE)
        else
            rowFrame.tipText:SetTextColor(1, 1, 1)
        end
    else
        rowFrame.tipText:SetText("")
    end

    rowFrame.uninviteButton:SetText(row.zoneMismatch and "|cff20ff20x|r" or "x")
    rowFrame:Show()
end

local goldEarnedText = mainWindow:CreateFontString(nil, "ARTWORK", "GameFontNormal")
goldEarnedText:SetPoint("BOTTOMLEFT", 12, 30)

-- Resets the session: gold earned, timer, and every row's request and tip.
local resetButton = CreateFrame("Button", nil, mainWindow)
resetButton:SetSize(16, 16)
resetButton:SetPoint("LEFT", goldEarnedText, "RIGHT", 6, 0)
resetButton:SetNormalTexture("Interface\\Buttons\\UI-RefreshButton")
resetButton:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
resetButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Reset the session")
    GameTooltip:Show()
end)
resetButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

local sessionTimeText = mainWindow:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
sessionTimeText:SetPoint("BOTTOMLEFT", 12, 10)

-- One button that pauses a running session and resumes a paused one; its
-- label is the action a click takes.
local pauseResumeButton = CreateFrame("Button", nil, mainWindow, "UIPanelButtonTemplate")
pauseResumeButton:SetSize(70, 20)
pauseResumeButton:SetPoint("BOTTOMRIGHT", -12, 8)

-- Redraws the session time, gold per hour and the pause button's label;
-- called every second.
local function RefreshTimer()
    if not mainWindow:IsShown() then return end
    local session = MagePortalSellerSession
    local goldPerHourCopper = Display.GoldPerHourCopper(
        session.goldEarnedCopper, session.elapsedSeconds)
    local goldPerHourText = goldPerHourCopper and Display.FormatCopper(goldPerHourCopper) or "-"
    local pausedSuffix = session.isPaused and " (paused)" or ""
    sessionTimeText:SetText(string.format("Session: %s%s     %s / hour",
        Display.FormatDuration(session.elapsedSeconds), pausedSuffix, goldPerHourText))
    pauseResumeButton:SetText(session.isPaused and "Resume" or "Pause")
end

pauseResumeButton:SetScript("OnClick", function()
    Session.SetPaused(MagePortalSellerSession, not MagePortalSellerSession.isPaused)
    RefreshTimer()
end)
MagePortalSeller.RefreshTimer = RefreshTimer

-- True when a table redraw was skipped during combat; the redraw runs as
-- soon as combat ends.
local isRedrawPendingAfterCombat = false

-- Redraws the member table and the stats from the session and the roster.
-- During combat only the stats change: the rows hold secure buttons.
local function RefreshMainWindow()
    if not mainWindow:IsShown() then return end
    goldEarnedText:SetText("Gold earned: "
        .. Display.FormatCopper(MagePortalSellerSession.goldEarnedCopper))
    RefreshTimer()
    if InCombatLockdown() then
        isRedrawPendingAfterCombat = true
        return
    end
    isRedrawPendingAfterCombat = false
    local isInRaid = IsInRaid()
    notInRaidText:SetShown(not isInRaid)
    local rows = {}
    if isInRaid then
        rows = Session.BuildRows(MagePortalSellerSession,
            MagePortalSeller.GatherRoster(), UnitGUID("player"))
    end
    for rowIndex, row in ipairs(rows) do
        rowFrames[rowIndex] = rowFrames[rowIndex] or CreateRowFrame(rowIndex)
        BindRow(rowFrames[rowIndex], row)
    end
    for rowIndex = #rows + 1, #rowFrames do
        rowFrames[rowIndex].boundRow = nil
        rowFrames[rowIndex]:Hide()
    end
    tableContent:SetHeight(math.max(#rows, 1) * ROW_HEIGHT)
end
MagePortalSeller.RefreshWindows = RefreshMainWindow

resetButton:SetScript("OnClick", function()
    Session.Reset(MagePortalSellerSession)
    MagePortalSeller.RefreshWindows()
end)

mainWindow:SetScript("OnShow", function() MagePortalSeller.RefreshWindows() end)

-- Shows the window; does nothing when it is already open.
function MagePortalSeller.OpenMainWindow()
    if mainWindow:IsShown() or RefuseDuringCombat() then return end
    mainWindow:Show()
end

-- Catches up on a table redraw that combat held back, and drops a window
-- being dragged when combat starts.
local combatEndFrame = CreateFrame("Frame")
combatEndFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
-- Fires just before combat lockdown starts: the last moment a drag in
-- progress can still be dropped.
combatEndFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
combatEndFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        FinishWindowDrag()
    elseif isRedrawPendingAfterCombat then
        MagePortalSeller.RefreshWindows()
    end
end)

-- The saved position is read once the saved variables are loaded.
local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function()
    local position = MagePortalSellerDB.mainWindowPosition
    mainWindow:ClearAllPoints()
    mainWindow:SetPoint(position.point, UIParent, position.relativePoint, position.x, position.y)
end)
