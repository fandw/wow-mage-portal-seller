# Mage Portal Seller

Watches chat for players asking to buy a mage portal and invites them
automatically. Built for WoW Forever 1.60.1 (interface 16001).

## Install

This repository's directory is named `mage-portal-seller`, which is not a
name the client will accept. Copy the repository *contents* into a folder
named exactly `MagePortalSeller`:

```
World of Warcraft/_forever_/Interface/AddOns/MagePortalSeller/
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

A button sits on the minimap ring. **Left click toggles the addon**, right
click opens the options page; drag it around the ring to move it, and its
position is remembered.

- **Full colour** - watching chat.
- **Red tint** - not watching, either because you switched it off or because
  this character is not eligible. Hover for which.

It sits on the minimap's edge and follows the frame's actual shape and size,
so it traces a square minimap's sides under ElvUI and similar replacements
rather than orbiting inside it.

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
| `/mps config` | open the options page |

## Who it runs on

The addon only invites on a mage of at least `minimumSellerLevel`, which
defaults to 60. On any other character it stays quiet, and the minimap button
is red with the reason in its tooltip.

This is a separate check from the on/off toggle, so switching it on on your
main and then playing an alt does not lose the setting. `/mps` reports both.

Level 60 is a proxy for "my main", not a real requirement - mages learn Portal:
Stormwind around level 40, so a lower character can genuinely sell. Lower
`minimumSellerLevel` in `MagePortalSellerDB.lua` if you want that.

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
| `buy-marker` | an explicit buy phrase, beats the veto list | options page, "Buy markers" |
| `veto:<term>` | a veto term suppressed it (false negative) | `/mps veto del` |

A `buy-marker` misfire cannot be fixed with `/mps veto add`. Buy markers are
checked first and return before the veto list is read, so the veto term you
add will never be consulted. Narrow the offending phrase in the "Buy markers"
box on the options page (`/mps config`) instead.

Every word list is yours once the addon has loaded: edits on the options
page survive `/reload`, and a later change to `Matcher.defaultLists` does
**not** reach your saved lists until you press that list's "Reset to
defaults" button.

The loop:

1. Add the line to `tests/matcher_test.lua` with the verdict you want.
2. Run `luajit tests/matcher_test.lua` and watch it fail.
3. Fix it — `/mps veto add` for a `loose-subject` hit, or narrow the phrase
   in the options page's "Buy markers" box for a `buy-marker` hit. If you
   want the fix in a fresh install too, also put it in
   `Matcher.defaultLists`.
4. Run the tests again and watch them pass.
5. If you edited `Matcher.lua`, `/reload` and press the matching list's
   "Reset to defaults" button.

Step 1 is what stops the same mistake coming back, and it is the step people
skip.

## Tests

```bash
for t in tests/*_test.lua; do luajit $t; done
```

These run the matcher against a corpus of real chat lines, check how
shipped defaults reach your saved variables and how the options page parses
what you type, and check the group, zone and minimap placement rules, all
without the game. Each exits non-zero on any mismatch.

## Known behaviour

Not bugs, but not obvious either.

- **Competing mages get invited.** A verb-less advert — `Portals to
  Undercity 3g pst`, `mage ports 4g pst`, `portals 5g pst` — matches at
  `loose-subject`, because nothing in it distinguishes a seller from a
  buyer except the missing verb. This is the price of loose matching.
  `/mps veto add` to taste; nothing is shipped for it, because strings like
  `g pst` appear in genuine buyer lines too.
- **Both throttles reset on `/reload`.** They are in-memory only, so a
  reload gives everyone a clean cooldown and empties the per-minute window.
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
