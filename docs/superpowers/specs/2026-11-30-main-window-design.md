# Mage Portal Seller — main window, loose match window and session stats

Date: 2026-11-30
Status: approved design, pending implementation plan

Builds on `2026-11-20-forever-zone-check-and-options-design.md`. Where this
one disagrees, this one wins.

## Purpose

The addon reports everything by printing to chat: invites, loose matches,
zone mismatches. During a busy selling evening that output scrolls away and
mixes with Trade chat. This change moves it into a window the seller keeps
open while selling: who is in the group, what each buyer asked for, what
each one tipped, and how much the session has earned per hour.

### Goals

1. A movable main window listing every group member except the seller, with
   name, level, the message that got them invited, the gold traded with them,
   and an uninvite button.
2. Zone mismatches shown on that uninvite button instead of the separate
   remove button, which goes away.
3. A session: gold earned from trades with group members, elapsed time and
   gold per hour, reset by a button, surviving `/reload` and logout.
4. A loose match window, attached to the main window, listing loose matches
   with an invite button, replacing the loose match chat lines.
5. Shift-click on the minimap button opens the main window.

### Non-goals

- Message parsing (destination detection). The request column shows the raw
  message; parsing may come later.
- Counting gold from anything other than completed trades with group members:
  no vendor, mail, repair or trades with players outside the group.
- Fixing the `GatherGroupState` already-grouped check (see "Known issue").

### Anti-goals

- Losing the session to a `/reload` or a disconnect in the middle of selling.
- A tip attributed to the wrong player. Forever names are two words and
  first names repeat ("Song Ye", "Song Yan"), so nothing may be matched by
  first name.
- Chat spam: the per-invite and per-loose-match lines must stop.

### Success criteria

1. A buyer the addon invites appears in the main window with their level and
   their original message; a player invited by hand appears with a blank
   message.
2. A completed trade with a group member updates their tip cell and the
   session's gold earned by exactly the net amount; a cancelled trade and a
   trade with a non-member change nothing.
3. A buyer who joins from another zone gets a green uninvite button; clicking
   it whispers "sorry, wrong city" and removes them. A normal uninvite
   removes without whispering.
4. Leaving or being removed removes the row; the tip stays in gold earned.
5. Gold earned, elapsed time and the member rows' messages and tips survive
   `/reload` and logout. The timer does not count time spent logged out.
6. A loose match appears in the loose match window, not in chat; its invite
   button invites the player and their message appears in the main window.
7. Shift-click on the minimap button opens the main window and does nothing
   if it is already open.
8. Name shortening, message truncation, gold formatting, time formatting,
   gold per hour and the session bookkeeping are tested with `luajit`.

## Verified API facts (Forever)

Probed in the live client on 2026-11-30, in a raid with an alt.

| Probe                                             | Result                                                                                                                               | Used for                                    |
| ------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------- |
| `UnitName("NPC")` during a trade                  | `"Song"`, `"Yan"`: the last name comes back as the second return, in the slot normally used for the realm                            | not used; first name alone is ambiguous     |
| `UnitGUID("NPC")` during a trade                  | `"Player-6798-00290FA3"`                                                                                                             | trade partner identity                      |
| `UnitGUID("raid" .. i)`                           | the same GUID for the same player                                                                                                    | matching a trade partner to a roster member |
| `TradeFrameRecipientNameText:GetText()`           | `"Song Yan"`                                                                                                                         | not used; GUID is enough                    |
| `GetPlayerTradeMoney()` / `GetTargetTradeMoney()` | copper each side has put in; both read `0` from `TRADE_CLOSED` on                                                                    | must be captured while the trade is open    |
| Money events                                      | `TRADE_MONEY_CHANGED` fired for the partner's money; no event fired for the seller's own money, but `TRADE_ACCEPT_UPDATE` carried it | capture on both events                      |
| Completed trade                                   | `TRADE_CLOSED` twice, then `UI_INFO_MESSAGE` with id 251 and text `"Trade complete."`; `PLAYER_MONEY` after                          | completion signal                           |
| Cancelled trade                                   | `TRADE_CLOSED` twice, then `UI_INFO_MESSAGE` with id 250 `"Trade canceled."`; a `PLAYER_MONEY` with no change in gold                | ignored                                     |
| `ERR_TRADE_COMPLETE`                              | `"Trade complete."`                                                                                                                  | locale-safe comparison for completion       |
| `UnitGUID("NPC")` after close                     | `nil` (the name was `nil`)                                                                                                           | partner must be captured at `TRADE_SHOW`    |
| `GetRaidRosterInfo` level for an offline member   | `0`                                                                                                                                  | shown as `-`                                |

