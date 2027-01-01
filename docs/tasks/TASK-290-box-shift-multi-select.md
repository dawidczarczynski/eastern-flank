# TASK-290: Drag-box and shift-click multi-select in the battle view

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-289, TASK-210
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Control), "Unit orders" → "Command points per platoon"
- **Model**: sonnet
- **Topic**: Tactical rules
- **Tags**: units, continuous-space

> **Human, 2027-01-01**: choosing by platoon, Shift + click on vehicles and the symbol per platoon (the "decide later" of the markers) move to [TASK-361](TASK-361-battle-ribbon-by-platoon.md). Left here: only the drag box, if it is still wanted after that.

## Goal

The player selects several units at once and gives them one order.

## Acceptance criteria (testable)

- [x] Shift + drag with the left button (> 6 px; night decision) draws a box; on release every own living unit whose ground point projects inside it is selected; shift-click adds / removes one unit; a plain click selects one.
- [x] (in TASK-361, with the left button) Right-click on ground with a selection issues `move_group`, on an enemy `attack_group` (TASK-289); rejections show the existing toast.
- [x] The selection shows the units' rings and a count; the C2 cost of the next order ("costs 2 C2") when points are limited.
- [x] View-only: the selection lives in the view, never in the state; tests on the selection helper (box → ids, shift toggle).
- [x] (night decision, no proposal) Look follows the HUD mockups (`docs/design/`); no mockup for the box → `/design-ui` first.
- [x] (decided in TASK-361: one symbol per platoon) This task owns the zoomed-out marker decision (human 2026-12-22: "decide later"): offer the human one marker per platoon vs every unit's marker (`/design-ui` variants), record the answer in GDD "Open questions" → Realistic scale point 7, build only the chosen variant.

## Playtest (for the human)

1. Battle with platoons: Shift + drag a box over vehicles of two platoons – both tiles light up; Shift + click adds or takes out one vehicle.
2. Click open ground: they drive there keeping their layout; click an enemy: every one in range fires.
3. A drag without Shift still moves the map.

## Player manual

TASK-296 writes: drag-box / shift-click selection, group move and attack.

## Out of scope

- Ctrl groups, platoon hotkeys.

## Implementation notes

- `BattleSelectBox` draws the box and reports its corners; `BattleSelectBox.inside` picks by the projected ground points; `BattleSelection.gather` takes units of any platoons (`is_mixed`, `keys`, `whole_keys`). Input uses the camera rig's Shift + left tool, like turning in the deployment.
- The preview plan of a whole brigade (59 vehicles) takes about 0.4 s on the worker.
- Screenshots: `box:` shots, by real mouse events.

[NIGHT DECISION]:

- Shift + left drag: a plain left drag moves the map, as everywhere in the game.
- The box may take several platoons (inside one platoon Shift + click is enough, so this is where it helps). The ribbon then lights all their tiles and says "Platoons chosen: 3 / Vehicles: 10"; Esc goes to nothing. The ribbon itself still chooses only whole single platoons.
- No mock-up for the box: fill CHOSEN at 16 %, edge ICE, the look of a chosen tile. No new tokens.
- HUD and input only, so no frame suite.
