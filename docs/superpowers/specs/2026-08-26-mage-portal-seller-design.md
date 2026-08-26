# Mage Portal Seller — Design

Date: 2026-08-26
Status: approved design, pending implementation plan

## Purpose

A World of Warcraft addon for a mage selling portals. It watches chat for
players asking to buy a portal and automatically invites them to the party,
so the seller wins the race against other mages watching the same channel.

### Success criteria

1. A player typing `wtb port to shatt` in a watched channel receives a party
   invite without the seller touching the keyboard.
2. A player typing `WTS portals to Shattrath 3g` does NOT receive an invite.
3. No player receives more than one invite per cooldown window.
4. A burst of matching messages cannot produce more than `maxInvitesPerMinute`
   invites.
5. The matcher's verdicts can be checked without launching the game.

## Target client

Official Blizzard Burning Crusade Classic, **2.5.6**. TOC `Interface: 20506`
(the number is `major*10000 + minor*100 + patch`). Authoritative check from the
client, if it ever matters: `/run print(select(4, GetBuildInfo()))`.

### Verified API facts

These were confirmed by running probes in the live client on 2026-08-26.
They are recorded because several contradict the older Classic idioms that
documentation and memory suggest.

| Fact | Result | Consequence |
|------|--------|-------------|
| `InviteUnit` global | **nil** | Must NOT be used. Calling it throws "attempt to call a nil value". |
| `C_PartyInfo.InviteUnit` | function | The only invite API. Used unconditionally, no fallback probe. |
| `SOUNDKIT.READY_CHECK` | 8960 | `SOUNDKIT` table exists and is usable for named sound IDs. |
| Lua frontier pattern `%f` | works | `("wtb port to shatt"):find("%f[%a]port%f[%A]")` returns `5 8`; `("important report")` returns nil. Word-boundary matching is sound. |
| `GetNumGroupMembers`, `IsInRaid` | functions | Modern names, available. Guards can use them directly. |

### CHAT_MSG_CHANNEL argument layout

Captured live. The sample message was `375 Tailor LFW blahblah` from
`Ebull-Nightslayer` in Trade.

| # | Observed value | Meaning | Used? |
|---|---|---|---|
| 1 | `375 Tailor LFW blahblah` | message text | yes — matcher input |
| 2 | `Ebull-Nightslayer` | sender, realm-qualified | yes — invite target |
| 3 | (empty) | language name | no |
| 4 | `2.Trade - City` | decorated channel name | no |
| 5 | `Ebull` | sender, short form | no — derived from arg2 instead |
| 6 | (empty) | special flags | no |
| 7 | `2` | zone channel id | no |
| 8 | `2` | channel index | no |
| 9 | `Trade - City` | channel base name | yes — channel filter |
| 10 | `0` | language id | no |
| 11 | `9163` | line id | no |
| 12 | `Player-6065-0468804F` | sender GUID | no |
| 13 | `0` | bnet sender id | no |
| 14-17 | `false` | misc flags | no |

**arg9 includes the zone suffix.** It is `Trade - City`, not `Trade`. The
channel filter therefore does a case-insensitive **prefix** match rather than
an equality test. An equality test against `trade` would match nothing and the
addon would appear to run correctly while never firing.

**arg2 includes the realm; arg5 does not.** The full `Name-Realm` form is
passed to the invite call. A realm-stripped copy is derived from arg2 via
`name:match("^([^%-]+)")` for self- and group-comparisons.

`CHAT_MSG_SAY`, `CHAT_MSG_YELL` and `CHAT_MSG_WHISPER` use arg1 = text and
arg2 = sender, with no channel argument.

## Architecture

```
mage-portal-seller/
├── MagePortalSeller.toc
├── Matcher.lua
├── Core.lua
├── tests/matcher_test.lua
└── README.md
```

Load order in the TOC is `Matcher.lua` then `Core.lua`.

### Matcher.lua

Exposes one function on a shared addon table:

```lua
MagePortalSeller.Matcher.Evaluate(text, lists) --> matched, reason, confidence
```

**Hard constraint: this file references no WoW global.** No `UnitName`, no
`GetTime`, no `print`, no `SOUNDKIT`. It is plain Lua 5.1 over a string. This
is what allows the test suite to run under `luajit` outside the game, and it
is the single most important structural rule in the project.

`lists` is a table of `subjectKeywords`, `buyMarkers` and `vetoTerms`. Passing
the word lists in rather than reading a global is what lets the test suite
supply its own corpus-specific lists, and is part of the no-WoW-globals rule.

Return values:

