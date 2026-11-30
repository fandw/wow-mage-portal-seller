# Mage Portal Seller — Forever: zone check and options screen

Date: 2026-11-20
Status: approved design, pending implementation plan

Builds on `2026-08-26-mage-portal-seller-design.md`. That document records the
original TBC build and is not edited; where this one disagrees, this one wins.

## Purpose

The addon now targets WoW Forever 1.60.1 (TOC `Interface: 16001`, level cap
60). Three changes adapt it to how the seller plays there:

1. Remove the Shattrath references, which do not exist on Forever.
2. Flag (and optionally offer to remove) buyers who join the group from a
   different zone than the seller.
3. An in-game options screen for the word lists and the numeric settings.

### Success criteria

1. No Lua file and not the README mentions Shattrath, and every
   matcher test keeps its original verdict and reason.
2. A buyer the addon invited, who joins while in a different zone than the
   seller, produces a chat warning and a distinct sound. With
   `zoneMismatchAction = "remove"` a button also appears that removes them
   from the group when the seller clicks it.
3. A player the seller invited by hand is never zone-checked.
4. Every word list and every numeric setting listed under "Options screen" can
   be edited in game, survives `/reload`, and each list can be reset to its
   shipped defaults.
5. The parsing, validation and zone-decision logic is checked without
   launching the game.

## Why the zone check happens after joining

The only API that reports a stranger's zone is `/who`
(`C_FriendList.SendWho`). Since patch 8.2.5 (Mainline, which Forever shares)
it requires a hardware event: it cannot be called from a chat event or a
timer, and the server additionally drops throttled queries without a reply.
Inviting blind and checking once the buyer is in the group is the only
hands-free option. Rejected alternatives:

- **Local sources only** (say, yell, zone General). Trade and LookingForGroup
  are shared across every capital of a faction, so this would lose most
  requests.
- **Click to check first.** Accurate, but ends the hands-free behaviour.

## Part 1: Shattrath cleanup and list ownership

### Shattrath

There is no Shattrath logic in the code. Only test fixture lines and docs
mention it:

- `tests/matcher_test.lua`: rewrite each Shattrath/shatt line with a Forever
  capital (`org`, `orgrimmar`, `undercity`, `uc`, `thunder bluff`, `ironforge`,
  `stormwind`, `darnassus`). Each line keeps its expected verdict and reason.
- `README.md`: the "Known behaviour" competitor-advert example.

### Ownership change

`subjectKeywords` and `buyMarkers` move from code-owned to user-owned in
`Config.lua`. All four lists (`subjectKeywords`, `buyMarkers`, `vetoTerms`,
`watchedChannelPrefixes`) are then copied from the defaults only when absent,
and are never overwritten on load. `codeOwnedListKeys` and its branch in
`Config.BackfillDefaults` are removed.

Consequence, accepted: a later edit to `Matcher.defaultLists` reaches an
existing install only when the seller presses that list's "Reset to defaults"
button. The README "Tuning" section is rewritten to say so.

### New setting

`zoneMismatchAction`: `"warn"` (default) or `"remove"`. Backfilled like any
other scalar.

### Pure helpers (Config.lua, unit-tested)

- `Config.ParseTermList(text)`: splits on newlines, trims each line,
  lowercases it, drops blank lines and later duplicates. Returns an array.
- `Config.FormatTermList(terms)`: joins with `"\n"`.
- `Config.ParseBoundedInteger(text, minimum, maximum)`: returns the integer,
  or `nil, reason` when the text is not a whole number or out of bounds.
  `maximum` may be nil for no upper bound.

Bounds used by the options screen:

| Setting | Minimum | Maximum |
|---|---|---|
| `minimumSellerLevel` | 1 | 60 |
| `inviteCooldownSeconds` | 0 | none |
| `maxInvitesPerMinute` | 1 | none |

`defaultSettings` in `Core.lua` is published as
`MagePortalSeller.defaultSettings` so the reset buttons can copy from it.

## Part 2: Zone check after joining

### Tracking

Core keeps `pendingZoneCheckByPlayer`: realm-stripped name to the `GetTime()`
of the invite. An entry is added only when an invite is actually sent (never
in dry run). Entries older than 300 seconds are pruned on every check,
which covers declined and expired invites.

### Check

On `GROUP_ROSTER_UPDATE`, and every 2 seconds on a `C_Timer.After` re-check
while the pending table is not empty, Core builds a roster of
`{ name, zone, online }` from `GetRaidRosterInfo(index)` (name is return 1,
zone is return 7, online is return 8), for `index = 1, GetNumGroupMembers()`,
and hands it with the pending table and `GetRealZoneText()` to
`ZonePolicy.Evaluate`. The timer is needed because a buyer who has just
joined is listed offline, and their real zone arriving fires no roster event
(see "Verified API facts (Forever)").

### ZonePolicy.lua (pure, unit-tested)

`ZonePolicy.Evaluate(pendingNames, roster, sellerZone)` returns two arrays:

- `resolved`: pending names found in the roster with a usable zone. Core
  removes these from the pending table, so each buyer is checked once.
- `mismatched`: the subset of `resolved` whose zone differs from
  `sellerZone`, as `{ name, zone }`.

