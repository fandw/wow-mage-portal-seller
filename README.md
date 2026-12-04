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

A button sits on the minimap ring. **Left click toggles the addon**,
shift + left click opens the main window, right click opens the options
page; drag it around the ring to move it, and its position is remembered.

- **Full colour** - watching chat.
- **Red tint** - not watching, either because you switched it off or because
  this character is not eligible. Hover for which.

It sits on the minimap's edge and follows the frame's actual shape and size,
so it traces a square minimap's sides under ElvUI and similar replacements
rather than orbiting inside it.

## Options page

Esc > Options > AddOns > Mage Portal Seller, or `/mps config`, or right
click the minimap button.

- Five word-list boxes, one term per line: subject keywords, veto, buy
  markers, weak block, watched channels. A box saves when you click out of it;
  terms are lowercased and blank lines and repeats dropped. Each has a
  "Reset to defaults" button.
- A "Quick whispers" box, one sentence per line, for the main window's
  whisper menu. Capitals and punctuation are kept as typed. It starts empty
  and has no reset button.
- Minimum seller level (1-60), invite cooldown in seconds, and max invites
  per minute. An invalid number snaps back and the reason prints in chat.

## Main window

Shift + left click the minimap button, or `/mps window`. It does not open
on login. Drag the title bar to move it; the position is remembered.

One row per group member except you:

| Column | Shows |
|--------|-------|
| Name | the full name if it fits in 15 characters, otherwise the first name |
| Lvl | current level; `-` while offline |
| Request | the message that got them invited, cut at 30 characters; hover for the whole message. Blank for players you invited yourself |
| Tip | net gold traded with them (`2g 50s`); gold coloured and negative when you paid them |
| `x` | removes them from the group |

A row disappears when the member leaves or is removed.

Quick actions on a row:

- **Left click a name**: targets them, puts the square raid marker on them
  (moving it off whoever had it; needs raid leader or assistant) and opens
  a trade. Out of trade range you only get the target and the marker. If
  the target does not land on that member, no trade opens and chat says
  "could not target <name>" (the square then lands on whatever you had
  targeted).
- **Right click a name**: the game's usual player menu. Entries the game
  protects, such as Set Focus, may answer "interface action failed" because
  an addon opened the menu.
- **Right click a request**: a menu of your quick whispers; pick one to
  whisper it to that member. Write them in the "Quick whispers" box on the
  options page.

While you are in combat the game freezes the window, because the name
cells are secure buttons: rows stop updating until combat ends, and
closing, dragging or opening it prints "not during combat".

**Raid only for now.** Party rosters have not been verified on Forever, so
in a party the table shows a notice instead of rows, and trades are not
recorded. Convert the group to a raid before selling.

Under the table:

- **Gold earned**: net gold from completed trades with group members this
  session. A member who leaves takes their row but not their tip. The
  refresh icon after it resets the session.
- **Session**: session time since the last reset (`h:mm:ss`) and gold per
  hour. Gold per hour shows `-` until the session clock reaches one minute,
  whatever has been earned by then, so one early tip does not show as an
  absurd rate.
- **Pause / Resume**: one button that stops or restarts the session clock.
  A new session starts paused, and logging out pauses it; press Resume
  when you start selling. A `/reload` keeps it running if it was. Trades
  are still recorded while paused.

The session, and each row's request and tip, are saved per character: they
survive `/reload` and logging out. Only the refresh icon ends a session; it
clears the numbers but leaves the clock paused or running as it was.

`>>` in the title bar opens the loose match window, attached to the right
of the main window. It lists lines with a portal word but no buy phrase,
one per player, newest first, at most 50, and each line drops off a
minute after it was said (a repeat lists the player again). **Invite**
invites that player (even in dry run, and skipping the invite throttles, since it is your
click) and their message carries over to the main window once they join.

## Commands

