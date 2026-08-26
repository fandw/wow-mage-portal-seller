# Mage Portal Seller Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A World of Warcraft TBC Classic addon that watches chat for players asking to buy a mage portal and automatically invites them to the party.

**Architecture:** Two Lua files. `Matcher.lua` is a pure text-classification module that touches no WoW API and is therefore unit-tested offline under `luajit`. `Core.lua` is thin glue: it registers chat events, applies eligibility guards and throttles, and calls the invite API. All tuning data lives in SavedVariables so the seller can edit word lists in game.

**Tech Stack:** Lua 5.1 (WoW's dialect). `luajit` for offline tests — already installed at `/opt/homebrew/bin/luajit`. No external libraries, no addon framework (no Ace3), no package manager.

**Spec:** `docs/superpowers/specs/2026-08-26-mage-portal-seller-design.md`

## Global Constraints

Every task's requirements implicitly include these. Values are copied verbatim from the spec.

- **Target client:** Burning Crusade Classic **2.5.6**. TOC `## Interface: 20506`.
- **Invite API:** `C_PartyInfo.InviteUnit(name)` **only**. The bare global `InviteUnit` is **nil** on this client — verified by probe. Using it produces "attempt to call a nil value" and every invite silently fails.
- **`Matcher.lua` may not reference a single WoW global.** No `UnitName`, `GetTime`, `print`, `SOUNDKIT`, `CreateFrame`, `select`. This is what keeps it testable outside the game. Any task that adds a WoW call to `Matcher.lua` is wrong.
- **Match semantics:** Stage 1 subject tokens use Lua patterns for word boundaries (`%f[%a]token%f[%A]`). Stages 2 and 3 use **plain** substring search (`string.find(text, term, 1, true)`) — never patterns, because `s>` and user-added terms containing `-`, `%`, `(` or `.` would misparse.
- **Lua 5.1 only.** No `goto`, no integer division, no `table.pack`/`table.unpack` (use `unpack`), no bitwise operators.
- **Tests run from the project root:** `luajit tests/matcher_test.lua`. The test uses `dofile("Matcher.lua")` with a relative path.
- **Sender names arrive realm-qualified** (`Ebull-Nightslayer`). Pass the full name to the invite call; use a realm-stripped copy for all comparisons.
- **Guild chat is out of scope.** Do not register `CHAT_MSG_GUILD`.

## File Structure

| File | Responsibility |
|---|---|
| `MagePortalSeller.toc` | Addon manifest, load order, SavedVariables declaration |
| `Matcher.lua` | Pure classification: text in, verdict out. Owns the default word lists. |
| `Core.lua` | Events, config lifecycle, guards, throttles, invite, slash commands |
| `tests/matcher_test.lua` | Offline corpus test, exits non-zero on mismatch |
| `README.md` | Install path, tuning loop, command reference |

**Deviation from the spec, deliberate:** the spec placed the default word lists in Core's config defaults. They live in `Matcher.lua` as `Matcher.defaultLists` instead, and Core copies them into SavedVariables. Reason: the corpus test must exercise the *production* lists. If the tests defined their own lists, they would prove the algorithm works while proving nothing about the words actually shipped.

---

### Task 1: Test harness and Stage 1 subject detection

**Files:**
- Create: `Matcher.lua`
- Create: `tests/matcher_test.lua`

**Interfaces:**
- Consumes: nothing
- Produces:
  - `Matcher.Evaluate(text, lists) --> matched:boolean, reason:string, confidence:string`
  - `Matcher.HasSubjectToken(loweredText, subjectKeywords) --> boolean`
  - `Matcher.defaultLists` — table with keys `subjectKeywords`, `buyMarkers`, `vetoTerms`, each an array of lowercase strings
  - `reason` values so far: `"no-subject"`, `"loose-subject"`. `confidence` is `"weak"` throughout this task.
  - `dofile("Matcher.lua")` returns the `Matcher` table.

- [ ] **Step 1: Initialise the repository**

The project directory is not a git repo yet. From the project root:

```bash
git init
printf '.DS_Store\n' > .gitignore
git add .gitignore docs/
git commit -m "chore: initial commit with design spec and plan"
```

- [ ] **Step 2: Write the failing test**

Create `tests/matcher_test.lua`:

```lua
-- Offline test for Matcher.lua. Run from the project root:
--   luajit tests/matcher_test.lua
-- Exits 1 if any expectation fails.
local Matcher = dofile("Matcher.lua")

local checkCount = 0
local failureCount = 0

-- Asserts the verdict Evaluate returns for one line of chat text.
-- expectedReason may be nil to assert only on the matched boolean.
local function expect(text, expectedMatched, expectedReason)
    checkCount = checkCount + 1
    local matched, reason = Matcher.Evaluate(text, Matcher.defaultLists)
    local reasonMismatch = expectedReason ~= nil and reason ~= expectedReason
    if matched ~= expectedMatched or reasonMismatch then
        failureCount = failureCount + 1
        print(string.format(
            "FAIL: %q\n  want matched=%s reason=%s\n  got  matched=%s reason=%s",
            text, tostring(expectedMatched), tostring(expectedReason),
            tostring(matched), tostring(reason)))
    end
end

-- Stage 1: a portal token must be present, on word boundaries.
expect("portal to darnassus? will tip", true, "loose-subject")
expect("375 Tailor LFW blahblah", false, "no-subject")
expect("that quest is important", false, "no-subject")
expect("need a teleporter for the machine", false, "no-subject")

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
```

The last two cases are the point of this task. `important` and `teleporter` both contain the literal substring `port`; a naive `find` would classify both as portal requests.

- [ ] **Step 3: Run the test to verify it fails**

```bash
luajit tests/matcher_test.lua
```

Expected: an error, `cannot open Matcher.lua`, because the file does not exist yet.

- [ ] **Step 4: Write the minimal implementation**

Create `Matcher.lua`:

```lua
-- Pure text classification for portal-buy requests.
-- MUST NOT reference any WoW global: this file is unit-tested outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local Matcher = {}
MagePortalSeller.Matcher = Matcher

-- The word lists shipped as defaults. Core copies these into SavedVariables,
-- and the offline tests run against these exact lists rather than fixtures.
Matcher.defaultLists = {
    subjectKeywords = { "portal", "portals", "port", "ports", "prt", "prts" },
    buyMarkers = {},
    vetoTerms = {},
}

-- True when the text contains any subject token as a whole word.
-- The %f frontier patterns are what stop "important" and "teleporter"
-- from registering as portal requests.
function Matcher.HasSubjectToken(loweredText, subjectKeywords)
    for _, token in ipairs(subjectKeywords) do
        if loweredText:find("%f[%a]" .. token .. "%f[%A]") then
            return true
        end
    end
    return false
end

-- Returns matched, reason, confidence for one line of chat text.
-- lists is any table carrying subjectKeywords, buyMarkers and vetoTerms.
function Matcher.Evaluate(text, lists)
    local loweredText = text:lower()

    if not Matcher.HasSubjectToken(loweredText, lists.subjectKeywords) then
        return false, "no-subject", "weak"
    end

    return true, "loose-subject", "weak"
end

return Matcher
```

Note the `local _, MagePortalSeller = ...` idiom: in WoW those varargs are the addon name and shared table; under `dofile` they are nil, so the fallback creates a standalone table. The trailing `return Matcher` is ignored by WoW and is how the test gets a handle.

Subject tokens are interpolated into a pattern, so they must contain no Lua magic characters. All six are plain words. Do not add a token containing `-`, `.`, `%`, `(` or `+` without escaping it.

- [ ] **Step 5: Run the test to verify it passes**

```bash
luajit tests/matcher_test.lua
```

Expected: `4 checks, 0 failures`, exit code 0. Confirm with `echo $?`.

- [ ] **Step 6: Commit**

```bash
git add Matcher.lua tests/matcher_test.lua
git commit -m "feat: add matcher with word-boundary subject detection"
```

---

### Task 2: Stage 3 veto terms

**Files:**
- Modify: `Matcher.lua`
- Modify: `tests/matcher_test.lua`

**Interfaces:**
- Consumes: `Matcher.Evaluate`, `Matcher.defaultLists` from Task 1
- Produces:
  - `Matcher.FindPlainTerm(loweredText, terms) --> string|nil` — the first term present as a plain substring
  - New `reason` value: `"veto:<term>"`, where `<term>` is the matched veto entry
  - `Matcher.defaultLists.vetoTerms` populated

- [ ] **Step 1: Write the failing test**

Append to `tests/matcher_test.lua`, immediately before the `print(string.format("%d checks` line:

```lua
-- Stage 3: sell-intent and location terms suppress the match.
expect("WTS Portals to Shattrath 3g pst", false, "veto:wts")
expect("selling ports to any city, 4g", false, "veto:sell")
expect("anyone at the dark portal yet", false, "veto:dark portal")
expect("meet me in the portal room", false, "veto:portal room")
expect("<Portal> is recruiting raiders", false, "veto:recruiting")
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
luajit tests/matcher_test.lua
```

Expected: 5 FAIL lines, each reporting `got matched=true reason=loose-subject`, and `9 checks, 5 failures`.

- [ ] **Step 3: Write the minimal implementation**

In `Matcher.lua`, populate the veto list:

```lua
    vetoTerms = {
        "wts", "s>", "sell", "for sale", "portals up", "port up",
        "offering", "dark portal", "portal room", "recruiting",
    },
```

`sell` is a substring match, so it already covers `selling`, `sells` and `seller`. Listing those separately would be noise in a list the seller edits by hand.

Add the helper above `Matcher.Evaluate`:

```lua
-- Returns the first term found as a plain substring, or nil.
-- Plain search, never patterns: "s>" and any term the user adds containing
-- "-", "%", "(" or "." would otherwise be misparsed as a Lua pattern.
function Matcher.FindPlainTerm(loweredText, terms)
    for _, term in ipairs(terms) do
        if loweredText:find(term, 1, true) then
            return term
        end
    end
    return nil
end
```

And insert the veto stage into `Matcher.Evaluate`, between the subject check and the final return:

```lua
    local vetoTerm = Matcher.FindPlainTerm(loweredText, lists.vetoTerms)
    if vetoTerm then
        return false, "veto:" .. vetoTerm, "weak"
    end
```

- [ ] **Step 4: Run the test to verify it passes**

```bash
luajit tests/matcher_test.lua
```

Expected: `9 checks, 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Matcher.lua tests/matcher_test.lua
git commit -m "feat: suppress matches on sell-intent and location terms"
```

---

### Task 3: Stage 2 buy markers take precedence over vetoes

**Files:**
- Modify: `Matcher.lua`
- Modify: `tests/matcher_test.lua`

**Interfaces:**
- Consumes: `Matcher.FindPlainTerm` from Task 2
- Produces:
  - New `reason` value `"buy-marker"` with `confidence = "strong"`
  - `Matcher.defaultLists.buyMarkers` populated

This task exists because `anyone selling portals?` is a **customer**, but Task 2's veto list kills it on `sell`. An explicit buy marker must win over the veto list.

- [ ] **Step 1: Write the failing test**

Append to `tests/matcher_test.lua`, before the summary `print`:

```lua
-- Stage 2: an explicit buy marker matches and overrides the veto list.
expect("wtb portal to shatt", true, "buy-marker")
expect("lf mage port to org, paying 5g", true, "buy-marker")
expect("need a port to shattrath pst", true, "buy-marker")
expect("any mage for a port to IF?", true, "buy-marker")
expect("anyone selling portals to shatt?", true, "buy-marker")

-- A buy marker also raises confidence, which a loose match does not.
local _, _, strongConfidence = Matcher.Evaluate("wtb portal to shatt", Matcher.defaultLists)
local _, _, weakConfidence = Matcher.Evaluate("portal to darnassus? will tip", Matcher.defaultLists)
checkCount = checkCount + 2
if strongConfidence ~= "strong" then
    failureCount = failureCount + 1
    print("FAIL: buy marker should yield strong confidence, got " .. tostring(strongConfidence))
end
if weakConfidence ~= "weak" then
    failureCount = failureCount + 1
    print("FAIL: loose match should yield weak confidence, got " .. tostring(weakConfidence))
end
```

`anyone selling portals to shatt?` is the important case: it contains `sell`, so it must be rescued by the `anyone selling port` marker.

- [ ] **Step 2: Run the test to verify it fails**

```bash
luajit tests/matcher_test.lua
```

Expected: failures on all five `expect` lines plus the strong-confidence check. `anyone selling portals to shatt?` reports `got matched=false reason=veto:sell` — the exact bug this task fixes.

- [ ] **Step 3: Write the minimal implementation**

In `Matcher.lua`, populate the buy markers:

```lua
    buyMarkers = {
        "wtb", "lf port", "lf a port", "lf mage", "looking for a port",
        "looking for port", "need port", "need a port",
        "anyone selling port", "anyone sell port", "who sells port",
        "who is selling port", "can i get a port", "any mage",
    },
```

Markers are deliberately multi-word and portal-adjacent. A bare `need` or `lf` would fire on unrelated trade chatter.

Insert the buy-marker stage into `Matcher.Evaluate` **above** the veto stage — the order is the precedence rule:

```lua
    if Matcher.FindPlainTerm(loweredText, lists.buyMarkers) then
        return true, "buy-marker", "strong"
    end
```

`Matcher.Evaluate` now reads: subject check, buy markers, veto, loose fallback.

- [ ] **Step 4: Run the test to verify it passes**

```bash
luajit tests/matcher_test.lua
```

Expected: `16 checks, 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Matcher.lua tests/matcher_test.lua
git commit -m "feat: let explicit buy markers override the veto list"
```

---

### Task 4: The addon manifest and config lifecycle

**Files:**
- Create: `MagePortalSeller.toc`
- Create: `Core.lua`

**Interfaces:**
- Consumes: `MagePortalSeller.Matcher` and `Matcher.defaultLists` from Tasks 1-3
- Produces:
  - Global SavedVariable `MagePortalSellerDB`
  - `MagePortalSellerDB` carries `subjectKeywords`, `buyMarkers` and `vetoTerms` at the top level, so the DB itself is a valid `lists` argument to `Matcher.Evaluate` — no wrapper table anywhere
  - File-local `Print(message)` used by every later task for chat output

- [ ] **Step 1: Create the manifest**

Create `MagePortalSeller.toc`:

```
## Interface: 20506
## Title: Mage Portal Seller
## Notes: Watches chat for portal buyers and invites them automatically.
## Version: 1.0.0
## SavedVariables: MagePortalSellerDB

Matcher.lua
Core.lua
```

Load order matters: `Core.lua` reads `MagePortalSeller.Matcher` at file scope, so `Matcher.lua` must be listed first.

- [ ] **Step 2: Write the config lifecycle**

Create `Core.lua`:

```lua
local addonName, MagePortalSeller = ...
local Matcher = MagePortalSeller.Matcher

-- Settings copied into MagePortalSellerDB the first time the addon loads.
-- alertSoundId is provisional: see Task 8 for the sound verification step.
local defaultSettings = {
    enabled = true,
    inviteCooldownSeconds = 300,
    maxInvitesPerMinute = 6,
    alertSoundId = SOUNDKIT.READY_CHECK,
    sources = { channel = true, say = true, yell = true, whisper = true },
    watchedChannelPrefixes = { "trade", "general", "lookingforgroup" },
    subjectKeywords = Matcher.defaultLists.subjectKeywords,
    buyMarkers = Matcher.defaultLists.buyMarkers,
    vetoTerms = Matcher.defaultLists.vetoTerms,
}

-- Settings that are user-edited arrays. They are copied wholesale when absent
-- and NEVER merged key-by-key: array indices shift when an entry is removed,
-- so a merge would silently resurrect a deleted veto term on the next login.
local atomicListKeys = {
    watchedChannelPrefixes = true,
    subjectKeywords = true,
    buyMarkers = true,
    vetoTerms = true,
}

-- Returns a shallow copy of an array, so edits to the DB never mutate the
-- defaults table that Matcher also hands to the test suite.
local function CopyArray(source)
    local copy = {}
    for index = 1, #source do
        copy[index] = source[index]
    end
    return copy
end

-- Fills in settings the saved database is missing, leaving existing values
-- alone, so adding a setting in a later version needs no variable wipe.
local function BackfillDefaults(target, source)
    for key, value in pairs(source) do
        if atomicListKeys[key] then
            if type(target[key]) ~= "table" then
                target[key] = CopyArray(value)
            end
        elseif type(value) == "table" then
            if type(target[key]) ~= "table" then
                target[key] = {}
            end
            BackfillDefaults(target[key], value)
        elseif target[key] == nil then
            target[key] = value
        end
    end
end

-- Prefixed chat output so the seller can tell our lines from everything else.
local function Print(message)
    print("|cff33ff99MPS|r " .. message)
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local loadedAddonName = ...
        if loadedAddonName ~= addonName then return end
        MagePortalSellerDB = MagePortalSellerDB or {}
        BackfillDefaults(MagePortalSellerDB, defaultSettings)
        Print("loaded. /mps for status.")
        return
    end
end)
```

- [ ] **Step 3: Verify it loads in game**

Copy the addon folder to `Interface/AddOns/MagePortalSeller` (see Task 8's README step for the exact path), then `/reload`.

Expected: `MPS loaded. /mps for status.` in chat, and no Lua error. If the addon does not appear in the character-select AddOns list, the TOC interface number or filename is wrong — the folder, the `.toc` filename and the addon name must all be `MagePortalSeller`.

- [ ] **Step 4: Verify the defaults landed**

```
/dump MagePortalSellerDB.vetoTerms
```

Expected: a 10-entry array starting with `wts`.

- [ ] **Step 5: Commit**

```bash
git add MagePortalSeller.toc Core.lua
git commit -m "feat: add addon manifest and saved-variable lifecycle"
```

---

### Task 5: Chat event wiring and source filtering

**Files:**
- Modify: `Core.lua`

**Interfaces:**
- Consumes: `MagePortalSellerDB`, `Print` from Task 4
- Produces:
  - `HandleCandidate(sourceKey, text, sender)` — file-local, called once per eligible message. `sourceKey` is one of `"channel"`, `"say"`, `"yell"`, `"whisper"`.
  - `StripRealm(name) --> string` — file-local

At the end of this task the addon detects and logs candidates but does not invite. That is deliberate: it lets the matcher be validated against live trade chat with zero risk of spamming anyone.

- [ ] **Step 1: Add the helpers**

In `Core.lua`, above the `eventFrame` block:

```lua
-- Channel senders arrive realm-qualified ("Ebull-Nightslayer"). Realm names
-- never contain a hyphen, so the first hyphen is always the separator.
local function StripRealm(name)
    if not name then return nil end
    return name:match("^([^%-]+)") or name
end

-- The channel base name arrives decorated with its zone, e.g. "Trade - City",
-- never a bare "Trade". An equality test against "trade" would match nothing
-- and the addon would sit silently in Trade looking like it worked.
local function IsWatchedChannel(channelBaseName)
    if not channelBaseName then return false end
    local loweredName = channelBaseName:lower()
    for _, prefix in ipairs(MagePortalSellerDB.watchedChannelPrefixes) do
        if loweredName:find(prefix, 1, true) == 1 then
            return true
        end
    end
    return false
end

-- Runs the matcher on one message and reports the verdict.
-- Task 6 adds the guards and Task 7 adds the invite.
local function HandleCandidate(sourceKey, text, sender)
    local db = MagePortalSellerDB
    if not db.enabled then return end
    if not db.sources[sourceKey] then return end
    if not text or not sender then return end

    local shortName = StripRealm(sender)
    if shortName:lower() == UnitName("player"):lower() then return end

    local matched, reason, confidence = Matcher.Evaluate(text, db)
    if not matched then return end

    Print(string.format("candidate %s (%s/%s) via %s: %s",
        sender, reason, confidence, sourceKey, text))
end
```

`Matcher.Evaluate(text, db)` works because Task 4 put the three word lists at the top level of the DB — the DB *is* the `lists` argument.

- [ ] **Step 2: Register the chat events**

Extend the registrations under the existing `ADDON_LOADED` line:

```lua
eventFrame:RegisterEvent("CHAT_MSG_CHANNEL")
eventFrame:RegisterEvent("CHAT_MSG_SAY")
eventFrame:RegisterEvent("CHAT_MSG_YELL")
eventFrame:RegisterEvent("CHAT_MSG_WHISPER")
```

- [ ] **Step 3: Dispatch them**

In the `OnEvent` handler, after the `ADDON_LOADED` branch's `end`, add:

```lua
    local text, sender = ...
    if event == "CHAT_MSG_CHANNEL" then
        local channelBaseName = select(9, ...)
        if IsWatchedChannel(channelBaseName) then
            HandleCandidate("channel", text, sender)
        end
    elseif event == "CHAT_MSG_SAY" then
        HandleCandidate("say", text, sender)
    elseif event == "CHAT_MSG_YELL" then
        HandleCandidate("yell", text, sender)
    elseif event == "CHAT_MSG_WHISPER" then
        HandleCandidate("whisper", text, sender)
    end
```

Task 4's `ADDON_LOADED` branch already ends with `return`. Confirm it is still there: without it, every login falls through and runs `select(9, ...)` against the addon-name vararg.

Argument positions are from a live capture, not documentation: arg1 text, arg2 realm-qualified sender, arg9 channel base name.

- [ ] **Step 4: Verify against live chat**

`/reload`, stand in a city with Trade joined, and watch for `MPS candidate ...` lines. Cross-check a few against what was actually said.

Expected: portal buy requests produce candidate lines; competitor `WTS portals` adverts produce none.

- [ ] **Step 5: Commit**

```bash
git add Core.lua
git commit -m "feat: detect and log portal-buy candidates from chat"
```

---

### Task 6: Eligibility guards and throttles

**Files:**
- Modify: `Core.lua`

**Interfaces:**
- Consumes: `HandleCandidate` from Task 5
- Produces:
  - `RecordInvite(shortName, now)` — file-local, updates both throttle structures
  - `IsThrottled(shortName, now) --> boolean`
  - `IsGroupUnavailable(shortName) --> boolean`

- [ ] **Step 1: Add the throttle state and helpers**

In `Core.lua`, above `HandleCandidate`:

```lua
-- Realm-stripped name -> GetTime() when we last invited them.
local lastInviteTimeByPlayer = {}
-- GetTime() of every invite sent recently, trimmed to a 60 second window.
local recentInviteTimes = {}

-- Two throttles doing different jobs. The per-player cooldown stops one
-- persistent buyer re-spamming Trade from collecting six invites. The rate
-- limit caps the damage when the matcher misfires during a busy minute.
local function IsThrottled(shortName, now)
    local cooldownWindow = MagePortalSellerDB.inviteCooldownSeconds
    for name, timestamp in pairs(lastInviteTimeByPlayer) do
        if now - timestamp > cooldownWindow then
            lastInviteTimeByPlayer[name] = nil
        end
    end
    if lastInviteTimeByPlayer[shortName] then return true end

    local stillRecent = {}
    for _, timestamp in ipairs(recentInviteTimes) do
        if now - timestamp <= 60 then
            stillRecent[#stillRecent + 1] = timestamp
        end
    end
    recentInviteTimes = stillRecent
    return #stillRecent >= MagePortalSellerDB.maxInvitesPerMinute
end

local function RecordInvite(shortName, now)
    lastInviteTimeByPlayer[shortName] = now
    recentInviteTimes[#recentInviteTimes + 1] = now
end

-- True when we cannot usefully invite: in a raid, party already full,
-- or this player is already grouped with us.
local function IsGroupUnavailable(shortName)
    if IsInRaid() then return true end
    if GetNumGroupMembers() >= 5 then return true end
    for memberIndex = 1, 4 do
        local memberName = UnitName("party" .. memberIndex)
        if memberName and memberName:lower() == shortName:lower() then
            return true
        end
    end
    return false
end
```

Expired cooldown entries are pruned on every check, so `lastInviteTimeByPlayer` cannot grow without bound across a long session.

- [ ] **Step 2: Apply the guards**

In `HandleCandidate`, replace the `Print(string.format("candidate ...` call with:

```lua
    local now = GetTime()
    if IsThrottled(shortName, now) then return end
    if IsGroupUnavailable(shortName) then return end

    Print(string.format("would invite %s (%s/%s) via %s: %s",
        sender, reason, confidence, sourceKey, text))
```

- [ ] **Step 3: Verify the guards in game**

`/reload`. Invite a friend manually so you are in a party of two, then have them type `wtb portal to shatt` in Trade.

Expected: no `would invite` line for them, because `IsGroupUnavailable` sees them in the party. Have a third party say the same thing: a `would invite` line appears.

- [ ] **Step 4: Commit**

```bash
git add Core.lua
git commit -m "feat: add invite throttles and group eligibility guards"
```

---

### Task 7: Send the invite

**Files:**
- Modify: `Core.lua`

**Interfaces:**
- Consumes: `RecordInvite`, `IsThrottled`, `IsGroupUnavailable` from Task 6
- Produces: the addon's actual behaviour. No new callable interface.

- [ ] **Step 1: Verify the alert sound constant**

In game, run:

```
/run print(tostring(SOUNDKIT.IG_QUEST_LIST_COMPLETE), tostring(SOUNDKIT.AUCTION_WINDOW_OPEN))
```

If `IG_QUEST_LIST_COMPLETE` is a number, use it. If nil, use whichever of the two resolves. If both are nil, leave `SOUNDKIT.READY_CHECK` (8960) and note it in the README. Do not write a constant into the code that has not printed a number — `InviteUnit` being nil is what that shortcut costs.

Update `defaultSettings.alertSoundId` in `Core.lua` to whichever resolved.

- [ ] **Step 2: Replace the dry-run with the invite**

In `HandleCandidate`, replace the `Print(string.format("would invite ...` call with:

```lua
    C_PartyInfo.InviteUnit(sender)
    RecordInvite(shortName, now)
    PlaySound(MagePortalSellerDB.alertSoundId)
    Print(string.format("invited %s (%s/%s) via %s: %s",
        sender, reason, confidence, sourceKey, text))
```

`sender` is passed unstripped — the realm-qualified form is what the invite API wants. `shortName` is for the cooldown key only.

`C_PartyInfo.InviteUnit` returns nothing and reports failure only as a red system message. The addon does not parse those and does not retry; the seller reads the result in chat.

- [ ] **Step 3: Verify end to end**

Have a friend on another account type `wtb portal to shatt` in a watched channel.

Expected: they receive a party invite, the alert sound plays, and chat shows `MPS invited Name-Realm (buy-marker/strong) via channel: wtb portal to shatt`.

Then have them type it again immediately. Expected: no second invite — the cooldown holds.

- [ ] **Step 4: Commit**

```bash
git add Core.lua
git commit -m "feat: invite matched portal buyers automatically"
```

---

### Task 8: Slash commands and README

**Files:**
- Modify: `Core.lua`
- Create: `README.md`

**Interfaces:**
- Consumes: `Print`, `Matcher.Evaluate`, `MagePortalSellerDB`
- Produces: `/mps` and its subcommands. Nothing consumes these.

- [ ] **Step 1: Add the command handler**

At the bottom of `Core.lua`:

```lua
-- Names of the currently enabled message sources, for the status line.
local function EnabledSourceNames()
    local names = {}
    for _, sourceKey in ipairs({ "channel", "say", "yell", "whisper" }) do
        if MagePortalSellerDB.sources[sourceKey] then
            names[#names + 1] = sourceKey
        end
    end
    return names
end

-- Removes the first exact match from an array. Returns true if it removed one.
local function RemoveFromArray(array, value)
    for index = 1, #array do
        if array[index] == value then
            table.remove(array, index)
            return true
        end
    end
    return false
end

SLASH_MAGEPORTALSELLER1 = "/mps"
SlashCmdList["MAGEPORTALSELLER"] = function(input)
    local db = MagePortalSellerDB
    local command, rest = input:match("^(%S*)%s*(.-)%s*$")
    command = command:lower()

    if command == "" then
        Print(string.format("enabled=%s cooldown=%ds rate=%d/min sources=%s",
            tostring(db.enabled), db.inviteCooldownSeconds,
            db.maxInvitesPerMinute, table.concat(EnabledSourceNames(), ",")))
    elseif command == "on" then
        db.enabled = true
        Print("enabled")
    elseif command == "off" then
        db.enabled = false
        Print("disabled")
    elseif command == "test" then
        local matched, reason, confidence = Matcher.Evaluate(rest, db)
        Print(string.format("%q -> matched=%s reason=%s confidence=%s",
            rest, tostring(matched), reason, confidence))
    elseif command == "cd" then
        local seconds = tonumber(rest)
        if seconds then
            db.inviteCooldownSeconds = seconds
            Print("cooldown set to " .. seconds .. "s")
        else
            Print("usage: /mps cd <seconds>")
        end
    elseif command == "list" then
        Print("veto: " .. table.concat(db.vetoTerms, ", "))
    elseif command == "veto" then
        local action, term = rest:match("^(%S*)%s*(.-)%s*$")
        action = action:lower()
        term = term:lower()
        if action == "add" and term ~= "" then
            db.vetoTerms[#db.vetoTerms + 1] = term
            Print("veto added: " .. term)
        elseif action == "del" and term ~= "" then
            if RemoveFromArray(db.vetoTerms, term) then
                Print("veto removed: " .. term)
            else
                Print("not in veto list: " .. term)
            end
        else
            Print("usage: /mps veto add|del <text>")
        end
    else
        Print("commands: on | off | test <text> | veto add|del <text> | list | cd <seconds>")
    end
end
```

Only the veto list is runtime-editable. Subject keywords and buy markers change roughly never and are edited in `Matcher.lua`; veto terms are what the seller wants to add the moment something misfires, without a `/reload`.

- [ ] **Step 2: Verify the commands**

```
/mps
/mps test wtb portal to shatt
/mps test WTS portals 3g
/mps veto add boost
/mps list
/mps veto del boost
/mps off
/mps
```

Expected: the two `test` lines report `matched=true reason=buy-marker` and `matched=false reason=veto:wts`. `/mps list` shows `boost` appended, then gone. The final `/mps` shows `enabled=false`.

Then `/reload` and `/mps list` again. Expected: `boost` is still absent — this proves the atomic-list rule from Task 4, because a key-by-key merge would have resurrected a shifted entry.

- [ ] **Step 3: Write the README**

Create `README.md`:

````markdown
# Mage Portal Seller

Watches chat for players asking to buy a mage portal and invites them
automatically. Built for Burning Crusade Classic 2.5.6.

## Install

Copy the `MagePortalSeller` folder into:

```
World of Warcraft/_classic_/Interface/AddOns/MagePortalSeller
```

The folder, the `.toc` filename and the addon name must all match exactly.
Then `/reload` or restart the client.

## Commands

| Command | Effect |
|---------|--------|
| `/mps` | status: enabled, cooldown, rate limit, watched sources |
| `/mps on` / `/mps off` | master toggle |
| `/mps test <text>` | run the matcher on some text, invite nobody |
| `/mps veto add <text>` | stop matching messages containing this text |
| `/mps veto del <text>` | undo the above |
| `/mps list` | print the veto list |
| `/mps cd <seconds>` | per-player invite cooldown, default 300 |

## Tuning

Matching is deliberately loose: any whole-word mention of `portal`/`port`
matches unless a veto term suppresses it, so it catches oddly worded requests
at the cost of occasional false positives.

When something misfires:

1. `/mps veto add <the giveaway phrase>` — takes effect immediately.
2. Add the offending line to `tests/matcher_test.lua` as a `false` case.
3. Run `luajit tests/matcher_test.lua` from the project root.
4. Adjust the lists in `Matcher.lua` until it passes.

Step 2 is what stops the same mistake coming back.

## Tests

```bash
luajit tests/matcher_test.lua
```

Runs the matcher against a corpus of real chat lines without the game. Exits
non-zero on any mismatch.

## Notes

- Guild chat is not watched.
- Say and yell only reach ~40 yards, so they are a net for wherever you park.
- The rate limit caps invites at 6 per minute. Leave it on.
````

- [ ] **Step 4: Run the full test suite**

```bash
luajit tests/matcher_test.lua && echo "SUITE PASS"
```

Expected: `16 checks, 0 failures` then `SUITE PASS`.

- [ ] **Step 5: Commit**

```bash
git add Core.lua README.md
git commit -m "feat: add slash commands and usage documentation"
```

---

## Post-implementation verification

Run before calling this done:

- [ ] `luajit tests/matcher_test.lua` exits 0
- [ ] `/mps test` gives correct verdicts for a buy request, a competitor advert, and `anyone selling portals?`
- [ ] A real invite reaches a real player from a watched channel
- [ ] A second message from that player within the cooldown produces no second invite
- [ ] `grep -nE 'UnitName|GetTime|CreateFrame|SOUNDKIT|C_PartyInfo|print\(' Matcher.lua` returns nothing — the purity rule holds
- [ ] `grep -n 'InviteUnit' Core.lua` shows only `C_PartyInfo.InviteUnit`, never a bare `InviteUnit(`
