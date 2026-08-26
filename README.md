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