| Command | Effect |
|---------|--------|
| `/mps` | status: enabled, dry run, cooldown, rate limit, sources |
| `/mps on` / `/mps off` | master toggle |
| `/mps dry` | toggle dry run; `/mps dry on` / `/mps dry off` to be explicit |
| `/mps test <text>` | run the matcher on some text, invite nobody |
| `/mps veto add <text>` | block messages containing this text, even with a buy phrase |
| `/mps veto del <text>` | undo the above |
| `/mps weak add <text>` | block messages containing this text unless they carry a buy phrase |
| `/mps weak del <text>` | undo the above |
| `/mps list` | print the veto and weak block lists |
| `/mps cd <seconds>` | per-player invite cooldown, default 300 |
| `/mps config` | open the options page |
| `/mps window` | open the main window |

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
plays a raid warning sound and their `x` in the main window turns green.
Hover it to see their zone. Clicking a green `x` whispers them "sorry, wrong
city" and removes them; a normal `x` removes without a whisper. The game
does not let an addon remove anyone without a click, so this cannot be
automatic. Players you invite yourself are never checked.

The check happens once, as soon as the game reports their zone after they
join: a buyer who joins from elsewhere and then flies over is still reported.

## First session

The addon ships live: a buy-phrase match sends the invite immediately, and
a loose match goes to the loose match window for you to judge. The first evening is where you find out which lines in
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

Each line goes through these checks in order; the first decisive one wins:

1. **Subject keywords** — a whole-word `portal`/`port`/... must appear, or
   the line is ignored.
2. **Veto** — blocks the line outright, buy phrase or not. Ships empty; put
   things like the city you do not sell from (`from uc`) here.
3. **Buy markers** — an explicit buy phrase invites.
4. **Weak block** — blocks lines that got this far without a buy phrase.
   `anyone selling port` still invites, because its buy phrase is checked
   before weak block's `sell`.
5. **Buy markers with extra words** — a buy phrase with up to two extra
   words before its last word invites: `lf port` also catches `lf uc port`
   and `lf a uc port`. This runs after weak block, so `lf dark portal`
   stays blocked.
6. **Loose match** — anything left goes to the loose match window, never
   invited automatically.

Whispers, the General channel and yell skip steps 3 to 6: any line with a
portal word is invited unless a veto term blocks it (`reason` is
`subject`). In General and yell, lines from mages are skipped too, since a
portal word from a mage is usually a competing advert. A sender whose class
the client has not cached yet counts as not a mage. `/mps test` always runs
the full checks above.

Start every fix the same way: `/mps test <the misfiring message>`. The
`reason` field in the output tells you which tier claimed it, and the tiers
are fixed in different places.

| `reason` | What claimed it | Where the fix lives |
|----------|-----------------|---------------------|
| `buy-marker` | an explicit buy phrase, beats weak block | `/mps veto add`, or narrow the phrase in "Buy markers" |
| `buy-marker-gap` | a buy phrase with extra words inside it | `/mps weak add` or `/mps veto add`, or narrow the phrase in "Buy markers" |
| `loose-subject` | a bare portal word, nothing else (loose match window only) | `/mps weak add` to silence it |
| `veto:<term>` | a veto term blocked it | `/mps veto del` |
| `weak-block:<term>` | a weak block term blocked it | `/mps weak del` |

A `buy-marker` misfire cannot be fixed with `/mps weak add`: buy markers
are checked before weak block. Use `/mps veto add`, or narrow the offending
phrase in the "Buy markers" box on the options page (`/mps config`).

Every word list is yours once the addon has loaded: edits on the options
page survive `/reload`, and a later change to `Matcher.defaultLists` does
**not** reach your saved lists until you press that list's "Reset to
defaults" button.

The loop:

1. Add the line to `tests/matcher_test.lua` with the verdict you want.
2. Run `luajit tests/matcher_test.lua` and watch it fail.
3. Fix it — `/mps weak add` for a `loose-subject` line, `/mps veto add` or
   a narrower phrase in the options page's "Buy markers" box for a
   `buy-marker` hit. If you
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

- **Competing mages' adverts land in the loose match window.** A verb-less advert — `Portals
  to Undercity 3g pst`, `mage ports 4g pst`, `portals 5g pst` — matches at
  `loose-subject`, because nothing in it distinguishes a seller from a
  buyer except the missing verb. Loose matches are only listed, never
  invited automatically. `/mps weak add` to silence them; nothing is shipped for it,
  because strings like `g pst` appear in genuine buyer lines too.
- **Your old veto list became Weak block.** Saved settings from before the
  Veto/Weak block split are moved over once on load, so anything you had
  added (for example `from uc`) is now in Weak block. Move it to Veto with
  `/mps weak del <text>` and `/mps veto add <text>`.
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