Not yet probed: everything in a party rather than a raid (see "Open item").

## Approaches

1. **Hand-built frames with pure logic split out (chosen).** Plain frames,
   `UIPanelButtonTemplate` and `UIPanelScrollFrameTemplate`, all already
   proven on Forever by `Options.lua`; a fixed pool of row frames reused as
   the table scrolls. Formatting and bookkeeping live in pure files tested
   with `luajit`, as `Matcher.lua` and `ZonePolicy.lua` are today.
2. **`ScrollBox` with a data provider.** Less row-recycling code, but not
   verified to exist on Forever's client; if missing the work restarts.
3. **A UI library such as AceGUI.** Dropped: the project takes no library
   dependencies.

The seller chose 1.

## Decided by the seller

- Gold earned is the net of completed trades with group members only: what
  they gave minus what the seller gave. It equals the sum of the tip column
  except that a member who leaves takes their row but not their tip.
- The session, and the rows' messages and tips, survive `/reload` and logout.
  The timer pauses while logged out. Only the reset button ends a session.
- The member table lists every group member except the seller, including
  players invited by hand (blank message).
- A negative tip (the seller gave gold) shows with a minus sign in gold
  coloured text; a positive tip is white.
- The "invited ..." and "loose match ..." chat lines stop. Errors and `/mps`
  command replies stay in chat.
- The main window does not open on login; it opens with shift-click on the
  minimap button or `/mps window`. The loose match window starts closed and
  does not open itself when a loose match arrives.

## Design

### Identity: GUID everywhere

Every per-player record is keyed by GUID, never by name:

- An invite from chat already has the sender's GUID (`CHAT_MSG_*` return 12,
  already passed to `HandleCandidate` as `senderGuid`).
- A loose match likewise.
- A roster member's GUID is `UnitGUID("raid" .. index)` in a raid.
- The trade partner's GUID is `UnitGUID("NPC")`, captured at `TRADE_SHOW`.

Names are kept only for display and for `UninviteUnit` and the whisper,
which take the roster name ("Song Yan").

### Session (saved, per character)

A new per-character saved variable, `MagePortalSellerSession`, declared with
`## SavedVariablesPerCharacter` in the `.toc`, so an alt has its own session.

```lua
MagePortalSellerSession = {
	elapsedSeconds = 0, -- time logged in since the last reset
	goldEarnedCopper = 0, -- net copper from completed member trades
	requestMessageByGuid = {}, -- guid -> the message that got them invited
	tipCopperByGuid = {}, -- guid -> net copper traded with them
	zoneMismatchByGuid = {}, -- guid -> zone, for a green uninvite button
}
```

The timer adds real seconds while the client runs: a frame `OnUpdate`
handler (always available, unlike the unprobed `C_Timer.NewTicker`) adds the
`GetTime()` delta to `elapsedSeconds` about once a second. Logged out
time is never added because nothing runs. Reset sets every field back to the
empty values above.

### Pure files (tested with luajit, no WoW globals)

**`Display.lua`**

- `ShortenName(fullName)` -> the full name if it is 15 characters or fewer,
  otherwise the first word only.
- `TruncateText(text, maximumCharacters)` -> `shownText, wasTruncated`.
  Over the limit it shows the first `maximumCharacters - 3` characters plus
  `...`, 30 characters in total for a cap of 30. Counts UTF-8 characters, not
  bytes, so a multi-byte character is never cut in half.
- `FormatCopper(copper)` -> text such as `12g 5s 3c`, units that are zero
  left out, `0c` for zero, and a leading `-` for a negative amount.
- `FormatDuration(seconds)` -> `h:mm:ss`, hours not padded (`0:04:09`,
  `12:00:00`).
- `GoldPerHourCopper(goldEarnedCopper, elapsedSeconds)` -> copper per hour,
  or `nil` while `elapsedSeconds` is under 60 (shown as `-`, so the first
  tip does not show an absurd rate).

**`Session.lua`** — functions on the table above:

- `Session.Backfill(session)` fills missing fields (a fresh install, or a
  session saved by an older version).
- `Session.Reset(session)`.
- `Session.AddElapsed(session, seconds)`.
- `Session.RecordRequest(session, guid, message)`. Called only once the
  invitee is in the roster (see "Pending invites"), never at invite time,
  or the next prune would delete it.
- `Session.RecordTrade(session, guid, netCopper)` adds to that member's tip
  and to `goldEarnedCopper`.
