# Quick Actions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Left click a member's name to target, square-mark and trade them, right click it for the player menu, right click their request for a quick whisper menu edited on the options page.

**Architecture:** Pure parsing in Config.lua (offline tested); WoW glue in MainWindow.lua (secure name button, menus, combat guards) and Options.lua (sixth list box). Every action goes by the row's displayed name, never a stored raid slot.

**Tech Stack:** Lua 5.1, WoW Forever client (Interface 16001), luajit for offline tests.

**Spec:** docs/superpowers/specs/2026-12-03-quick-actions-design.md

## Global Constraints

- Pure files (Config.lua) reference no WoW global.
- 4-space indent, double quotes, descriptive names, a comment above every non-obvious declaration, chat prefix `|cff33ff99MPS|r `.
- Only APIs verified on Forever: `/target <full name>` macro, `InitiateTrade(unit)`, `UnitPopup_OpenMenu`, `MenuUtil.CreateContextMenu`, `SecureActionButtonTemplate` (standard), `SendChatMessage` WHISPER to a spaced name.
- Tests: `for t in tests/*_test.lua; do luajit $t; done`; syntax: `luajit -bl <file>`.

## Review Focus

1. Combat: any `SetAttribute`, `Show`/`Hide`, `SetPoint`, `StartMoving` on the main window or rows while `InCombatLockdown()` — must be deferred or refused, never attempted.
2. Secure button registering both down and up clicks would trade twice; register up clicks only.
3. A row whose member left between redraw and click: right click finds no slot and must do nothing rather than error.
4. A nil row name (roster entry with no name yet): name button must not get `/target nil` or `/target ?`.
5. Empty quick whisper list: menu shows the hint line, never an empty menu or error.
6. Re-clicking a buyer who already has the square must not remove it (SetRaidTarget toggles).

---

### Task 1: Quick whispers setting

**Files:**
- Modify: `Config.lua` (userOwnedListKeys, new `Config.ParseSentenceList`)
- Modify: `Core.lua` (defaultSettings `quickWhispers = {}`)
- Modify: `Options.lua` (`CreateWordListBox` gains `parseText` and `hasResetButton`; sixth box)
- Test: `tests/config_test.lua`

**Interfaces:**
- Produces: `Config.ParseSentenceList(text) -> array of strings`; `MagePortalSellerDB.quickWhispers` (array of strings).

- [ ] **Step 1: Failing tests** in `tests/config_test.lua`:
  - `ParseSentenceList("  Portal is up, click it! \n\nThanks\nThanks\n  ")` → `{ "Portal is up, click it!", "Thanks" }` (case and punctuation kept, trimmed, blank and repeat dropped).
  - `ParseSentenceList("")` → `{}`.
  - `ParseSentenceList("thanks\nThanks")` → `{ "thanks", "Thanks" }` (repeats are exact, case-sensitive).
  - `BackfillDefaults` with defaults `{ quickWhispers = {} }`: into `{}` gives an empty table that is not the defaults table; into `{ quickWhispers = { "Hi" } }` keeps `{ "Hi" }`.
- [ ] **Step 2:** `luajit tests/config_test.lua` — Expected: FAIL (ParseSentenceList nil).
- [ ] **Step 3:** Implement `Config.ParseSentenceList` (same line loop as ParseTermList, no `:lower()`); add `quickWhispers = true` to `userOwnedListKeys`; add `quickWhispers = {}` to `defaultSettings`.
- [ ] **Step 4:** Options: `CreateWordListBox(settingKey, labelText, offsetX, offsetY, parseText, hasResetButton)`; existing five pass `Config.ParseTermList, true`; add `CreateWordListBox("quickWhispers", "Quick whispers", 416, -250, Config.ParseSentenceList, false)`. Hint text gains "Quick whispers: one sentence per line."
- [ ] **Step 5:** All tests + `luajit -bl Options.lua Core.lua Config.lua` — Expected: all pass.
- [ ] **Step 6:** Commit `feat: add a quick whispers list to the options page`.

### Task 2: Name cell target, trade and player menu

**Files:**
- Modify: `MainWindow.lua` (name cell, combat guards), `Minimap.lua` comment only if behaviour text changes (it does not).

**Interfaces:**
- Consumes: `MagePortalSeller.GatherRoster()` entries `{ name, ... }` in raid order (index i is `"raid" .. i`).

- [ ] **Step 1:** Replace `rowFrame.nameText` with a `Button` from `SecureActionButtonTemplate`, no other template, sized to the name column, holding the name FontString and a hover highlight (`Interface\\QuestFrame\\UI-QuestTitleHighlight`, "ADD"). `RegisterForClicks("LeftButtonUp", "RightButtonUp")`; attribute `type1 = "macro"`.
- [ ] **Step 2:** `BindRow` sets `macrotext1 = "/target " .. row.name` when `row.name` is non-nil, else clears `type1` to nil (Review Focus 4).
- [ ] **Step 3:** `PostClick(button, mouseButton)`: left, only if `row.name` set → `if GetRaidTargetIndex("target") ~= SQUARE_RAID_TARGET_INDEX then SetRaidTarget("target", SQUARE_RAID_TARGET_INDEX) end` (constant 6, the call toggles), then `InitiateTrade("target")`; right → find index `i` in `GatherRoster()` whose `name == row.name`; if found `UnitPopup_OpenMenu("RAID", { unit = "raid" .. i, name = row.name })`, else nothing.
- [ ] **Step 4:** Combat guards: `RefreshMainWindow` while `InCombatLockdown()` updates gold/timer text only and sets `isRedrawPendingAfterCombat`; a `PLAYER_REGEN_ENABLED` handler redraws when pending. Close button, title-bar drag start and `OpenMainWindow` print `"not during combat"` via the MPS prefix instead of acting. Reset button calls the guarded refresh.
- [ ] **Step 5:** All tests + `luajit -bl MainWindow.lua` — Expected: pass. (Glue: no offline test; verified in game.)
- [ ] **Step 6:** Commit `feat: left click a member's name to target, square-mark and trade, right click for the player menu`.

### Task 3: Quick whisper menu on the request cell

**Files:** Modify `MainWindow.lua`.

- [ ] **Step 1:** Request cell `OnMouseUp(cell, mouseButton)`: on `"RightButton"` with a bound row name, `MenuUtil.CreateContextMenu(cell, generator)`; generator adds title `"Whisper " .. name`, then one `CreateButton(sentence, ...)` per `MagePortalSellerDB.quickWhispers` entry that calls `SendChatMessage(sentence, "WHISPER", nil, name)`; with an empty list, a single title line `"No quick whispers: add them in /mps config"` (Review Focus 5).
- [ ] **Step 2:** All tests + `luajit -bl MainWindow.lua`.
- [ ] **Step 3:** README: Main window section documents the three clicks, the combat freeze and the Quick whispers box; Options page section mentions the sixth box. Commit `feat: right click a member's request for a quick whisper menu`.

### In-game checklist (for the user)

Left click name → target + square marker + trade (and nothing doubled); click the same buyer again → square stays; click another buyer → square moves; out of range → target only; right click name → player menu; right click request → whisper menu, whisper arrives; empty list → hint; enter combat → table stops updating, close prints "not during combat", catches up after combat; quick whispers survive logout.
