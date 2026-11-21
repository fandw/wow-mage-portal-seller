# Forever Zone Check and Options Screen Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove the Shattrath references, flag (or remove) invited buyers who join from another zone, and add an in-game options page for the word lists and numeric settings.

**Architecture:** Decisions stay in pure, offline-tested files (`Config.lua` gains parsing/validation helpers, new `ZonePolicy.lua` decides zone mismatches). WoW glue (`Core.lua` roster wiring, new `Options.lua` settings page, `Minimap.lua` right-click) only gathers live state and calls them.

**Tech Stack:** Lua 5.1 (WoW client, Mainline API family), LuaJIT for offline tests, WoW `Settings` API. No libraries.

**Spec:** `docs/superpowers/specs/2026-11-20-forever-zone-check-and-options-design.md`

## Global Constraints

- Target client: WoW Forever 1.60.1, TOC `## Interface: 16001`, level cap 60.
- Files marked "MUST NOT reference any WoW global" (`Matcher.lua`, `Config.lua`, `GroupPolicy.lua`, `ZonePolicy.lua`, `MinimapPlacement.lua`) stay loadable by plain `luajit` via `dofile`.
- No library dependencies (no Ace3, no LibStub).
- Match existing style: 4-space indent, double quotes, descriptive names, a comment above every non-obvious declaration, chat output prefixed `|cff33ff99MPS|r `.
- Run every offline test from the project root: `for t in tests/*_test.lua; do luajit $t || echo "FAILED: $t"; done`
- Syntax-check WoW glue files (which cannot run offline) with: `for f in *.lua; do luajit -b "$f" /dev/null || echo "SYNTAX: $f"; done`
- Commit messages follow the repo style (`feat:`, `fix:`, `docs:`, `test:`) and end with the line `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

---

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `tests/matcher_test.lua` | modify | Shattrath fixture lines become Forever capitals |
| `Config.lua` | modify | all word lists user-owned; `ParseTermList`, `FormatTermList`, `ParseBoundedInteger` |
| `tests/config_test.lua` | modify | ownership change + helper tests |
| `ZonePolicy.lua` | create | pure: which pending buyers are resolved / mismatched |
| `tests/zonepolicy_test.lua` | create | ZonePolicy tests |
| `Core.lua` | modify | publish defaults, new setting, pending table, roster check, `/mps config` |
| `Options.lua` | create | Settings page (WoW glue, no offline tests) |
| `Minimap.lua` | modify | right-click opens options |
| `MagePortalSeller.toc` | modify | load `ZonePolicy.lua` and `Options.lua` |
| `README.md` | modify | Shattrath example, Tuning rewrite, options and zone-check docs |
| spec | modify | record probe results |

---

### Task 1: Probe the live client (seller runs this)

The implementer cannot run the game. These facts gate Tasks 5 and 6. Record the results in the spec, in a new "Verified API facts (Forever)" table under "Verify in game before relying on it".

**Files:**
- Modify: `docs/superpowers/specs/2026-11-20-forever-zone-check-and-options-design.md`

- [ ] **Step 1: Seller runs these in game, solo**

```
/dump GetRealZoneText()
/dump UninviteUnit, C_PartyInfo.UninviteUnit
/dump SOUNDKIT.RAID_WARNING
/dump Settings.RegisterCanvasLayoutCategory, Settings.RegisterAddOnCategory, Settings.OpenToCategory
/run print(pcall(CreateFrame,"ScrollFrame",nil,UIParent,"UIPanelScrollFrameTemplate"))
/run print(pcall(CreateFrame,"EditBox",nil,UIParent,"InputBoxTemplate"))
/run print(pcall(CreateFrame,"CheckButton",nil,UIParent,"UIRadioButtonTemplate"))
/run print(pcall(CreateFrame,"Button",nil,UIParent,"UIPanelButtonTemplate"))
```

(Each `/run` stays under the 255-character chat limit.)

Expected: a zone name such as `"Orgrimmar"`; at least one of the two uninvite values is a function; a number for `RAID_WARNING`; three functions; four `true` lines.

- [ ] **Step 2: Seller runs this in a party with a friend who is in a different zone**

```
/run for i = 1, GetNumGroupMembers() do print(i, GetRaidRosterInfo(i)) end
```

Expected: one line per member including the seller; the 7th value is the member's zone name, the 8th is `true` for online members. If the values are all nil in a party (raid-only API), STOP and report: Task 5's roster source must change.

- [ ] **Step 3: Record results in the spec**

Add under "Verify in game before relying on it":

```markdown
### Verified API facts (Forever)

