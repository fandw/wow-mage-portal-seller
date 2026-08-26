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
| `/mps dry` | toggle dry run; `/mps dry on` / `/mps dry off` to be explicit |
| `/mps test <text>` | run the matcher on some text, invite nobody |
| `/mps veto add <text>` | stop matching messages containing this text |
| `/mps veto del <text>` | undo the above |
| `/mps list` | print the veto list |
| `/mps cd <seconds>` | per-player invite cooldown, default 300 |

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
matches unless a veto term suppresses it, so it catches oddly worded requests
at the cost of occasional false positives.

When something misfires, run `/mps test <the message>` to see the `reason` field in the output. If the reason is `loose-subject`, a veto term will suppress it. If the reason is `buy-marker`, buy markers are checked first and win over the veto list, so you must edit `Matcher.lua` instead — the veto term won't help.

When something misfires:

1. `/mps veto add <the giveaway phrase>` — takes effect immediately, if a veto can help (reason is not `buy-marker`).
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
