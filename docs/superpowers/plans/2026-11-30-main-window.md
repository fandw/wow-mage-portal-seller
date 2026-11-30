# Main Window, Loose Match Window and Session Stats Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the addon's chat output with a movable main window (group members, requests, tips, uninvite buttons, session gold/time/GPH) and an attached loose match window.

**Architecture:** Formatting and bookkeeping go in pure, `luajit`-tested files (`Display.lua`, `Session.lua`, `LooseList.lua`, plus a small `ZonePolicy.lua` change). WoW glue only gathers live state and draws: `Core.lua` (roster, pending invites, session timer), new `TradeTracker.lua`, new `MainWindow.lua`, new `LooseWindow.lua`. Every per-player record is keyed by GUID.

**Tech Stack:** Lua 5.1 (WoW Forever client, `Interface: 16001`), LuaJIT for offline tests. No libraries.

**Spec:** `docs/superpowers/specs/2026-11-30-main-window-design.md`

## Global Constraints

- Files marked "MUST NOT reference any WoW global" (`Display.lua`, `Session.lua`, `LooseList.lua`, `ZonePolicy.lua`) stay loadable by plain `luajit` via `dofile`, start with `local _, MagePortalSeller = ...` / `MagePortalSeller = MagePortalSeller or {}`, and end with `return <Module>`.
- No library dependencies. Frame templates limited to `UIPanelButtonTemplate`, `UIPanelScrollFrameTemplate` (proven on Forever).
- Match existing style: 4-space indent, double quotes, descriptive names, a comment above every non-obvious declaration, chat output prefixed `|cff33ff99MPS|r `.
- Per-player records keyed by GUID, never by name. Names are for display, `UninviteUnit(name)` and the whisper only.
- Exact copy: whisper `"sorry, wrong city"`; window title `"Mage Portal Seller"`; loose window title `"Loose matches"`.
- Caps: name column 15 characters, message columns 30 characters, loose list 50 entries, pending invites 300 seconds, GPH shown as `-` under 60 seconds of session.
- Raid only: parties are not verified (spec "Open item"); do not add party code.
- Run every offline test from the project root: `for t in tests/*_test.lua; do luajit $t || echo "FAILED: $t"; done`
- Syntax-check WoW glue files with `luajit -bl <file> >/dev/null`.

## Review Focus

1. **Item links and colour codes in a buyer's message.** Chat text arrives with `|c...|r` and `|H...|h[Name]|h` escapes; truncating raw text can cut an escape in half and render garbage. The request cell must show the visible text (`[Name]`), truncated by visible characters. → Task 1 test "an item link truncates by its visible text".
2. **An empty roster during a loading screen or disconnect.** Pruning on `GetNumGroupMembers() == 0` would wipe every saved message and tip. → Task 5 guards with `IsInGroup()`; in-game step 5.6.
3. **The same member trading more than once, in both directions.** Tips must accumulate, and the total must equal the sum. → Task 2 test "two trades with one member accumulate, a negative one subtracts".
4. **A trade with someone who left the group before it completed, or with a non-member.** Must record nothing. → Task 6 in-game step 6.4.
5. **A saved session from nothing or from an older shape** (first login after the update, missing fields). Must not error. → Task 2 tests for `Backfill` of `nil` fields.

---

### Task 1: Display.lua (pure formatting)

**Files:**
- Create: `Display.lua`
- Test: `tests/display_test.lua`
- Modify: `MagePortalSeller.toc` (add `Display.lua` after `ZonePolicy.lua`)

**Interfaces:**
- Produces, on `MagePortalSeller.Display`:
  - `StripChatEscapes(text) -> string`
  - `ShortenName(fullName) -> string`
  - `TruncateText(text, maximumCharacters) -> shownText, wasTruncated`
  - `FormatCopper(copper) -> string`
  - `FormatDuration(seconds) -> string`
  - `GoldPerHourCopper(goldEarnedCopper, elapsedSeconds) -> number|nil`

- [ ] **Step 1: Write the failing test** `tests/display_test.lua`, harness copied from `tests/config_test.lua` (`checkCount`, `failureCount`, `fail`, `expectEqual`, summary line, `os.exit`). Assertions:

