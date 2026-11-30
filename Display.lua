-- Pure text formatting for the windows: names, messages, gold and time.
-- MUST NOT reference any WoW global: the windows hand in plain values, so
-- the formatting is testable outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local Display = {}
MagePortalSeller.Display = Display

-- Longest name the name column shows in full.
local MAXIMUM_NAME_CHARACTERS = 15
-- Matches one UTF-8 encoded character, so lengths count what the player
-- sees and a multi-byte character is never cut in half.
local UTF8_CHARACTER_PATTERN = "[%z\1-\127\194-\244][\128-\191]*"
local COPPER_PER_SILVER = 100
local COPPER_PER_GOLD = 10000
local SECONDS_PER_HOUR = 3600
-- Below this the gold-per-hour figure is nil: one early tip divided by a
-- few seconds would show an absurd rate.
local MINIMUM_SECONDS_FOR_GOLD_PER_HOUR = 60

-- Removes the chat escapes a message arrives with, keeping what the player
-- sees: an item link becomes its "[Name]" text, colour codes and inline
-- textures disappear. Truncating raw text could cut an escape in half and
-- render garbage.
function Display.StripChatEscapes(text)
    local strippedText = text:gsub("|H.-|h(.-)|h", "%1")
    strippedText = strippedText:gsub("|T.-|t", "")
    strippedText = strippedText:gsub("|c%x%x%x%x%x%x%x%x", "")
    strippedText = strippedText:gsub("|r", "")
    return strippedText
end

-- Number of characters the player sees, not bytes.
local function CountCharacters(text)
    local characterCount = 0
    for _ in text:gmatch(UTF8_CHARACTER_PATTERN) do
        characterCount = characterCount + 1
    end
    return characterCount
end

-- The full "First Last" name when it fits the column, otherwise the first
-- name alone; never a cut-off last name.
function Display.ShortenName(fullName)
    if CountCharacters(fullName) <= MAXIMUM_NAME_CHARACTERS then return fullName end
    return fullName:match("^(%S+)") or fullName
end

-- Returns shownText, wasTruncated. Text over the limit keeps its first
-- maximumCharacters - 3 characters and gains "...", so the result is
-- exactly maximumCharacters long.
function Display.TruncateText(text, maximumCharacters)
    local characters = {}
    for character in text:gmatch(UTF8_CHARACTER_PATTERN) do
        characters[#characters + 1] = character
    end
    if #characters <= maximumCharacters then return text, false end
    return table.concat(characters, "", 1, maximumCharacters - 3) .. "...", true
end

-- "12g 5s 3c" with zero units left out, "0c" for zero, and a leading "-"
-- for a negative amount.
function Display.FormatCopper(copper)
    local absoluteCopper = math.abs(copper)
    local gold = math.floor(absoluteCopper / COPPER_PER_GOLD)
    local silver = math.floor((absoluteCopper % COPPER_PER_GOLD) / COPPER_PER_SILVER)
    local remainingCopper = absoluteCopper % COPPER_PER_SILVER
    local parts = {}
    if gold > 0 then parts[#parts + 1] = gold .. "g" end
    if silver > 0 then parts[#parts + 1] = silver .. "s" end
    if remainingCopper > 0 then parts[#parts + 1] = remainingCopper .. "c" end
    if #parts == 0 then return "0c" end
    local sign = copper < 0 and "-" or ""
    return sign .. table.concat(parts, " ")
end

-- "h:mm:ss" with unpadded hours; fractions of a second are dropped.
function Display.FormatDuration(seconds)
    local wholeSeconds = math.floor(seconds)
    local hours = math.floor(wholeSeconds / SECONDS_PER_HOUR)
    local minutes = math.floor((wholeSeconds % SECONDS_PER_HOUR) / 60)
    return string.format("%d:%02d:%02d", hours, minutes, wholeSeconds % 60)
end

-- Whole copper per hour, or nil while the session is under a minute old.
function Display.GoldPerHourCopper(goldEarnedCopper, elapsedSeconds)
    if elapsedSeconds < MINIMUM_SECONDS_FOR_GOLD_PER_HOUR then return nil end
    return math.floor(goldEarnedCopper * SECONDS_PER_HOUR / elapsedSeconds)
end

return Display
