# TASK-304: Bottom bar with many units: the READY segments push END TURN off the screen

- **Status**: ready
- **Layers**: presentation (bottom bar, ready counter)
- **Depends on**: TASK-281
- **Model**: sonnet
- **Topic**: Units
- **Tags**: units

## Goal

Found in TASK-284 (flag "Vehicle-level units" on): the default battle fields 31 Polish units, and the ready counter draws one fixed-width segment per unit. At 1280x720 the strip fills the bar's right module and `END TURN` is outside the window.

## Acceptance criteria (testable)

- [ ] With 31 and 59 units at 1280x720 the END TURN button is fully on screen and the bar keeps its width (test on the control's rects).
- [ ] The ready strip has a fixed maximum width: segments shrink, and when a segment would be under 3 px the strip is one continuous bar filled to ready / total. The `ready / total` numbers stay visible.
- [ ] Up to 10 units (flag off) the bar looks exactly as before (docs/design/hud_v3/bottom_bar_stable_slot.html).
- [ ] Screenshot with the flag on (Read).

## Playtest (for the human)

1. Flag on, default battle: END TURN is visible and clickable, and the counter falls as units act.

## Player manual

None.

## Implementation notes

- `ReadyBlocks`: up to 10 units unchanged (14 px blocks); 11-33 units share the width of ten (whole-pixel blocks of at least 3 px, 2 px apart); more units draw one bar filled to the ready share. Tests: `tests/unit/test_ready_blocks.gd` (the end-turn module keeps its width at 10 / 31 / 59 units).
- [AUTONOMOUS DECISION] No new mockup: only the width cap is new, colours and height stay as in the HUD v3 bottom bar.