- `Session.RecordZoneMismatch(session, guid, zone)`.
- `Session.PruneDeparted(session, roster)` removes request, tip and
  mismatch entries for GUIDs not in the roster. `goldEarnedCopper` is not
  touched. It does nothing when the roster is empty or any member has no
  GUID, so a disconnect, a loading screen or a party does not wipe the
  table; Core runs it only in a raid.
- `Session.BuildRows(session, roster, sellerGuid)` -> one row per roster
  member except the seller, in roster order:
  `{ guid, name, level, requestMessage, tipCopper, zoneMismatch }`.

**`LooseList.lua`** — an in-memory list, newest first, of
`{ guid, name, message }`:

- `LooseList.Add(list, guid, name, message)`: a second loose match from the
  same GUID replaces the first and moves to the top; the list is capped at
  50 and the oldest drop off.
- `LooseList.Remove(list, guid)`.

**`ZonePolicy.lua`** gains a `guid` field on roster entries and passes it
through on `mismatched` entries, so Core can record mismatches by GUID. Its
decisions are unchanged.

### Pending invites (in memory)

Core keeps `pendingRequestByGuid`: guid -> `{ message, invitedAt }` for
players invited (from chat or the loose window) who have not joined yet. On
every roster check, a pending GUID now in the roster moves into the session
with `Session.RecordRequest` and leaves the pending table. Entries older
than 300 seconds are dropped, matching the zone check's pending table. Not
saved: an invite outstanding across a `/reload` loses its message, which is
acceptable for a window of seconds.

A chat event with an empty or missing GUID (not seen so far) is keyed by
the realm-stripped sender name instead, so it is never dropped silently.

### Roster

One helper in Core, `GatherRoster()`, returns
`{ name, level, zone, online, guid }` per member, from
`GetRaidRosterInfo(index)` (returns 1, 4, 7, 8) and `UnitGUID("raid" ..
index)`. The zone check, the trade tracker and the window all use it.

### Trade tracking (WoW glue)

- `TRADE_SHOW`: remember `UnitGUID("NPC")`; reset the captured amounts to 0.
- `TRADE_MONEY_CHANGED`, `TRADE_ACCEPT_UPDATE`: capture
  `GetTargetTradeMoney()` and `GetPlayerTradeMoney()`. Any change to the
  money clears both accepts, so the last capture is the final amount.
- `UI_INFO_MESSAGE` whose text equals `ERR_TRADE_COMPLETE`: if the
  remembered GUID is in the roster, `Session.RecordTrade(guid, target -
player)`. Then forget the trade. A zero net is not recorded.
- Anything else (`"Trade canceled."`, a trade with a non-member) records
  nothing.

### Main window (WoW glue)

```
+-------------------------------------------------------------+
| Mage Portal Seller                              [>>] [X]    |
+-------------------------------------------------------------+
| Name             Lvl  Request                     Tip     x |
| Song Yan          60  WTB port to TB              2g     [x]|
| Stormgale         58  anyone port uc pls...       -50s   [x]|  <- gold text
| Fkiliyaku Bank     -                                     [x]|
|                                                    (scroll) |
+-------------------------------------------------------------+
| Gold earned: 14g 20s                                   [@]  |
| Session: 1:12:05     12g 3s / hour                          |
+-------------------------------------------------------------+
```

- Title: the addon name. Top right: a close button, and to its left a
  toggle for the loose match window.
- Movable by dragging the title area; position saved in `MagePortalSellerDB`
  and restored on load.
- The table shows rows from `Session.BuildRows` in a scroll frame with a
  fixed pool of row frames; a raid can hold 39 rows.
- **Name**: `Display.ShortenName`. Stormgale Swiftcurrent is 22 characters,
  so it shows as `Stormgale`.
- **Level**: the roster level; `-` for 0 (an offline member).
- **Request**: `Display.TruncateText(message, 30)`; when truncated, hovering
  shows the full message in a tooltip. Blank for players invited by hand.
- **Tip**: `Display.FormatCopper`; blank when no trade happened; gold
  coloured when negative.
- **Uninvite**: an `x` button. Normal: `UninviteUnit(name)`, no whisper.
  When the row has a zone mismatch the button is tinted green and its
  tooltip names the zone; clicking it whispers "sorry, wrong city" and then
  calls `UninviteUnit(name)`.
- A row disappears when its member leaves the roster, for any reason.
- **Gold earned**: `Display.FormatCopper(goldEarnedCopper)`, followed by a
  refresh icon that resets the session.
- **Time and GPH**: `Display.FormatDuration(elapsedSeconds)`, followed by
  `Display.GoldPerHourCopper` formatted with `FormatCopper` and `/ hour`.
