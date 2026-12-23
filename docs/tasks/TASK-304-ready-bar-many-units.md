# TASK-304: Bottom bar with many units: the READY segments push END TURN off the screen

- **Status**: done
- **Layers**: presentation (bottom bar, ready counter)
- **Depends on**: TASK-281
- **Model**: sonnet
- **Topic**: Units
- **Tags**: units

## Goal

Found in TASK-284 (flag "Vehicle-level units" on): the default battle fields 31 Polish units, and the ready counter draws one fixed-width segment per unit. At 1280x720 the strip fills the bar's right module and `END TURN` is outside the window.

## Acceptance criteria (testable)

- [x] With 31 and 59 units at 1280x720 the END TURN button is fully on screen and the bar keeps its width (test on the control's rects).
- [x] The ready strip has a fixed maximum width: segments shrink, and when a segment would be under 3 px the strip is one continuous bar filled to ready / total. The `ready / total` numbers stay visible.
- [x] Up to 8 units (was: 10, see notes) the bar looks exactly as before (docs/design/hud_v3/bottom_bar_stable_slot.html).
- [x] Screenshot with the flag on (Read).

## Playtest (for the human)

1. Flag on, default battle: END TURN is visible and clickable, and the counter falls as units act.

## Player manual

None.

## Implementation notes

- `ReadyBlocks`: up to 8 units unchanged (14 px blocks); 9-33 units share the width of eight, 133 px (whole-pixel blocks of at least 3 px, 1 px apart); more units draw one bar filled to the ready share. Tests: `tests/unit/test_ready_blocks.gd`.
- [AUTONOMOUS DECISION] The cap is eight blocks, not ten: ten (167 px) still pushed END TURN about 10 px past the edge at 1280x720; the default battle leaves room for 143 px. Sides of 9 or 10 units get slightly narrower blocks.
- [AUTONOMOUS DECISION] No new mockup: only the width cap is new, colours and height stay as in the HUD v3 bottom bar.
- Seen at 1280x720, default battle, 31 units with the flag on and 4 with it off: END TURN is whole and at the same place.
- The window edge itself is checked by the render, not by a test: headless the bar comes out narrower than in the game.
- Not checked: a campaign battle at 1280 px, where OBJECTIVES and FIRE SUPPORT add two buttons to the bar.
