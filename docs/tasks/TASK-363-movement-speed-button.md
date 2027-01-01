# TASK-363: Button for the movement speed in the battle HUD

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-362
- **Sections**: docs/design/hud_v4/battle_tempo.html (variant C)
- **Model**: opus
- **Topic**: Battle HUD
- **Tags**: battle, hud

## Goal

Human, 2027-01-01: a button for the speed ×1 / ×4 / ×16 of moving units (the keys T and Space exist since TASK-362). The human chose variant C: only while units move, under the time line.

## Acceptance criteria

- [x] The row stands under the time line while units move, in both turns, with their number; otherwise it is not there.
- [x] ×1, ×4, ×16 and Skip work on units on their way; the choice is stored. T and Space do the same.
- [x] T with nothing moving says the new speed in a message.

## Playtest (for the human)

1. Move a unit: the row appears under the time line. Click ×4, ×16 and Skip; it goes away when the unit stands.
2. Move two units: the number is 2. Press T: the lit speed changes.
3. End the turn: the row shows the enemy's units on their way.

## Player manual

Controls table and "Enemy turn".

## Implementation notes

- `MovementTempoRow` (drawn like `MinimapZoomRow`) in the notices of `BattleHud`; `BattleController` tells it the number and speed whenever a move starts or ends.
- Deviation from the mock-up: "On the way: 3" instead of "3 units on their way", which needs no plural forms (Polish has three).