```lua
local Display = dofile("Display.lua")
-- ShortenName
expectEqual("a 15 character name shows in full", Display.ShortenName("Abcdefg Hijklmn"), "Abcdefg Hijklmn")
expectEqual("a 16 character name shows the first name only", Display.ShortenName("Abcdefgh Hijklmn"), "Abcdefgh")
expectEqual("Stormgale Swiftcurrent shows as Stormgale", Display.ShortenName("Stormgale Swiftcurrent"), "Stormgale")
expectEqual("a one word name is unchanged", Display.ShortenName("Ebull"), "Ebull")
-- TruncateText
local thirty = string.rep("a", 30)
local shown, cut = Display.TruncateText(thirty, 30)
expectEqual("exactly 30 characters is not truncated", shown, thirty); expectEqual("...flag", cut, false)
shown, cut = Display.TruncateText(thirty .. "b", 30)
expectEqual("31 characters truncates to 27 plus ...", shown, string.rep("a", 27) .. "..."); expectEqual("...flag", cut, true)
shown = Display.TruncateText(string.rep("传", 31), 30)
expectEqual("multi-byte characters count as one each", shown, string.rep("传", 27) .. "...")
-- StripChatEscapes
expectEqual("an item link becomes its visible text",
    Display.StripChatEscapes("wtb |cff0070dd|Hitem:1234::::::::60:::::|h[Runecloth]|h|r port"), "wtb [Runecloth] port")
expectEqual("an item link truncates by its visible text",
    (Display.TruncateText(Display.StripChatEscapes("|cff0070dd|Hitem:1:|h[" .. string.rep("x", 40) .. "]|h|r"), 30)),
    "[" .. string.rep("x", 26) .. "...")
expectEqual("a texture escape is removed", Display.StripChatEscapes("hi |TInterface\\Icons\\X:0|t there"), "hi  there")
expectEqual("plain text is unchanged", Display.StripChatEscapes("WTB port to TB"), "WTB port to TB")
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
```

- [ ] **Step 2: Run to verify it fails.** Run: `luajit tests/display_test.lua`. Expected: error `cannot open Display.lua`.

- [ ] **Step 3: Implement `Display.lua`.** Pure. Notes the tests do not determine:
  - UTF-8 character iteration: `text:gmatch("[%z\1-\127\194-\244][\128-\191]*")`.
  - `StripChatEscapes` order: links first `gsub("|H.-|h(.-)|h", "%1")`, then `gsub("|T.-|t", "")`, `gsub("|c%x%x%x%x%x%x%x%x", "")`, `gsub("|r", "")`. Return only the string (wrap in parentheses).
  - `GoldPerHourCopper` floors to whole copper.

- [ ] **Step 4: Run to verify it passes.** Run: `luajit tests/display_test.lua`. Expected: `N checks, 0 failures`.

- [ ] **Step 5: Commit.** `git add Display.lua tests/display_test.lua MagePortalSeller.toc && git commit -m "feat: add pure display formatting for names, messages, gold and time"`

---

### Task 2: Session.lua (pure session bookkeeping)

**Files:**
- Create: `Session.lua`
- Test: `tests/session_test.lua`
- Modify: `MagePortalSeller.toc` (add `Session.lua` after `Display.lua`)

**Interfaces:**
- Session table shape (spec "Session"): `{ elapsedSeconds, goldEarnedCopper, requestMessageByGuid, tipCopperByGuid, zoneMismatchByGuid }`.
- Produces, on `MagePortalSeller.Session`:
  - `Backfill(session) -> session` (accepts `nil`, returns a filled table; fills missing fields in place otherwise)
  - `Reset(session)` (in place)
  - `AddElapsed(session, seconds)`
  - `RecordRequest(session, guid, message)`
  - `RecordTrade(session, guid, netCopper)`
  - `RecordZoneMismatch(session, guid, zone)`
  - `PruneDeparted(session, presentGuidSet)` — `presentGuidSet` is `guid -> true`
  - `BuildRows(session, roster, sellerGuid) -> rows` — `roster` entries `{ name, level, zone, online, guid }`; rows `{ guid, name, level, requestMessage, tipCopper, zoneMismatch }` (`tipCopper` and `requestMessage` nil when absent, `zoneMismatch` the zone string or nil)