- Refreshes on `GROUP_ROSTER_UPDATE`, after a recorded trade, after a reset,
  and every second for the timer (only the timer line, only while shown).

### Loose match window (WoW glue)

```
+------------------------------------------+
| Loose matches                            |
+------------------------------------------+
| Name             Message           Invite|
| Chilled          port pls          [+]   |
| Ebull            anyone portal to...[+]  |
+------------------------------------------+
```

- Anchored to the main window's right edge, same height, not movable on
  its own; it follows the main window because it is anchored to it. Hidden
  when the main window is closed.
- **Name**: `Display.ShortenName`. **Message**: as the main window's
  request column, 30 characters with a tooltip.
- **Invite**: checks `GroupPolicy.Evaluate` (group full, raid without
  invite rights, already grouped); if allowed, `C_PartyInfo.InviteUnit`,
  adds the player to `pendingRequestByGuid` and the pending zone check, and
  removes the entry from the list. Loose matches keep arriving in dry run;
  the invite button still invites, because it is the seller's own click. The seller's click skips
  the invite throttles. If not allowed, prints the reason in chat.

### Changes to existing behaviour

- `HandleCandidate`: a loose match calls `LooseList.Add` and refreshes the
  loose window instead of printing. A real invite adds the sender to
  `pendingRequestByGuid` and no longer prints the "invited ..." line. The
  invite sound stays. Dry run lines still print, since dry run exists to show
  what would happen.
- Zone check: a mismatch calls `Session.RecordZoneMismatch` and plays the
  raid warning sound; the `"X is in Y"` chat line stops. The mismatch is
  always shown on the button.
- `ZoneRemoveButton.lua` and its `.toc` line are deleted.
- The options page's "When a buyer joins from another zone" radios and the
  `zoneMismatchAction` default are removed, since the green button is now
  always shown and nothing reads the setting. A saved value left in
  `MagePortalSellerDB` is harmless.
- `Minimap.lua`: shift plus left click opens the main window (`Show`, never
  toggle) and does not toggle the addon. Tooltip mentions it.
- `/mps window` opens the main window.
- README: the window, the loose match window, the session, and the removed
  chat lines.

## Left to the builder

- The seller leaves the look to the builder and will ask for changes.
- Exact sizes, fonts and column widths, within the sketch above.
- Templates: stay with those already proven on Forever (`UIPanelButtonTemplate`,
  `UIPanelScrollFrameTemplate`, `InputBoxTemplate`, `UIRadioButtonTemplate`).
  The close and toggle buttons can be small `UIPanelButtonTemplate` buttons
  reading `X` and `>>`, as the remove button's `x` was. Any other template
  gets a probe line in the plan's first task.
- How the green tint is applied to the uninvite button.
- The refresh icon's texture.
- Whether the loose window's invite button reads `+` or `Invite`.

## Open item: parties

Every probe so far ran in a raid. The seller has deferred party testing:
this change targets raids, and party support is not verified. Before
relying on the window in a five player party, a later probe answers: does `GetRaidRosterInfo` return
name, level, zone and online in a party, and in what order relative to
`party1..4`; and is `UnitGUID("raid" .. i)` valid in a party (it is not
expected to be; `UnitGUID("party" .. i)` and `UnitGUID("player")` are the
likely alternative). `GatherRoster` is the only place that changes.

## Known issue (out of scope)

`GatherGroupState` reads `UnitName(unit)`'s first return only, which on
Forever is the first name. The already-grouped check compares `"Song"` with
`"Song Yan"` and never matches, so a buyer already in the group can be sent
another invite. The loose window's invite uses the same check. Fixing it is
a separate change.

## Testing

Offline, with `luajit`:

- `tests/display_test.lua`: names at 15 and 16 characters, a single-word
  name, truncation at exactly 30 and 31 characters, a multi-byte message,
  copper formatting for 0, copper only, mixed units, a whole gold amount and
  a negative amount, durations across an hour boundary, gold per hour under
  and over 60 seconds.
- `tests/session_test.lua`: backfill of an empty and a partial table; a
  trade adds to the tip and the total; pruning drops a departed member's
  row data but keeps the total; rows skip the seller and keep roster order;
  reset empties everything.
- `tests/looselist_test.lua`: dedupe by GUID moves to the top; cap at 50
  drops the oldest; remove.
- `tests/zonepolicy_test.lua`: mismatches carry the GUID.

In game (manual checklist in the plan): invite, trade both ways, cancel a
trade, a zone mismatch with its green button, a normal uninvite, a loose
match invite, `/reload` and logout keep the session, reset, shift-click.