Probed in the live client on <date>, build 70959.

| Fact | Result | Consequence |
|------|--------|-------------|
| `GetRealZoneText()` in a capital | `<value>` | the seller zone string |
| `GetRaidRosterInfo` in a party | `<zone at return 7, online at return 8 / nil>` | roster source for the zone check |
| `UninviteUnit` / `C_PartyInfo.UninviteUnit` | `<function/nil>` / `<function/nil>` | the remove call used in Core.lua |
| `SOUNDKIT.RAID_WARNING` | `<number>` | the mismatch sound |
| `Settings.*` canvas API | `<functions>` | options page registration |
| Templates | `<results>` | options page widgets |
```

Also change the spec's ZonePolicy paragraph "A zone of nil, `""` or `"Offline"` is not usable" to: "A member who is offline (roster return 8 false) or whose zone is nil or `""` is not usable" — the online flag is locale-independent, the `"Offline"` string is not.

- [ ] **Step 4: Commit**

```bash
git add docs/superpowers/specs/2026-11-20-forever-zone-check-and-options-design.md
git commit -m "docs: record Forever API probe results for the zone check and options page"
```

---

### Task 2: Shattrath cleanup

**Files:**
- Modify: `tests/matcher_test.lua`
- Modify: `README.md` (Known behaviour section)

**Interfaces:** none.

- [ ] **Step 1: Run the matcher tests to confirm the baseline passes**

Run: `luajit tests/matcher_test.lua`
Expected: `N checks, 0 failures`

- [ ] **Step 2: Rewrite the fixture lines**

In `tests/matcher_test.lua` replace exactly:

| Old | New |
|---|---|
| `expect("wtb teleport to shattrath", true, "buy-marker")` | `expect("wtb teleport to undercity", true, "buy-marker")` |
| `expect("WTS Portals to Shattrath 3g pst", false, "veto:wts")` | `expect("WTS Portals to Undercity 3g pst", false, "veto:wts")` |
| `expect("wtb portal to shatt", true, "buy-marker")` | `expect("wtb portal to uc", true, "buy-marker")` |
| `expect("need a port to shattrath pst", true, "buy-marker")` | `expect("need a port to thunder bluff pst", true, "buy-marker")` |
| `expect("anyone selling portals to shatt?", true, "buy-marker")` | `expect("anyone selling portals to org?", true, "buy-marker")` |
| `expect("offering 10g for a portal to shattrath", true, "loose-subject")` | `expect("offering 10g for a portal to stormwind", true, "loose-subject")` |
| `expect("can someone sell me a port to shatt", true, "buy-marker")` | `expect("can someone sell me a port to ironforge", true, "buy-marker")` |
| `Matcher.Evaluate("wtb portal to shatt", Matcher.defaultLists)` | `Matcher.Evaluate("wtb portal to uc", Matcher.defaultLists)` |

In `README.md` replace `Shattrath 3g pst` with `Undercity 3g pst`.

- [ ] **Step 3: Verify nothing mentions Shattrath outside the dated 2026-08-26 docs and the new spec**

Run: `grep -rni "shatt" --exclude-dir=.git --exclude-dir=docs .`
Expected: no output.

- [ ] **Step 4: Run the matcher tests**

Run: `luajit tests/matcher_test.lua`
Expected: same check count as Step 1, `0 failures`.

- [ ] **Step 5: Commit**

```bash
git add tests/matcher_test.lua README.md
git commit -m "test: use Forever capitals instead of Shattrath in matcher fixtures"
```

---

### Task 3: Config — user-owned word lists and parsing helpers

**Files:**
- Modify: `Config.lua`
- Test: `tests/config_test.lua`
- Modify: `README.md` (Tuning section)

**Interfaces:**
- Produces:
  - `Config.ParseTermList(text: string) -> string[]`
  - `Config.FormatTermList(terms: string[]) -> string`
  - `Config.ParseBoundedInteger(text: string, minimum: number, maximum: number|nil) -> number | (nil, reason: string)`. Reasons are exactly `"not a whole number"`, `"must be at least <minimum>"`, `"must be at most <maximum>"`.
  - `Config.BackfillDefaults` no longer overwrites any list.
  - `Config.CopyArray` unchanged.

- [ ] **Step 1: Write the failing tests**

In `tests/config_test.lua`, change the comment above `ShippedDefaults` from "the four word lists, three of them handed over straight from Matcher." to "the four word lists, three of them handed over straight from Matcher. Every list is the seller's once it exists."

Replace the whole block starting `-- The C1 regression.` through the line `Matcher.defaultLists.buyMarkers[1], "wtb")` with:

```lua
-- Every word list is the seller's once it exists. The options screen edits
-- subject keywords and buy markers in game, so a load must not put the
-- shipped list back over them.
local databaseWithEditedWordLists = {
    subjectKeywords = { "portal", "taxi" },
    buyMarkers = { "wtb" },
}
Config.BackfillDefaults(databaseWithEditedWordLists, ShippedDefaults())
expectArray("an edited buyMarkers list survives a load",
    databaseWithEditedWordLists.buyMarkers, { "wtb" })