- [ ] **Step 1: Write the failing test** `tests/session_test.lua`, same harness. Cases (each builds its own session with `Session.Backfill(nil)`):
  - "backfill of nil gives an empty session": `elapsedSeconds == 0`, `goldEarnedCopper == 0`, the three maps are tables.
  - "backfill keeps saved values and fills missing maps": input `{ elapsedSeconds = 50, goldEarnedCopper = 300 }` keeps 50 and 300, maps become tables, and the returned table is the input table.
  - "two trades with one member accumulate, a negative one subtracts": `RecordTrade(s, "G1", 10000)`, `RecordTrade(s, "G1", -2500)`, `RecordTrade(s, "G2", 500)` → `tipCopperByGuid.G1 == 7500`, `G2 == 500`, `goldEarnedCopper == 8000`.
  - "pruning drops a departed member but keeps the total": after a request, trade and mismatch for `G1` and `G2`, `PruneDeparted(s, { G2 = true })` → no `G1` in any map, `G2` kept in all, `goldEarnedCopper` unchanged.
  - "rows skip the seller and keep roster order": roster `{ {name="Song Ye",guid="ME",level=60}, {name="Song Yan",guid="G1",level=60}, {name="Fkiliyaku Bank",guid="G2",level=0} }` with a request and a 200 copper tip for `G1` and mismatch `"Undercity"` for `G1` → two rows, `rows[1].name == "Song Yan"`, `rows[1].requestMessage == "WTB port to TB"`, `rows[1].tipCopper == 200`, `rows[1].zoneMismatch == "Undercity"`, `rows[2].name == "Fkiliyaku Bank"`, `rows[2].tipCopper == nil`, `rows[2].level == 0`.
  - "reset empties everything": after data and `AddElapsed(s, 12.5)`, `Reset(s)` → zero numbers, empty maps (`next(map) == nil`), same table identity.
  - "elapsed accumulates": `AddElapsed(s, 1.5)` twice → `3`.

- [ ] **Step 2: Run to verify it fails.** Run: `luajit tests/session_test.lua`. Expected: `cannot open Session.lua`.

- [ ] **Step 3: Implement `Session.lua`.** Pure; `Reset` clears in place (the saved-variable global must keep pointing at the same table).

- [ ] **Step 4: Run to verify it passes.** Run: `luajit tests/session_test.lua`. Expected: `0 failures`.

- [ ] **Step 5: Commit.** `git add Session.lua tests/session_test.lua MagePortalSeller.toc && git commit -m "feat: add pure session bookkeeping for gold, time and per-member records"`

---

### Task 3: LooseList.lua (pure loose match list)

**Files:**
- Create: `LooseList.lua`
- Test: `tests/looselist_test.lua`
- Modify: `MagePortalSeller.toc` (add after `Session.lua`)

**Interfaces:**
- Produces, on `MagePortalSeller.LooseList`:
  - `Add(list, guid, name, message)` — list is an array, newest first, entries `{ guid, name, message }`
  - `Remove(list, guid) -> removedEntry|nil`
  - constant `LooseList.MAXIMUM_ENTRIES = 50`

- [ ] **Step 1: Write the failing test** `tests/looselist_test.lua`, same harness:
  - "newest is first": add G1 then G2 → `list[1].guid == "G2"`.
  - "a second match from the same player replaces and moves to the top": add G1 "a", G2 "b", G1 "c" → `#list == 2`, `list[1].guid == "G1"`, `list[1].message == "c"`.
  - "the cap drops the oldest": add 51 distinct GUIDs `G1..G51` → `#list == 50`, `list[1].guid == "G51"`, `list[50].guid == "G2"`.
  - "remove returns the entry and drops it": remove G1 → returned `.message == "c"`, list no longer contains G1; removing an absent GUID returns nil.

- [ ] **Step 2: Run to verify it fails.** Run: `luajit tests/looselist_test.lua`. Expected: `cannot open LooseList.lua`.
- [ ] **Step 3: Implement `LooseList.lua`.**
- [ ] **Step 4: Run to verify it passes.** Expected: `0 failures`.
- [ ] **Step 5: Commit.** `git add LooseList.lua tests/looselist_test.lua MagePortalSeller.toc && git commit -m "feat: add pure loose match list with per-player dedupe and a 50 entry cap"`

---

### Task 4: ZonePolicy passes the GUID through

**Files:**
- Modify: `ZonePolicy.lua:27-48`
- Test: `tests/zonepolicy_test.lua`

**Interfaces:**
- Changes: roster entries may carry `guid`; `mismatched` entries become `{ name, zone, guid }`. Nothing else changes.

- [ ] **Step 1: Write the failing test.** Add to `tests/zonepolicy_test.lua`, after the existing cases:

