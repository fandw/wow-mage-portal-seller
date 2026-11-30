-- Offline test for Display.lua. Run from the project root:
--   luajit tests/display_test.lua
-- Exits 1 if any expectation fails.
local Display = dofile("Display.lua")

local checkCount = 0
local failureCount = 0

local function fail(message)
    failureCount = failureCount + 1
    print("FAIL: " .. message)
end

local function expectEqual(label, actual, expected)
    checkCount = checkCount + 1
    if actual ~= expected then
        fail(string.format("%s\n  want %s\n  got  %s",
            label, tostring(expected), tostring(actual)))
    end
end

-- ShortenName
expectEqual("a 15 character name shows in full",
    Display.ShortenName("Abcdefg Hijklmn"), "Abcdefg Hijklmn")
expectEqual("a 16 character name shows the first name only",
    Display.ShortenName("Abcdefgh Hijklmn"), "Abcdefgh")
expectEqual("Stormgale Swiftcurrent shows as Stormgale",
    Display.ShortenName("Stormgale Swiftcurrent"), "Stormgale")
expectEqual("a one word name is unchanged", Display.ShortenName("Ebull"), "Ebull")
expectEqual("an accented 15 character name shows in full",
    Display.ShortenName("Éabcdef Hijklmn"), "Éabcdef Hijklmn")

-- TruncateText
local thirtyCharacters = string.rep("a", 30)
local shownText, wasTruncated = Display.TruncateText(thirtyCharacters, 30)
expectEqual("exactly 30 characters is not truncated", shownText, thirtyCharacters)
expectEqual("exactly 30 characters reports not truncated", wasTruncated, false)
shownText, wasTruncated = Display.TruncateText(thirtyCharacters .. "b", 30)
expectEqual("31 characters truncates to 27 plus ...", shownText, string.rep("a", 27) .. "...")
expectEqual("31 characters reports truncated", wasTruncated, true)
shownText = Display.TruncateText(string.rep("传", 31), 30)
expectEqual("multi-byte characters count as one each", shownText, string.rep("传", 27) .. "...")

-- StripChatEscapes
expectEqual("an item link becomes its visible text",
    Display.StripChatEscapes("wtb |cff0070dd|Hitem:1234::::::::60:::::|h[Runecloth]|h|r port"),
    "wtb [Runecloth] port")
expectEqual("an item link truncates by its visible text",
    (Display.TruncateText(Display.StripChatEscapes(
        "|cff0070dd|Hitem:1:|h[" .. string.rep("x", 40) .. "]|h|r"), 30)),
    "[" .. string.rep("x", 26) .. "...")
expectEqual("a texture escape is removed",
    Display.StripChatEscapes("hi |TInterface\\Icons\\X:0|t there"), "hi  there")
expectEqual("plain text is unchanged",
    Display.StripChatEscapes("WTB port to TB"), "WTB port to TB")

-- FormatCopper
expectEqual("zero", Display.FormatCopper(0), "0c")
expectEqual("copper only", Display.FormatCopper(7), "7c")
expectEqual("mixed units", Display.FormatCopper(120503), "12g 5s 3c")
expectEqual("zero units are left out", Display.FormatCopper(20000), "2g")
expectEqual("silver and copper", Display.FormatCopper(5003), "50s 3c")
expectEqual("negative", Display.FormatCopper(-15000), "-1g 50s")
expectEqual("negative copper", Display.FormatCopper(-1), "-1c")

-- FormatDuration
expectEqual("under a minute", Display.FormatDuration(9), "0:00:09")
expectEqual("minutes and seconds", Display.FormatDuration(249), "0:04:09")
expectEqual("across an hour", Display.FormatDuration(3725), "1:02:05")
expectEqual("hours are not padded", Display.FormatDuration(43200), "12:00:00")
expectEqual("fractions are floored", Display.FormatDuration(59.9), "0:00:59")

-- GoldPerHourCopper
expectEqual("under 60 seconds is nil", Display.GoldPerHourCopper(10000, 59), nil)
expectEqual("one hour", Display.GoldPerHourCopper(10000, 3600), 10000)
expectEqual("half an hour doubles", Display.GoldPerHourCopper(10000, 1800), 20000)
expectEqual("result is a whole copper", Display.GoldPerHourCopper(10, 7200), 5)

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