A member who is offline (roster return 8 false) or whose zone is nil or
`""` is not usable: the name stays pending and is retried on the next check.
The online flag is used rather than the `"Offline"` zone string because it
does not depend on the client's language. Name comparison is case-insensitive and
ignores the realm suffix. Names not in the pending table are ignored, which
is what keeps hand-invited players out of it.

### Action

For each mismatch Core prints
`MPS <name> is in <zone>, you are in <sellerZone>` and plays a sound distinct
from the invite alert. When `zoneMismatchAction == "remove"` it also queues
the player on the remove button in `ZoneRemoveButton.lua`. Forever blocks
`UninviteUnit` when an addon calls it from event code, but allows it from a
click, so removal cannot be automatic. The button reads
`Remove <name> (<zone>)`, with `+N more` when several are queued. Clicking it
whispers the player "sorry, wrong city" and calls `UninviteUnit`; `x` keeps
them. "removed <name> from the group" prints only once the roster no longer
lists them, and queued players who leave on their own drop off the button.

The check runs once per buyer, as soon as the roster reports a usable zone
for them after they join. A buyer who joins from elsewhere and then travels
over is still reported.

### Verify in game before relying on it

1. `GetRaidRosterInfo` returns a zone for party members, not only in a raid.
2. The name of the remove-from-group call (`UninviteUnit` or
   `C_PartyInfo.UninviteUnit`) and that an addon may call it outside a
   hardware event.
3. The distinct sound's `SOUNDKIT` id resolves.

The implementation plan starts with a probe task for these, in the style of
the original design's "Verified API facts" table.

### Verified API facts (Forever)

Probed in the live client on 2026-11-30, in a raid (not a party).

| Probe | Result | Used for |
|-------|--------|----------|
| `GetRealZoneText()` in a capital | `"Orgrimmar"` | the seller zone string |
| `GetRaidRosterInfo` in a raid | name at return 1, exactly as shown in game including the space (`"Song Yan"`); zone at return 7; online at return 8 | roster source for the zone check |
| `GetRaidRosterInfo` for a member who has just joined | zone `"Offline"`, online `false`; their real zone arriving fires no `GROUP_ROSTER_UPDATE` | why the check also re-runs on a 2 second timer while anyone is pending |
| `GetRaidRosterInfo` in a party | not probed | item 1 above is still open for parties |
| `UninviteUnit(name)` from addon event code | blocked: "Interface action failed because of an AddOn" | why removal is a click-to-remove button |
| `UninviteUnit(name)` from `/run`, and from an addon button's `OnClick` | works with a spaced name | the remove button |
| `/uninvite <spaced name>` | works | unused; the fallback if `UninviteUnit` is ever fully protected |
| `C_PartyInfo.UninviteUnit` | not probed | unused |
| `SendChatMessage(text, "WHISPER", nil, name)` from a button click | works with a spaced name | the "sorry, wrong city" whisper |
| `SOUNDKIT.RAID_WARNING` | `8959` | the mismatch sound |

## Part 3: Options screen

### Placement

New file `Options.lua`, WoW UI glue with no offline tests, listed last in the
`.toc`. It builds one canvas frame and registers it with
`Settings.RegisterCanvasLayoutCategory` and `Settings.RegisterAddOnCategory`
under the name "Mage Portal Seller" (Esc > Options > AddOns). No library
dependency.

### Contents

- Four multi-line edit boxes in scroll frames, one term per line, each with a
  "Reset to defaults" button: subject keywords, buy markers, veto terms,
  watched channels.
- Three single-line numeric boxes: minimum seller level, per-player cooldown
  (seconds), max invites per minute.
- Two radio buttons: "Warn" / "Warn and show a remove button".

### Behaviour

- A list box saves when it loses focus, via `Config.ParseTermList`.
- A numeric box saves on Enter or loss of focus, via
  `Config.ParseBoundedInteger`. Invalid input reverts the box to the saved
  value and prints the reason.
- Reset copies the shipped list into the DB and refreshes the box.
- The frame reloads every control from `MagePortalSellerDB` on `OnShow`, so
  edits made through slash commands (`/mps veto add`, `/mps cd`) appear.

### Opening it

- `/mps config`.
- Right-click on the minimap button. Left click still toggles; the button
  registers both buttons, and the tooltip mentions right-click.

Both call `Settings.OpenToCategory(category:GetID())`.

Existing slash commands are unchanged.

## Testing

Offline:

- `tests/matcher_test.lua`: Shattrath lines rewritten, verdicts unchanged.
- `tests/config_test.lua`: subject keywords and buy markers are no longer
  refreshed on load (an edited list survives a second backfill);
  `ParseTermList` trimming, lowercasing, blank and duplicate removal;
  `FormatTermList` round trip; `ParseBoundedInteger` accepts bounds, rejects
  below/above, non-numbers and fractions.
- `tests/zonepolicy_test.lua` (new): same zone resolves without mismatch;
  different zone resolves as a mismatch; an offline member and an unknown
  zone stay pending; non-pending roster members are ignored; realm suffix and case
  differences still match.

In game (manual checklist in the plan): the probe facts above; the options
page appears, each control saves and survives `/reload`, reset works, invalid
numbers revert; a friend joining from another zone triggers the warning, and
in remove mode the button appears and a click whispers and removes them.

## Non-goals

- No `/who` lookup of any kind.
- No checkboxes for enabled, dry run or per-source toggles on the options
  screen (they stay on the minimap button and slash commands).
- No merging of shipped list updates into edited lists.