- `matched` — boolean
- `reason` — one of `buy-marker`, `loose-subject`, `veto:<term>`, `no-subject`
- `confidence` — `strong` when a buy marker fired, `weak` otherwise

`confidence` never gates the invite. It only tags the printed log line so the
seller can tell at a glance which invites came from an explicit buy request
and which came from a bare mention of the word.

### Matching rules

Evaluated against a lowercased copy of the message.

**Stage 1 — subject required.** The message must contain a portal token on
word boundaries, using `%f[%a]<word>%f[%A]`:

    portal, portals, port, ports, prt, prts

Word boundaries are load-bearing. A plain substring search for `port` matches
*important*, *reported*, *support*, *teleporter*, and *airport*. If no subject
token is present, return `false, "no-subject"`.

**Stage 2 — buy markers win.** Buy markers and veto terms are matched as
**plain substrings** (`string.find(text, term, 1, true)`), not patterns. This
matters: `s>` in the veto list, and any term a user adds later containing
`-`, `%`, `(` or `.`, would be misparsed as a Lua pattern otherwise. Only
Stage 1 subject tokens use pattern matching, and only for word boundaries.

If the message contains any of these multi-word markers, the message matches immediately and the veto list is not
consulted:

    wtb, lf port, lf a port, lf mage, looking for a port, looking for port,
    need port, need a port, anyone selling port, anyone sell port,
    who sells port, who is selling port, can i get a port, any mage

Markers are deliberately multi-word and portal-adjacent. A bare `need` or
`lf` would fire on unrelated trade chatter. This tier exists because
`anyone selling portals?` is a customer, and a veto-first design would
wrongly kill it on the word `selling`.

**Stage 3 — veto.** For messages with no buy marker, any of these terms
kills the match. Returns `false, "veto:<term>"`:

    wts, s>, sell, for sale, portals up, port up, offering,
    dark portal, portal room, recruiting

Because these are substrings, `sell` already covers `selling`, `sells` and
`seller`; listing those separately would just be noise in a list the seller
edits by hand.

`dark portal` and `portal room` are locations, not requests. `recruiting`
catches guild adverts from guilds with `Portal` in the name.

**Stage 4 — loose match.** Subject present, no buy marker, no veto: match,
with `reason = "loose-subject"` and `confidence = "weak"`. This is the loose
behaviour the seller chose; it accepts false positives in exchange for
catching unusually worded requests.

Prices are never vetoed. `wtb port shatt 5g` and `WTS ports 5g` both contain a
price; only the verb distinguishes them.

### Core.lua

Registers `CHAT_MSG_CHANNEL`, `CHAT_MSG_SAY`, `CHAT_MSG_YELL`,
`CHAT_MSG_WHISPER` on a single frame and dispatches by event name.

**Invite pipeline.** Guards run cheapest-first. Any failure silently drops the
message; only a successful invite prints.

1. `db.enabled` is true
2. Source is enabled in `db.sources`
3. For `CHAT_MSG_CHANNEL` only: arg9 lowercased begins with a watched prefix
4. Sender (realm-stripped) is not the player
5. `Matcher.Evaluate` returns matched
6. Sender is not within `db.inviteCooldownSeconds` in the seen-table
7. Global rate limiter has headroom
8. Not `IsInRaid()`
9. `GetNumGroupMembers() < 5`
10. Sender is not already in the player's group
11. `C_PartyInfo.InviteUnit(fullName)`, record timestamp, play sound, print

**Throttles.** Two, doing different jobs.

- *Per-player cooldown*, default 300s, keyed by realm-stripped name. Stops one
  persistent buyer re-spamming Trade from collecting six invites.
- *Global rate limit*, default 6 invites per rolling 60s. This is the
  important one under loose matching: if the matcher misfires during a busy
  Trade minute it caps the damage at 6 unwanted invites instead of 40.

The seen-table is pruned of expired entries on each check, so it cannot grow
without bound across a long session.

**Group membership check.** Iterates `party1`..`party4` comparing
realm-stripped names rather than calling `UnitInParty` with a name string,
whose behaviour with realm-qualified names is not worth relying on.

**Failure modes.** `C_PartyInfo.InviteUnit` returns nothing and reports
failure only as a red system message. The addon does not attempt to parse
those, and does not retry. It prints what it attempted; the seller sees the
result in the default chat frame.

## Configuration

`SavedVariables: MagePortalSellerDB`, account-wide.

