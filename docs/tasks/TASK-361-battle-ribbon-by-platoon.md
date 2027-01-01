# TASK-361: Battle ribbon with all platoons as tiles, orders to platoons

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-289, TASK-346d
- **Sections**: docs/design/hud_v4/battle_ribbon.html (playable, variant A) and the lines "Battle ribbon" and "Choosing units in the battle" of its README; GDD "Command points per platoon"
- **Model**: opus
- **Topic**: Battle HUD
- **Tags**: battle, hud, units

## Goal

Human, 2027-01-01: with many platoons the ribbon is chaos. It shows the whole brigade at once and leads through the turn; an order goes to a platoon, or to single vehicles picked on the map.

## Acceptance criteria

- [x] Every platoon has a tile that keeps its place, grouped by type; marks per vehicle (can act, has acted, damaged, lost) and a crosshair when a unit of it can fire now. No scrolling with 11 platoons at 100, 125 and 150 %.
- [x] The ribbon chooses whole platoons only. On the map a click on a vehicle chooses it alone, Shift + click adds or removes one of the same platoon, a click on the platoon's symbol or tile takes all; Esc or right-click goes back to the platoon, then to nothing.
- [x] The chosen platoon stands at the left in a fixed place; choosing another moves nothing else.
- [x] Move: copies show where each vehicle will stand, with how many stop on the way or stand aside; the click issues `move_group`. The preview uses the plan of the command.
- [x] Fire: pointing at an enemy shows who will fire and why the others do not; the click issues `attack_group`.
- [x] Next (Tab) takes the next platoon that can act, first those that can fire, and moves the camera there; Leave (Space) takes one out of the queue for this turn (view only). Next is the main button until nobody can act, then End turn; Enter always ends the turn.
- [x] One symbol per platoon instead of one per vehicle, at every zoom, enemy platoons too (only known units count).
- [x] With 10 units or fewer, or units without a platoon, a tile is one unit and its marks are its strength.
- [x] With command points the cost of the order stands in the preview when it is more than one.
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

- Logic of the view in pure classes: `BattleGroups` (platoons or single units of a side), `BattleReadiness` (who can act / fire, cached per `GameState.revision`), `BattleSelection` (platoon, picked vehicles, left platoons, the queue of Next), `BattleRibbonModel`, `GroupOrderModel` (words of the preview). Views: `PlatoonTile`, `BattleRibbonTiles`, `BattleRibbonChosen`, `BattleRibbon`, `PlatoonSymbols`.
- The preview of a move uses the command's own `GroupMovePlan`. A plan takes 20–50 ms (up to 230 ms on a loaded machine), too long for a frame, so `GroupPlanJob` makes it on a worker over `GameState.movement_copy()`.
- Screenshot states: `platoon:<unit>[;move;… | ;fire;… | ;pick | ;done]` (docs/TOOLS.md).
- Screenshots checked at 100 % (1280x720, equal to 1920x1080 at 150 %) and at 150 % in Polish (1280x720, the extreme case): all 13 tiles fit without scrolling.

[NIGHT DECISION] taken without the human, please look at them in the playtest:

- One picked vehicle keeps the fire card and its second click (TASK-346e); a platoon moves and fires with one click. The order arc (dig in, smoke, ambush…) is only for one vehicle.
- The copies of a move are ground circles with dashed ways, not see-through models (up to 6 models more per frame, and the circles show the ground each vehicle takes). Platoons get no "seen by" line.
- The reach drawn for a platoon is that of the vehicle nearest its middle.
- A click on an enemy platoon's symbol aims at the vehicle most of the chosen can hit, then the nearest.
- A click on the minimap takes the whole platoon.
- A side counts its lost units when deciding "10 or fewer", so the ribbon never changes its kind in the middle of a battle.
- Space skips the moves while units move (TASK-362), otherwise it is Leave. Enter still fires an aimed single vehicle first, otherwise it ends the turn.
- Words avoid plurals ("Still to act: 13"); key hints are in the tooltips of Next and End turn. On a narrow ribbon the key hint of Leave goes away and the crosshair stands under the number.

Checks: `tools/check.sh` green (5496 tests, 0 failed).

Frame suite (RX 580, 1920x1080), two runs: averages within -0.34 … +0.24 ms of the last row, draws -2 … +1 %, no new compiles; **the gate does not exit 0** because of single worst frames (hitch), so its criterion is left open and no row was recorded (that would hide the hitch in the baseline):

| View | Recorded (f0785053) | TASK-361, run 1 / 2 | Parent 65a0fad5 |
|---|---|---|---|
| rural_700 hitch | 12.6 ms | 19.3 / 18.8 | 19.2 |
| scene_estate_700 hitch | 15.0 ms | 15.1 / 21.5 | 22.6 |
| scene_estate_street hitch | 15.5 ms | 18.3 / 18.7 | not flagged |
| rural_1500 hitch | 14.1 ms | 14.6 / 18.6 | 14.4 |

The first two are on the parent as well. The last two were flagged only in run 2, all under 19 ms: taken as noise, not proven. To be looked at in TASK-294.
