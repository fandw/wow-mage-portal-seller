# Mage Portal Seller

Watches chat for players asking to buy a mage portal and invites them
automatically. Built for Burning Crusade Classic 2.5.6.

## Install

This repository's directory is named `mage-portal-seller`, which is not a
name the client will accept. Copy the repository *contents* into a folder
named exactly `MagePortalSeller`:

```
World of Warcraft/_classic_/Interface/AddOns/MagePortalSeller/
    MagePortalSeller.toc
    Matcher.lua
    Config.lua
    Core.lua
```

The folder name, the `.toc` filename and the addon name must all match
exactly, or the addon does not appear in the AddOns list at all. Copying
`docs/`, `tests/` and `.git/` along with them is harmless — the client only
loads what the `.toc` names.

Then `/reload` or restart the client.

## Minimap button

A button sits on the minimap ring. **Left click toggles the addon**; drag it
around the ring to move it, and its position is remembered.

- **Full colour** - watching chat.
- **Red tint** - not watching, either because you switched it off or because
  this character is not eligible. Hover for which.

It sits on the minimap's edge and follows the frame's actual shape and size,
so it traces a square minimap's sides under ElvUI and similar replacements
rather than orbiting inside it.

## Commands

| Command | Effect |
|---------|--------|
| `/mps` | status: enabled, dry run, cooldown, rate limit, sources |
| `/mps on` / `/mps off` | master toggle |
| `/mps dry` | toggle dry run; `/mps dry on` / `/mps dry off` to be explicit |
| `/mps test <text>` | run the matcher on some text, invite nobody |
| `/mps veto add <text>` | stop matching messages containing this text |
| `/mps veto del <text>` | undo the above |
| `/mps list` | print the veto list |
| `/mps cd <seconds>` | per-player invite cooldown, default 300 |

## Who it runs on

The addon only invites on a mage of at least `minimumSellerLevel`, which
defaults to 70. On any other character it stays quiet, and the minimap button
is red with the reason in its tooltip.

This is a separate check from the on/off toggle, so switching it on on your
main and then playing an alt does not lose the setting. `/mps` reports both.

Level 70 is a proxy for "my main", not a real requirement - mages learn Portal:
Stormwind around level 40 and the Shattrath portals in the mid-60s, so a lower
character can genuinely sell. Lower `minimumSellerLevel` in
`MagePortalSellerDB.lua` if you want that.

## First session

The addon ships live: a match sends the invite immediately. Matching is
loose by design, so the first evening is where you find out which lines in
your Trade channel misfire — and finding out by inviting strangers is a
poor way to learn.

The recommended way in:

1. `/mps dry on`. Every line that would have been invited now prints as
   `MPS [dry] would invite ...` and nothing is sent. Neither throttle
   records anything either, so a busy hour cannot quietly hide later
   misfires behind the rate limit.
2. Park somewhere busy for an evening and read the log. Copy out the lines
   that should not have matched.
3. Tune them away — see below.
4. `/mps dry off` and sell.

Dry run is off by default. It is a recommendation, not a training-wheels
requirement, and it survives a `/reload` once you set it.

## Tuning

Matching is deliberately loose: any whole-word mention of `portal`/`port`
matches unless a veto term suppresses it, so it catches oddly worded
requests at the cost of occasional false positives.

Start every fix the same way: `/mps test <the misfiring message>`. The
`reason` field in the output tells you which of the three tiers claimed it,
and the tiers are fixed in different places.

| `reason` | What claimed it | Where the fix lives |
|----------|-----------------|---------------------|
| `loose-subject` | a bare portal word, nothing else | `/mps veto add` |
| `buy-marker` | an explicit buy phrase, beats the veto list | `Matcher.lua` |
| `veto:<term>` | a veto term suppressed it (false negative) | `/mps veto del` |

A `buy-marker` misfire cannot be fixed with `/mps veto add`. Buy markers are
checked first and return before the veto list is read, so the veto term you
add will never be consulted. Narrow the offending phrase in
`Matcher.buyMarkers` instead. Edits there do reach the game on the next
`/reload`: the shipped word lists are refreshed from `Matcher.lua` on every
load, and only the veto list and the channel prefixes are yours to keep.

The loop:

1. Add the line to `tests/matcher_test.lua` with the verdict you want.
2. Run `luajit tests/matcher_test.lua` and watch it fail.
3. Fix it — `/mps veto add` for a `loose-subject` hit, or narrow the phrase
   in `Matcher.lua` for a `buy-marker` hit. A veto term added in game also
   belongs in `Matcher.defaultLists.vetoTerms` if you want it to survive a
   fresh install.
4. Run the tests again and watch them pass.
5. `/reload` if you edited `Matcher.lua`.

Step 1 is what stops the same mistake coming back, and it is the step people
skip.

## Tests

```bash
luajit tests/matcher_test.lua
luajit tests/config_test.lua
```

The first runs the matcher against a corpus of real chat lines without the
game. The second checks how shipped defaults reach your saved variables:
what gets refreshed on load, and what stays edited. Both exit non-zero on
any mismatch.

## Known behaviour

Not bugs, but not obvious either.

- **Competing mages get invited.** A verb-less advert — `Portals to
  Shattrath 3g pst`, `mage ports 4g pst`, `portals 5g pst` — matches at
  `loose-subject`, because nothing in it distinguishes a seller from a
  buyer except the missing verb. This is the price of loose matching.
  `/mps veto add` to taste; nothing is shipped for it, because strings like
  `g pst` appear in genuine buyer lines too.
- **Both throttles reset on `/reload`.** They are in-memory only, so a
  reload gives everyone a clean cooldown and empties the per-minute window.
- **`maxInvitesPerMinute` has no slash command.** Change it by editing
  `MagePortalSellerDB` in SavedVariables while logged out.
- **In a raid it invites into the raid**, but only when you are the raid
  leader or an assistant - a plain raid member cannot invite at all, so it
  stays silent rather than firing invites that fail. Capacity is 40 there,
  not 5.

- **The party-full guard counts accepted members only.** Under a burst you
  can have more invites outstanding than free party slots, and the extras
  simply fail.

## Notes

- Guild chat is not watched.
- Say and yell only reach ~40 yards, so they are a net for wherever you park.
- The rate limit caps invites at 6 per minute. Leave it on.