```lua
{
  enabled              = true,
  inviteCooldownSeconds= 300,
  maxInvitesPerMinute  = 6,
  alertSoundId         = <see note below>,
  sources              = { channel=true, say=true, yell=true, whisper=true },
  watchedChannelPrefixes = { "trade", "general", "lookingforgroup" },
  subjectKeywords      = { ... },  -- Stage 1 list, verbatim
  buyMarkers           = { ... },  -- Stage 2 list, verbatim
  vetoTerms            = { ... },  -- Stage 3 list, verbatim
}
```

Defaults are deep-copied into the DB on first load, and missing keys are
back-filled on later loads so an added setting does not require wiping saved
variables.

Guild chat is not watched. `CHAT_MSG_GUILD` is not registered.

The alert sound is a plain numeric ID so it can be changed without a code
edit. `SOUNDKIT.READY_CHECK` was rejected as the default despite being loud
and distinctive: it is the raid ready-check gong, and hearing it would make
the seller look at the wrong part of the screen.

**Open item.** Only `SOUNDKIT.READY_CHECK` (8960) has been confirmed to exist
on this client. The intended default, `SOUNDKIT.IG_QUEST_LIST_COMPLETE`, has
not been verified and must not be written into the code on the strength of
memory — the `InviteUnit` finding above is precisely what that costs. Verify
first with:

    /run print(tostring(SOUNDKIT.IG_QUEST_LIST_COMPLETE), tostring(SOUNDKIT.AUCTION_WINDOW_OPEN))

If it resolves to a number, use it. If nil, fall back to whichever of the two
does resolve, and failing both, ship 8960 with a comment.

## Slash commands

| Command | Effect |
|---------|--------|
| `/mps` | print status: enabled, cooldown, rate limit, watched sources |
| `/mps on` / `/mps off` | toggle `db.enabled` |
| `/mps test <text>` | run the matcher, print matched/reason/confidence, invite nobody |
| `/mps veto add <text>` | append to `vetoTerms` |
| `/mps veto del <text>` | remove from `vetoTerms` |
| `/mps list` | print the current veto list |
| `/mps cd <seconds>` | set `inviteCooldownSeconds` |

Runtime editing is provided for the **veto list only**. Subject keywords and
buy markers change roughly never and are edited in the file; veto terms are
what the seller will want to add the moment something starts misfiring,
without a `/reload`.

`/mps test` is the in-game half of the tuning loop: paste a line that just
misfired, see the verdict, no invite goes out.

## Testing

`tests/matcher_test.lua`, run with `luajit tests/matcher_test.lua` from the
project root. Exits non-zero on any mismatch and prints each failure as
`expected/got` alongside the offending line.

The matcher is written test-first.

Corpus covers, at minimum:

*Should match*
- `wtb portal to shatt`
- `lf mage port to org, paying 5g`
- `need a port to shattrath pst`
- `any mage for a port to IF?`
- `anyone selling portals to shatt?` (buy marker beats the `selling` veto)
- `portal to darnassus? will tip`

*Should not match*
- `WTS Portals to Shattrath 3g pst` (veto: wts)
- `selling ports to any city, 4g` (veto: selling)
- `anyone at the dark portal yet` (veto: dark portal)
- `meet me in the portal room` (veto: portal room)
- `<Portal> is recruiting raiders` (veto: recruiting)
- `that quest is important` (no subject — word boundary)
- `need a teleporter for the machine` (no subject — word boundary)
- `375 Tailor LFW blahblah` (no subject; the live sample captured above)

Every false positive encountered in game is added to the corpus before the
veto list is changed, so a given mistake cannot regress.

**Core.lua is not unit-tested.** It is WoW API glue; mocking the event system
and `C_PartyInfo` to prove a call happens would cost more than it is worth and
would test the mock. It is verified in game, with `/mps test` covering the
matcher half of its behaviour.

## Non-goals

Deliberately excluded. Each is cheap to add later if asked.

- Auto-whispering the customer a price
- Sales or profit statistics
- A graphical options panel
- A per-player blacklist manager
- Guild chat watching
- Unit tests for Core.lua
- Any WeakAura export

## Known risks

**Unwanted invites.** Loose matching plus immediate invite means misfires land
on strangers. The global rate limiter, the per-player cooldown and the veto
list exist for this; `/mps test` allows tuning without collateral damage. The
addon should be watched, not left unattended, during its first session.

**TOC interface number.** 20506, derived from the confirmed 2.5.6 client. If
wrong, the addon shows as out of date and needs "Load out of date AddOns"
ticked; it does not affect function.

**Channel prefix collisions.** A watched prefix of `general` also matches a
custom channel named `GeneralChat`. Acceptable; the seller controls the list.