expectArray("an edited subjectKeywords list survives a load",
    databaseWithEditedWordLists.subjectKeywords, { "portal", "taxi" })
```

Insert before the final `print(string.format("%d checks` line:

```lua
-- ParseTermList turns an options-screen box into a word list. The matcher
-- lowercases chat before comparing, so an uppercase term would never match.
expectArray("ParseTermList trims, lowercases and drops blanks and repeats",
    Config.ParseTermList("  WTB \n\nlf port\n wtb\n   \nLF Port"),
    { "wtb", "lf port" })
expectArray("ParseTermList of an empty box is an empty list",
    Config.ParseTermList(""), {})
expectArray("ParseTermList keeps pattern characters as plain text",
    Config.ParseTermList("s>\n%port"), { "s>", "%port" })
expectEqual("FormatTermList puts one term per line",
    Config.FormatTermList({ "wtb", "lf port" }), "wtb\nlf port")
expectArray("FormatTermList output parses back to the same list",
    Config.ParseTermList(Config.FormatTermList(Matcher.defaultLists.buyMarkers)),
    Matcher.defaultLists.buyMarkers)

-- Asserts both returns of ParseBoundedInteger for one input.
local function expectParsedInteger(label, text, minimum, maximum,
        expectedNumber, expectedReason)
    checkCount = checkCount + 1
    local number, reason = Config.ParseBoundedInteger(text, minimum, maximum)
    if number ~= expectedNumber or reason ~= expectedReason then
        fail(string.format("%s\n  want %s, %s\n  got  %s, %s", label,
            tostring(expectedNumber), tostring(expectedReason),
            tostring(number), tostring(reason)))
    end
end

expectParsedInteger("the lower bound is accepted", "1", 1, 60, 1, nil)
expectParsedInteger("the upper bound is accepted", "60", 1, 60, 60, nil)
expectParsedInteger("below the minimum is rejected", "0", 1, 60,
    nil, "must be at least 1")
expectParsedInteger("above the maximum is rejected", "61", 1, 60,
    nil, "must be at most 60")
expectParsedInteger("no maximum accepts any size", "86400", 0, nil, 86400, nil)
expectParsedInteger("a fraction is rejected", "2.5", 0, nil,
    nil, "not a whole number")
expectParsedInteger("text is rejected", "abc", 0, nil,
    nil, "not a whole number")
expectParsedInteger("an empty box is rejected", "", 0, nil,
    nil, "not a whole number")
expectParsedInteger("an overflow to infinity is rejected", "1e999", 0, nil,
    nil, "not a whole number")
```

- [ ] **Step 2: Run to verify it fails**

Run: `luajit tests/config_test.lua`
Expected: FAIL lines for "an edited buyMarkers list survives a load" and "an edited subjectKeywords list survives a load", then a Lua error `attempt to call field 'ParseTermList' (a nil value)`.

- [ ] **Step 3: Implement in `Config.lua`**

Replace the two key tables (`userOwnedListKeys` with its comment and `codeOwnedListKeys` with its comment) with:

```lua
-- Every word list. Copied wholesale when absent and NEVER merged key-by-key
-- or refreshed: indices shift on removal, so a merge would resurrect a
-- deleted term on the next login, and a refresh would throw away what the
-- seller typed on the options screen. Shipped changes to these lists reach
-- an existing install only through the options screen's reset buttons.
local userOwnedListKeys = {
    subjectKeywords = true,
    buyMarkers = true,
    watchedChannelPrefixes = true,
    vetoTerms = true,
}
```

Replace the comment and body of `Config.BackfillDefaults` with:

```lua
-- Fills in settings the saved database is missing, leaving existing values
-- alone, so adding a setting in a later version needs no variable wipe.
-- Runs on every load, not just the first.
function Config.BackfillDefaults(target, source)
    for key, value in pairs(source) do
        if userOwnedListKeys[key] then
            if type(target[key]) ~= "table" then
                target[key] = Config.CopyArray(value)
            end
        elseif type(value) == "table" then
            if type(target[key]) ~= "table" then
                target[key] = {}
            end
            Config.BackfillDefaults(target[key], value)
        elseif target[key] == nil then
            target[key] = value
        end
    end
end
```

Add before `return Config`:

```lua
-- Turns the text of an options-screen list box into a word list: one term
-- per line, trimmed and lowercased, blank lines and repeats dropped. The
-- matcher lowercases chat before comparing, so an uppercase term would
-- never match anything.
function Config.ParseTermList(text)
    local terms = {}
    local alreadyAdded = {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local term = line:match("^%s*(.-)%s*$"):lower()
        if term ~= "" and not alreadyAdded[term] then
            alreadyAdded[term] = true
            terms[#terms + 1] = term
        end
    end
    return terms
end

-- The reverse of ParseTermList, for filling a list box.
function Config.FormatTermList(terms)
    return table.concat(terms, "\n")
end

-- Reads a whole number typed into an options-screen box. Returns the number,
-- or nil and a reason the seller can read. maximum may be nil for no upper
-- bound. "1e999" parses to infinity, which would pass every bound check, so
-- it is rejected with the fractions.
function Config.ParseBoundedInteger(text, minimum, maximum)
    local number = tonumber(text)
    if not number or number ~= math.floor(number) or number == math.huge then
        return nil, "not a whole number"
    end
    if number < minimum then
        return nil, "must be at least " .. minimum
    end
    if maximum and number > maximum then
        return nil, "must be at most " .. maximum
    end
    return number
end
```

- [ ] **Step 4: Run all offline tests**

Run: `for t in tests/*_test.lua; do luajit $t || echo "FAILED: $t"; done`
Expected: every file prints `0 failures`, no `FAILED:` line.

- [ ] **Step 5: Rewrite the README Tuning paragraph about buy markers**

In `README.md` replace the paragraph starting "A `buy-marker` misfire cannot be fixed" through "and only the veto list and the channel prefixes are yours to keep." with:

```markdown
A `buy-marker` misfire cannot be fixed with `/mps veto add`. Buy markers are
checked first and return before the veto list is read, so the veto term you
add will never be consulted. Narrow the offending phrase in the "Buy markers"
box on the options page (`/mps config`) instead.

Every word list is yours once the addon has loaded: edits on the options
page survive `/reload`, and a later change to `Matcher.defaultLists` does
**not** reach your saved lists until you press that list's "Reset to
defaults" button.
```

Replace loop step 3 and step 5 with:

```markdown
3. Fix it — `/mps veto add` for a `loose-subject` hit, or narrow the phrase
   in the options page's "Buy markers" box for a `buy-marker` hit. If you
   want the fix in a fresh install too, also put it in
   `Matcher.defaultLists`.
```

and

```markdown
5. If you edited `Matcher.lua`, `/reload` and press the matching list's
   "Reset to defaults" button.
```

In the "Tests" section, replace the code block and the paragraph after it with:

````markdown
```bash
for t in tests/*_test.lua; do luajit $t; done
```

These run the matcher against a corpus of real chat lines, check how
shipped defaults reach your saved variables and how the options page parses
what you type, and check the group, zone and minimap placement rules, all
without the game. Each exits non-zero on any mismatch.
````

- [ ] **Step 6: Commit**

```bash
git add Config.lua tests/config_test.lua README.md
git commit -m "feat: make every word list seller-owned and add options parsing helpers"
```

---

### Task 4: ZonePolicy

**Files:**
- Create: `ZonePolicy.lua`
- Test: `tests/zonepolicy_test.lua`

**Interfaces:**
- Produces: `MagePortalSeller.ZonePolicy.Evaluate(pendingNames, roster, sellerZone) -> resolved, mismatched`
  - `pendingNames`: table keyed by realm-stripped player name (values ignored).
  - `roster`: array of `{ name = string|nil, zone = string|nil, online = boolean|nil }`.
  - `sellerZone`: string.
  - `resolved`: array of keys of `pendingNames`, in roster order.
  - `mismatched`: array of `{ name = <roster name>, zone = <roster zone> }`.

- [ ] **Step 1: Write the failing test**

Create `tests/zonepolicy_test.lua`:

```lua
-- Offline test for ZonePolicy.lua. Run from the project root:
--   luajit tests/zonepolicy_test.lua
-- Exits 1 if any expectation fails.
local ZonePolicy = dofile("ZonePolicy.lua")

local checkCount = 0
local failureCount = 0

local function fail(message)
    failureCount = failureCount + 1
    print("FAIL: " .. message)
end

-- Builds one roster entry. online defaults to true so most cases read short.
local function member(name, zone, online)
    return { name = name, zone = zone, online = online ~= false }
end

-- Asserts both results of one Evaluate call. Mismatches are compared as
-- "name@zone" strings so a failure prints readably.
local function expect(label, pendingNames, roster, sellerZone,
        expectedResolved, expectedMismatched)
    checkCount = checkCount + 1
    local resolved, mismatched = ZonePolicy.Evaluate(pendingNames, roster, sellerZone)
    local mismatchedText = {}
    for index, entry in ipairs(mismatched) do
        mismatchedText[index] = entry.name .. "@" .. entry.zone
    end
    local gotResolved = table.concat(resolved, ",")
    local gotMismatched = table.concat(mismatchedText, ",")
    local wantResolved = table.concat(expectedResolved, ",")
    local wantMismatched = table.concat(expectedMismatched, ",")
    if gotResolved ~= wantResolved or gotMismatched ~= wantMismatched then
        fail(string.format("%s\n  want resolved={%s} mismatched={%s}\n  got  resolved={%s} mismatched={%s}",
            label, wantResolved, wantMismatched, gotResolved, gotMismatched))
    end
end

expect("a buyer in the seller's zone resolves without a mismatch",
    { Buyer = 10 },
    { member("Seller", "Orgrimmar"), member("Buyer", "Orgrimmar") },
    "Orgrimmar", { "Buyer" }, {})

expect("a buyer in another zone resolves as a mismatch",
    { Buyer = 10 },
    { member("Seller", "Orgrimmar"), member("Buyer", "Undercity") },
    "Orgrimmar", { "Buyer" }, { "Buyer@Undercity" })

expect("an offline buyer stays pending",
    { Buyer = 10 },
    { member("Buyer", "Undercity", false) },
    "Orgrimmar", {}, {})

expect("a buyer whose zone is not known yet stays pending",
    { Buyer = 10, Other = 11 },
    { member("Buyer", ""), member("Other", nil) },
    "Orgrimmar", {}, {})

expect("a member the addon did not invite is never checked",
    {},
    { member("Friend", "Undercity") },
    "Orgrimmar", {}, {})

expect("a roster slot with no name yet is skipped",
    { Buyer = 10 },
    { member(nil, nil), member("Buyer", "Orgrimmar") },
    "Orgrimmar", { "Buyer" }, {})

expect("a cross-realm roster name matches its realm-stripped invite",
    { Buyer = 10 },
    { member("Buyer-Nightslayer", "Undercity") },
    "Orgrimmar", { "Buyer" }, { "Buyer-Nightslayer@Undercity" })

expect("name case does not matter",
    { buyer = 10 },
    { member("Buyer", "Orgrimmar") },
    "Orgrimmar", { "buyer" }, {})

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
```

- [ ] **Step 2: Run to verify it fails**

Run: `luajit tests/zonepolicy_test.lua`
Expected: error `cannot open ZonePolicy.lua`.

- [ ] **Step 3: Implement `ZonePolicy.lua`**

```lua
-- Pure decision for the after-join zone check: which buyers the addon
-- invited have now joined, and which of those are not in the seller's zone.
-- MUST NOT reference any WoW global: Core.lua reads the roster and hands it
-- in as a plain table, so the rules are testable outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local ZonePolicy = {}
MagePortalSeller.ZonePolicy = ZonePolicy

-- Strips "-Realm" and lowercases, so the roster's "Buyer-Nightslayer" and
-- the pending table's "buyer" compare equal. Character names never contain
-- a hyphen, so the first one is always the realm separator.
local function NormalizePlayerName(name)
    return (name:match("^([^%-]+)") or name):lower()
end

-- The roster reports no zone, or an empty one, for a member who has only
-- just joined; an offline member's zone is meaningless. Either way the
-- check waits for the next roster update.
local function HasUsableZone(member)
    return member.online and member.zone ~= nil and member.zone ~= ""
end

-- pendingNames: realm-stripped name -> anything, for buyers the addon
-- invited and has not checked yet.
-- roster: array of { name, zone, online } for the current group.
-- Returns resolved (pendingNames keys now checked, roster order) and
-- mismatched (the resolved members not in sellerZone, as { name, zone }).
function ZonePolicy.Evaluate(pendingNames, roster, sellerZone)
    local pendingKeyByNormalizedName = {}
    for pendingName in pairs(pendingNames) do
        pendingKeyByNormalizedName[NormalizePlayerName(pendingName)] = pendingName
    end

    local resolved = {}
    local mismatched = {}
    for _, member in ipairs(roster) do
        local pendingKey = member.name
            and pendingKeyByNormalizedName[NormalizePlayerName(member.name)]
        if pendingKey and HasUsableZone(member) then
            resolved[#resolved + 1] = pendingKey
            if member.zone ~= sellerZone then
                mismatched[#mismatched + 1] = { name = member.name, zone = member.zone }
            end
        end
    end
    return resolved, mismatched
end

return ZonePolicy
```

- [ ] **Step 4: Run all offline tests**

Run: `for t in tests/*_test.lua; do luajit $t || echo "FAILED: $t"; done`
Expected: every file `0 failures`, no `FAILED:` line.

- [ ] **Step 5: Commit**

```bash
git add ZonePolicy.lua tests/zonepolicy_test.lua
git commit -m "feat: add pure zone policy for the after-join location check"
```

---

### Task 5: Core — zone check wiring

**Files:**
- Modify: `Core.lua`
- Modify: `MagePortalSeller.toc`
- Modify: `README.md`

**Interfaces:**
- Consumes: `MagePortalSeller.ZonePolicy.Evaluate` (Task 4); probe results (Task 1).
- Produces: `MagePortalSeller.defaultSettings` (the `defaultSettings` table, read by Task 6's reset buttons); `MagePortalSellerDB.zoneMismatchAction` (`"warn"` | `"remove"`).

- [ ] **Step 1: Load ZonePolicy in the TOC**

In `MagePortalSeller.toc`, insert `ZonePolicy.lua` on its own line after `GroupPolicy.lua`.

- [ ] **Step 2: Defaults**

In `Core.lua`, after `local GroupPolicy = MagePortalSeller.GroupPolicy` add:

```lua
local ZonePolicy = MagePortalSeller.ZonePolicy
```

In `defaultSettings`, after `dryRun = false,` add:

```lua
    zoneMismatchAction = "warn",
```

Directly after the closing `}` of `defaultSettings` add:

```lua
-- Published so the options page's reset buttons copy from the same lists
-- a fresh install gets.
MagePortalSeller.defaultSettings = defaultSettings
```

- [ ] **Step 3: Pending table and its feed**

After the `recentInviteTimes` declaration add:

```lua
-- Realm-stripped name -> GetTime() of the invite, for buyers the addon
-- invited whose zone has not been checked yet. Players invited by hand are
-- never added, so they are never checked.
local pendingZoneCheckByPlayer = {}
```

In `HandleCandidate`, directly after `RecordInvite(shortName, now)` add:

```lua
    pendingZoneCheckByPlayer[shortName] = now
```

- [ ] **Step 4: The check**

Insert before `local eventFrame = CreateFrame("Frame")`. Use the remove call the Task 1 probe found: `UninviteUnit` if it is a function, otherwise `C_PartyInfo.UninviteUnit`. Write the probed `RAID_WARNING` number into the comment.

```lua
-- Seconds an invited buyer stays on the zone-check list. Longer than an
-- invite stays open, so a declined or ignored invite ages out.
local PENDING_ZONE_CHECK_SECONDS = 300

-- Played on a zone mismatch; deliberately not the invite alert, so the two
-- can be told apart by ear. Verified in the live client:
-- SOUNDKIT.RAID_WARNING = <probed number>.
local zoneMismatchSoundId = SOUNDKIT.RAID_WARNING

-- Runs on every roster change. Checks each buyer the addon invited, once,
-- when they show up in the group with a known zone, and warns (or removes,
-- per zoneMismatchAction) when that zone is not the seller's.
local function CheckJoinedBuyersZones()
    local now = GetTime()
    for name, invitedAt in pairs(pendingZoneCheckByPlayer) do
        if now - invitedAt > PENDING_ZONE_CHECK_SECONDS then
            pendingZoneCheckByPlayer[name] = nil
        end
    end
    if next(pendingZoneCheckByPlayer) == nil then return end

    -- GetRaidRosterInfo covers party members too (Task 1 probe) and lists
    -- the seller as well, which ZonePolicy ignores as never pending.
    local roster = {}
    for memberIndex = 1, GetNumGroupMembers() do
        local name, _, _, _, _, _, zone, online = GetRaidRosterInfo(memberIndex)
        roster[#roster + 1] = { name = name, zone = zone, online = online }
    end

    local sellerZone = GetRealZoneText()
    local resolved, mismatched = ZonePolicy.Evaluate(
        pendingZoneCheckByPlayer, roster, sellerZone)
    for _, name in ipairs(resolved) do
        pendingZoneCheckByPlayer[name] = nil
    end
    for _, member in ipairs(mismatched) do
        PlaySound(zoneMismatchSoundId)
        Print(string.format("%s is in %s, you are in %s",
            member.name, member.zone, sellerZone))
        if MagePortalSellerDB.zoneMismatchAction == "remove" then
            UninviteUnit(member.name)
            Print("removed " .. member.name .. " from the group")
        end
    end
end
```

- [ ] **Step 5: Register and dispatch the event**

After `eventFrame:RegisterEvent("CHAT_MSG_WHISPER")` add:

```lua
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
```

In the `OnEvent` handler, directly after the `ADDON_LOADED` block's closing `end` add:

```lua
    if event == "GROUP_ROSTER_UPDATE" then
        CheckJoinedBuyersZones()
        return
    end
```

- [ ] **Step 6: Syntax check and offline tests**

Run: `for f in *.lua; do luajit -b "$f" /dev/null || echo "SYNTAX: $f"; done; for t in tests/*_test.lua; do luajit $t || echo "FAILED: $t"; done`
Expected: no `SYNTAX:` or `FAILED:` lines.

- [ ] **Step 7: README**

In `README.md`, add a section after "Who it runs on":

```markdown
## Zone check

Trade is one channel shared by every capital, so a buyer asking there may
be in a different city. The game does not let an addon look up a stranger's
location (`/who` only works from a real click), so the addon invites first
and checks once the buyer has joined.

When a buyer the addon invited joins from a different zone than yours, it
prints `MPS <name> is in <zone>, you are in <your zone>` and plays a raid
warning sound. Set "Warn and remove from group" on the options page to also
remove them automatically. Players you invite yourself are never checked.

The check happens once, the moment they join: a buyer who joins from
elsewhere and then flies over is still reported (or removed).
```

- [ ] **Step 8: Commit**

```bash
git add Core.lua MagePortalSeller.toc README.md
git commit -m "feat: warn or remove invited buyers who join from another zone"
```

---

### Task 6: Options page, `/mps config`, minimap right-click

**Files:**
- Create: `Options.lua`
- Modify: `Core.lua` (slash command)
- Modify: `Minimap.lua` (right-click, tooltip)
- Modify: `MagePortalSeller.toc`
- Modify: `README.md`

**Interfaces:**
- Consumes: `Config.ParseTermList`, `Config.FormatTermList`, `Config.ParseBoundedInteger`, `Config.CopyArray` (Task 3); `MagePortalSeller.defaultSettings` (Task 5); `MagePortalSeller.RefreshMinimapIcon` (existing, `Minimap.lua`).
- Produces: `MagePortalSeller.OpenOptions()` — opens the page.

- [ ] **Step 1: Create `Options.lua`**

```lua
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
hint:SetText("One term per line. Changes save when you click out of a box.")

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
    holder:SetSize(280, 130)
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
    editBox:SetWidth(250)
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
-- rows are 190 apart to leave a margin.
CreateWordListBox("subjectKeywords", "Subject keywords", 16, -60)
CreateWordListBox("buyMarkers", "Buy markers", 316, -60)
CreateWordListBox("vetoTerms", "Veto terms", 16, -250)
CreateWordListBox("watchedChannelPrefixes", "Watched channels", 316, -250)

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
CreateMismatchRadio("remove", "Warn and remove from group", -487)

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
```

- [ ] **Step 2: Load it in the TOC**

In `MagePortalSeller.toc`, add `Options.lua` as the last line, after `Minimap.lua`.

- [ ] **Step 3: `/mps config`**

In `Core.lua`'s slash handler, insert before the final `else`:

```lua
    elseif command == "config" then
        MagePortalSeller.OpenOptions()
```

Replace the help text lines:

```lua
        Print("commands: on | off | dry [on|off] | test <text> | " ..
            "veto add|del <text> | list | cd <seconds>")
```

with:

```lua
        Print("commands: on | off | dry [on|off] | test <text> | " ..
            "veto add|del <text> | list | cd <seconds> | config")
```

- [ ] **Step 4: Minimap right-click**

In `Minimap.lua`, change the file's opening comment line "The minimap button. Left click toggles the addon; the icon shows at full" to "The minimap button. Left click toggles the addon, right click opens the options page; the icon shows at full".

Replace `button:RegisterForClicks("LeftButtonUp")` with:

```lua
button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
```

Replace the `OnClick` script with:

```lua
button:SetScript("OnClick", function(self, mouseButton)
    if mouseButton == "RightButton" then
        MagePortalSeller.OpenOptions()
        return
    end
    MagePortalSellerDB.enabled = not MagePortalSellerDB.enabled
    RefreshMinimapIcon()
    print("|cff33ff99MPS|r " .. (MagePortalSellerDB.enabled and "enabled" or "disabled"))
end)
```

Replace the tooltip line `GameTooltip:AddLine("Left click to toggle. Drag to move.", 0.7, 0.7, 0.7)` with:

```lua
    GameTooltip:AddLine("Left click to toggle. Right click for options. Drag to move.", 0.7, 0.7, 0.7)
```

- [ ] **Step 5: Syntax check and offline tests**

Run: `for f in *.lua; do luajit -b "$f" /dev/null || echo "SYNTAX: $f"; done; for t in tests/*_test.lua; do luajit $t || echo "FAILED: $t"; done`
Expected: no `SYNTAX:` or `FAILED:` lines.

- [ ] **Step 6: README**

In the slash command table, add after the `/mps cd` row:

```markdown
| `/mps config` | open the options page |
```

In "Minimap button", change "**Left click toggles the addon**;" to "**Left click toggles the addon**, right click opens the options page;".

Add a section after "Minimap button":

```markdown
## Options page

Esc > Options > AddOns > Mage Portal Seller, or `/mps config`, or right
click the minimap button.

- Four word-list boxes, one term per line: subject keywords, buy markers,
  veto terms, watched channels. A box saves when you click out of it;
  terms are lowercased and blank lines and repeats dropped. Each has a
  "Reset to defaults" button.
- Minimum seller level (1-60), invite cooldown in seconds, and max invites
  per minute. An invalid number snaps back and the reason prints in chat.
- What to do when a buyer joins from another zone: warn, or warn and remove
  from the group.
```

In "Known behaviour", delete the bullet "**`maxInvitesPerMinute` has no slash command.** ..." (it is on the options page now).

- [ ] **Step 7: Commit**

```bash
git add Options.lua Core.lua Minimap.lua MagePortalSeller.toc README.md
git commit -m "feat: add an options page for word lists, numbers and the zone mismatch action"
```

---

### Task 7: In-game verification (seller runs this)

- [ ] **Step 1: Load**

Copy the addon into `World of Warcraft/_forever_/Interface/AddOns/MagePortalSeller/`, `/reload`. Expected: `MPS loaded. /mps for status.` and no Lua error popup.

- [ ] **Step 2: Options page**

1. `/mps config` opens the page; right-click on the minimap button does too.
2. Add `taxi` to Subject keywords, click outside: the box shows it lowercased. `/reload`, reopen: still there. `/mps test need a taxi`: `matched=true`.
3. Press Reset under Subject keywords: `taxi` disappears; `/reload` confirms.
4. Type `0` into Minimum seller level, press Enter: it snaps back, chat shows `Minimum seller level: must be at least 1`.
5. `/mps veto add zzz`, reopen the page: `zzz` is in Veto terms.
6. Type in a list box and close the Options window with Esc without clicking out: reopen; the edit is kept. (If not, report — the OnHide save did not fire.)
7. Pick "Warn and remove from group", `/reload`, reopen: still selected.

- [ ] **Step 3: Zone check**

With `/mps dry off`, have a friend in another zone write `wtb portal to org` in a channel or whisper you.
1. Warn mode: they get invited; on accept, chat shows `MPS <name> is in <zone>, you are in <your zone>` with the raid warning sound; they stay in the group.
2. Remove mode: same, then `removed <name> from the group` and they are removed. If an `ADDON_ACTION_BLOCKED` error appears instead, report it — the remove call is protected and remove mode must be dropped.
3. A friend you invite by hand from another zone triggers nothing.
4. A buyer in your own zone triggers nothing.
