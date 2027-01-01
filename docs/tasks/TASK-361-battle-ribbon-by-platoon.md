# TASK-361: Battle ribbon with all platoons as tiles, orders to platoons

- **Status**: ready
- **Layers**: presentation
- **Depends on**: TASK-289, TASK-346d
- **Sections**: docs/design/hud_v4/battle_ribbon.html (playable, variant A) and the lines "Battle ribbon" and "Choosing units in the battle" of its README; GDD "Command points per platoon"
- **Model**: opus
- **Topic**: Battle HUD
- **Tags**: battle, hud, units

## Goal

Human, 2027-01-01: with many platoons the ribbon is chaos. It shows the whole brigade at once and leads through the turn; an order goes to a platoon, or to single vehicles picked on the map.

## Acceptance criteria

- [ ] Every platoon has a tile that keeps its place, grouped by type; marks per vehicle (can act, has acted, damaged, lost) and a crosshair when a unit of it can fire now. No scrolling with 11 platoons at 100, 125 and 150 %.
- [ ] The ribbon chooses whole platoons only. On the map a click on a vehicle chooses it alone, Shift + click adds or removes one of the same platoon, a click on the platoon's symbol or tile takes all; Esc or right-click goes back to the platoon, then to nothing.
- [ ] The chosen platoon stands at the left in a fixed place; choosing another moves nothing else.
- [ ] Move: copies show where each vehicle will stand, with how many stop on the way or stand aside; the click issues `move_group`. The preview uses the plan of the command.
- [ ] Fire: pointing at an enemy shows who will fire and why the others do not; the click issues `attack_group`.
- [ ] Next (Tab) takes the next platoon that can act, first those that can fire, and moves the camera there; Leave (Space) takes one out of the queue for this turn (view only). Next is the main button until nobody can act, then End turn; Enter always ends the turn.
- [ ] One symbol per platoon instead of one per vehicle, at every zoom, enemy platoons too (only known units count).
- [ ] With 10 units or fewer, or units without a platoon, a tile is one unit and its marks are its strength.
- [ ] With command points the cost of the order stands in the preview when it is more than one.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, recorded.

## Playtest (for the human)

1. Skirmish with a full brigade: Tab through the platoons, move each with one click, fire with one.
2. Click one tank on the map and move only it; Esc, then move the rest.
3. Leave the howitzers (Space) and end the turn when End turn lights up.

## Player manual

Rewrite "Unit ribbon", the selection rows of the controls table and "Unit symbols" (by `game-designer`).

## Out of scope

- Drag-box selection (TASK-290), formation changes, routes as a column.

## Implementation notes

_Filled in by the agent when done._