```lua
checkCount = checkCount + 1
local _, guidMismatched = ZonePolicy.Evaluate({ Buyer = 10 },
    { { name = "Buyer", zone = "Undercity", online = true, guid = "Player-1-AB" } }, "Orgrimmar")
if not guidMismatched[1] or guidMismatched[1].guid ~= "Player-1-AB" then
    fail("a mismatch carries the roster GUID")
end
```

- [ ] **Step 2: Run to verify it fails.** Run: `luajit tests/zonepolicy_test.lua`. Expected: `FAIL: a mismatch carries the roster GUID`.
- [ ] **Step 3: Add `guid = member.guid` to the mismatched entry; update the roster comment.**
- [ ] **Step 4: Run all tests.** Expected: every file `0 failures`.
- [ ] **Step 5: Commit.** `git add ZonePolicy.lua tests/zonepolicy_test.lua && git commit -m "feat: carry the member GUID on zone mismatches"`

---

### Task 5: Core wiring — session, roster, pending invites, loose list

**Files:**
- Modify: `Core.lua`
- Modify: `MagePortalSeller.toc` (add `## SavedVariablesPerCharacter: MagePortalSellerSession`)

**Interfaces:**
- Consumes: `Session.*` (Task 2), `LooseList.*` (Task 3), `ZonePolicy` with GUIDs (Task 4).
- Produces, on `MagePortalSeller`:
  - `GatherRoster() -> array of { name, level, zone, online, guid }` — `GetRaidRosterInfo(index)` returns 1, 4, 7, 8 and `UnitGUID("raid" .. index)`, for `index = 1, GetNumGroupMembers()`
  - `looseMatches` — the `LooseList` array
  - `InviteLooseMatch(guid) -> invited:boolean, reason:string` — reasons are `GroupPolicy` reasons or `"not-listed"`
  - `RefreshWindows()` — Core defines a no-op; `MainWindow.lua` replaces it. Core calls it after any session, roster or loose list change.
  - `MagePortalSellerSession` global, backfilled on `ADDON_LOADED`

- [ ] **Step 1: Session load and timer.** On `ADDON_LOADED`: `MagePortalSellerSession = Session.Backfill(MagePortalSellerSession)`. A hidden frame's `OnUpdate` accumulates elapsed time and calls `Session.AddElapsed` once at least 1 second has built up (pass the accumulated amount, keep fractions), then calls `MagePortalSeller.RefreshTimer()` if defined. It must not run before `ADDON_LOADED` has set the session.

- [ ] **Step 2: `GatherRoster` and pending invites.** Replace the inline roster loop in `CheckJoinedBuyersZones` with `GatherRoster()`. Add `pendingRequestByGuid` (guid -> `{ message, invitedAt }`), keyed by `senderGuid`, falling back to the realm-stripped name when the GUID is nil or `""`. A real invite in `HandleCandidate` stores `{ message = text, invitedAt = now }`.

- [ ] **Step 3: Roster sync.** A new `SyncSessionWithRoster()` runs on `GROUP_ROSTER_UPDATE` and inside each zone re-check: drops pending requests older than 300 seconds; moves pending GUIDs now in the roster into `Session.RecordRequest`; if `IsInGroup()`, `Session.PruneDeparted` with the roster's GUID set; then `RefreshWindows()`. When not in a group it prunes nothing.

- [ ] **Step 4: Zone mismatch to the session.** In `CheckJoinedBuyersZones`, each mismatch also calls `Session.RecordZoneMismatch(session, member.guid, member.zone)`. Keep the chat line, the sound and the `QueueZoneMismatchRemoval` call for now (Task 7 removes them with the old button).

- [ ] **Step 5: Loose list and `InviteLooseMatch`.** A loose match also calls `LooseList.Add(looseMatches, guidOrName, sender, text)` and `RefreshWindows()`; keep its chat line until Task 8. `InviteLooseMatch(guid)`: find the entry, run `GroupPolicy.Evaluate(GatherGroupState(StripRealm(entry.name)))`; if allowed, `C_PartyInfo.InviteUnit(entry.name)`, add to `pendingRequestByGuid` and `pendingZoneCheckByPlayer`, `LooseList.Remove`, `RefreshWindows()`, return `true, "ok"`. No throttle, no sound, and it invites in dry run.

- [ ] **Step 6: Verify.** `luajit -bl Core.lua >/dev/null` and all offline tests pass. In game (restart the client for the `.toc` change): get invited a buyer; `/dump MagePortalSellerSession.requestMessageByGuid` shows their GUID and message after they join; `/reload` and dump again: still there. Zone into an instance or through a loading screen while grouped: the map is not emptied. `/dump MagePortalSellerSession.elapsedSeconds` grows between two dumps.

