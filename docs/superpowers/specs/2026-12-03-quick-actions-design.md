# Quick actions on the member table: design

Status: agreed in conversation, 2026-12-03.

## Why

While selling, the seller wants to act on a buyer straight from the main
window's member table instead of finding the character in the world or
typing: target and trade them, reach the usual player menu, and whisper
stock sentences.

## What

| Where | Click | Does |
|-------|-------|------|
| Name cell | left | targets the player, marks them with the square raid marker, then opens a trade with them |
| Name cell | right | the game's player menu for that member |
| Request cell | right | a menu titled "Whisper <name>" with one entry per quick whisper sentence; clicking one whispers it |

- The cells still look like a table: the name cell is a template-less
  (invisible) secure button showing the same plain text, with only a faint
  hover highlight. The `x` stays the only visible button in a row.
- The request cell menu works on blank rows too (players invited by hand).
  With no sentences it shows a single line pointing to `/mps config`.
- A sixth options box, "Quick whispers": one sentence per line, trimmed,
  blank lines and exact repeats dropped, capitals and punctuation kept. It
  ships empty and has no "Reset to defaults" button (it would only wipe the
  list). Saved in `MagePortalSellerDB.quickWhispers` like the other lists, so
  it survives logout, `/reload` and addon updates.

## How (decided)

- Everything goes by the name shown in the row, never a raid slot, since
  slots shift as people join and leave:
  - Left click: secure macro `/target <full name>` (verified in game with a
    two-word name), then `InitiateTrade("target")` in the same click
    (`InitiateTrade` verified to open a trade from a click-time call). Out of
    trade range the game shows its own error and only the target happens.
  - The square marker: a second macro line, `/tm !6` ("!" sets without
    toggling, so a second click keeps it; verified in game). The game moves
    the square off the previous holder. Needs raid leader or assistant.
    `SetRaidTarget("target", 6)` from addon code was tried first and does
    nothing on Forever.
  - Right click: at click time the addon looks up the member's current raid
    slot by name and calls `UnitPopup_OpenMenu` (verified to exist). Entries
    the game protects (Set Focus, possibly others) may report "interface
    action failed" because an addon opened the menu.
  - The whisper menu uses `MenuUtil.CreateContextMenu` (verified to exist).
- Combat: the secure name buttons freeze the main window while in combat.
  The table defers its redraw to `PLAYER_REGEN_ENABLED` (gold and timer text
  still update); closing, dragging and shift-click opening print "not during
  combat" instead of failing. Each row keeps acting on the name it shows.

## Approaches considered

- Secure `target` action on the raid slot (`unit` attribute): rejected, a
  slot shift during combat would target the wrong player.
- Trade only, no target (plain button, no combat freeze): rejected, the
  seller wants the target.
- Secure `togglemenu` for the right click: rejected for now, it needs a
  `unit` attribute, i.e. the raid slot again.

## Not in scope

Placeholders such as `{name}` in sentences; quick actions in the loose match
window; party support (rows only exist in a raid).

## Left to the builder

Hover highlight texture; the exact text of the empty-list hint.