- [ ] **Step 7: Commit.** `git add Core.lua MagePortalSeller.toc && git commit -m "feat: keep a saved per-character session of requests, zone mismatches and elapsed time"`

---

### Task 6: TradeTracker.lua — tips from completed trades

**Files:**
- Create: `TradeTracker.lua` (WoW glue, no offline tests)
- Modify: `MagePortalSeller.toc` (add after `Core.lua`)

**Interfaces:**
- Consumes: `MagePortalSeller.GatherRoster()`, `MagePortalSeller.Session.RecordTrade`, `MagePortalSeller.RefreshWindows()`, `MagePortalSellerSession`.

- [ ] **Step 1: Implement the event flow from spec "Trade tracking".** Events: `TRADE_SHOW` (remember `UnitGUID("NPC")`, zero the captures), `TRADE_MONEY_CHANGED` and `TRADE_ACCEPT_UPDATE` (capture `GetTargetTradeMoney()` and `GetPlayerTradeMoney()`), `UI_INFO_MESSAGE` (second argument equal to `ERR_TRADE_COMPLETE`: if the GUID is in `GatherRoster()` and the net `target - player` is not 0, `RecordTrade` then `RefreshWindows()`; then forget the trade either way). Comment the verified facts the flow relies on (amounts read 0 from `TRADE_CLOSED` on; the partner is nil after close).

- [ ] **Step 2: Syntax check.** `luajit -bl TradeTracker.lua >/dev/null`.

- [ ] **Step 3: In game, with an alt in the raid.** Alt gives 1s: `/dump MagePortalSellerSession.tipCopperByGuid` shows the alt's GUID at `100` and `goldEarnedCopper` up by 100. Seller gives 1s back: tip `0`, total back down.

- [ ] **Step 4: Edge cases in game.** A cancelled trade with money in it changes nothing. A trade with a player outside the group changes nothing.

- [ ] **Step 5: Commit.** `git add TradeTracker.lua MagePortalSeller.toc && git commit -m "feat: record completed trades with group members as tips"`

---

### Task 7: MainWindow.lua — member table and session stats

**Files:**
- Create: `MainWindow.lua` (WoW glue)
- Delete: `ZoneRemoveButton.lua`
- Modify: `MagePortalSeller.toc` (add `MainWindow.lua` after `TradeTracker.lua`; remove `ZoneRemoveButton.lua`)
- Modify: `Core.lua` (defaults, zone mismatch chat line and queue call, "invited" line, `/mps window`)
- Modify: `Options.lua:146-180` (remove the zone mismatch heading and radios)
- Modify: `Minimap.lua` (shift-click)

**Interfaces:**
- Consumes: `Display.*`, `Session.BuildRows`, `Session.Reset`, `GatherRoster`, `RefreshWindows`, `MagePortalSellerSession`.
- Produces, on `MagePortalSeller`:
  - `RefreshWindows()` (replaces Core's no-op; redraws rows and stats when shown)
  - `RefreshTimer()` (redraws only the time and GPH line when shown)
  - `OpenMainWindow()` (shows; does nothing if already shown)
  - `mainWindow` — the frame, which `LooseWindow.lua` anchors to
  - `SetLooseWindowToggleHandler(handler)` — the `>>` button calls `handler()`; set by Task 8

- [ ] **Step 1: Build the window to spec "Main window".** Layout, columns, tooltips and colours per the spec sketch. Notes:
  - Named frame `MagePortalSellerMainWindow`, `SetClampedToScreen(true)`, dragged by the title area. Position saved on drag stop to `MagePortalSellerDB.mainWindowPosition = { point, relativePoint, x, y }` (add `mainWindowPosition = { point = "CENTER", relativePoint = "CENTER", x = 0, y = 0 }` to Core's `defaultSettings`), applied on `PLAYER_LOGIN`. Starts hidden.
  - Request text: `Display.TruncateText(Display.StripChatEscapes(message), 30)`; the tooltip shows the stripped full text only when truncated.
  - Tip colour: negative uses `NORMAL_FONT_COLOR` (gold), otherwise white.
  - The uninvite button for a row with `zoneMismatch`: green text (`|cff20ff20x|r`) and a tooltip "In <zone>: removes and whispers \"sorry, wrong city\"". Click: if `zoneMismatch`, `SendChatMessage("sorry, wrong city", "WHISPER", nil, name)` first; then `UninviteUnit(name)`.
  - The refresh icon: a small button with texture `Interface\\Buttons\\UI-RefreshButton`; click calls `Session.Reset(MagePortalSellerSession)` then `RefreshWindows()`.
  - A fixed pool of row frames in a `UIPanelScrollFrameTemplate` scroll child sized to the row count.

- [ ] **Step 2: Remove the old mechanism.** Delete `ZoneRemoveButton.lua` and its `.toc` line. In `Core.lua`: drop the `"%s is in %s, you are in %s"` print, the `zoneMismatchAction` branch, the `zoneMismatchAction` default, and the `"invited ..."` print; keep both sounds. In `Options.lua` drop the mismatch heading, `mismatchRadios`, `RefreshMismatchRadios`, `CreateMismatchRadio` and their calls.

- [ ] **Step 3: Openers.** `/mps window` calls `OpenMainWindow()`; add `window` to the help line. In `Minimap.lua` `OnClick`: `IsShiftKeyDown()` with the left button calls `MagePortalSeller.OpenMainWindow()` and returns without toggling; tooltip line becomes "Left click to toggle. Shift click for the window. Right click for options. Drag to move."

- [ ] **Step 4: Verify.** Syntax check `MainWindow.lua`, `Core.lua`, `Options.lua`, `Minimap.lua`; all offline tests pass; `grep -rn "ZoneRemoveButton\|QueueZoneMismatchRemoval\|zoneMismatchAction" --include="*.lua" --include="*.toc" .` prints nothing.

- [ ] **Step 5: In game** (restart the client for the `.toc` change). Shift-click opens; a second shift-click leaves it open; plain click still toggles the addon. A buyer joins: row with shortened name, level, message (hover a long one for the full text). Alt tips: tip cell and gold earned update. Seller gives gold: gold-coloured negative. A buyer from another city: green `x`, click whispers and removes, row disappears. A normal `x` removes without a whisper. Timer ticks in `h:mm:ss`; GPH shows `-` for the first minute. Refresh resets everything. Drag, `/reload`: same position, same rows.

- [ ] **Step 6: Commit.** `git add -A MainWindow.lua ZoneRemoveButton.lua MagePortalSeller.toc Core.lua Options.lua Minimap.lua && git commit -m "feat: add the main window with member table, uninvite buttons and session stats"`

---

### Task 8: LooseWindow.lua, last chat lines, README

**Files:**
- Create: `LooseWindow.lua` (WoW glue)
- Modify: `MagePortalSeller.toc` (add after `MainWindow.lua`)
- Modify: `Core.lua` (drop the loose match print)
- Modify: `README.md`

**Interfaces:**
- Consumes: `MagePortalSeller.mainWindow`, `SetLooseWindowToggleHandler`, `looseMatches`, `InviteLooseMatch`, `Display.*`.
- Produces: wraps `MagePortalSeller.RefreshWindows` so it also redraws the loose window (call the previous function first).

- [ ] **Step 1: Build the loose window to spec "Loose match window".** Parented to `mainWindow` so it hides with it; anchored `TOPLEFT` to the main window's `TOPRIGHT` and `BOTTOMLEFT` to its `BOTTOMRIGHT`; not movable; starts hidden; the `>>` handler toggles it. Columns name (`ShortenName`), message (as the request column, with tooltip), and an `Invite` button calling `InviteLooseMatch(guid)`; on `false` print `"could not invite <name>: <reason>"`.

- [ ] **Step 2: Drop the loose match chat line** in `HandleCandidate`. The only chat lines left from matching are the dry run lines.

- [ ] **Step 3: README.** Replace chat-output descriptions with the windows: the main window and how to open it (shift-click, `/mps window`), the columns, the green `x`, the session line and reset, the loose window and its invite button, that the remove-button option is gone, and `/mps window` in the command table. Remove the "Warn and show a remove button" text.

- [ ] **Step 4: Verify.** Syntax check; all offline tests pass; `grep -n "loose match, not invited\|Warn and show" Core.lua README.md` prints nothing.

- [ ] **Step 5: In game.** A loose line arrives: nothing in chat, entry in the loose window (open it with `>>`). Dragging the main window carries the loose window. Closing the main window hides both. `Invite` invites; the entry leaves the list; after they join, their row shows the message.

- [ ] **Step 6: Commit.** `git add LooseWindow.lua MagePortalSeller.toc Core.lua README.md && git commit -m "feat: move loose matches into an attached window with invite buttons"`
