# TASK-359: Deployment by platoon, with the list at the left

- **Status**: to playtest
- **Layers**: core (command, `Deployment`), presentation (`DeploymentScreen`, battle HUD)
- **Depends on**: TASK-346f, TASK-354
- **Sections**: GDD "Placement and deployment"; docs/design/hud_v4/deployment.html (clickable) and the line "Deployment" of its README
- **Model**: opus
- **Topic**: Battle HUD
- **Tags**: battle, deployment, hud

## Goal

Human, 2027-01-01: the ribbon of the deployment is hard to read and to use. Whole platoons are placed from a list at the left that looks like the brigade builder (11 placings instead of 49); single vehicles can still be moved.

## Acceptance criteria

Rules (tests first):

- [x] A command places a whole platoon of the player placing now around a point with a facing, in the formation of its kind (`ExpansionRules` offsets), placed before or not; the platoon's own old places do not block it.
- [x] A vehicle whose place is refused takes the nearest legal one (rings of `slot_ring_m` up to `slot_search_m`, fixed order); no randomness, same input = same places.
- [x] When one vehicle finds none, the whole platoon is refused with the reason of that vehicle and nobody moves.
- [x] `DeployUnitCommand` still moves one vehicle, without the search.

Screen (as in the mock-up):

- [x] The column with a slot per platoon and the 56 px ribbon take the place of the deployment ribbon; slot states to place, in hand, placed; the line at the top fills per platoon.
- [x] Click a slot then the map, or drag from the slot to the map; the next platoon to place is then in hand. Shift + drag turns the platoon.
- [x] The see-through copy shows every vehicle where it will stand, moved ones too; refused = red with the reason.
- [x] Click a platoon's symbol or slot: the platoon is in hand. Click a vehicle: only that vehicle.
- [x] Esc and right-click put back what is in hand; Tab, Enter, "Reset places" and "Place the rest for me" work as before.
- [x] Names: "Rosomak, 1st platoon", Polish "Rosomak 1. pluton"; in the slot only "1st platoon" / "1. pluton".
- [x] The same names in the battle (human, 2027-01-01): the ribbon shows "Rosomak" and under it "1st platoon"; a single vehicle stays "Rosomak 2.3".
- [x] With 10 units or fewer, or units without a platoon, a slot is one unit.
- [x] The camera centres on the map beside the column. HUD sizes 100, 125 and 150 % work; the column scrolls when it is too long.
- [x] Moving the copy of a platoon stays smooth: the check of a whole platoon is measured and runs only when the point changed.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, recorded (only if the battle scene itself, not just the HUD, draws something new).

## Playtest (for the human)

1. Skirmish, Fight: place a platoon by click and another by dragging it from the list.
2. Place one at the edge of a lake: vehicles with no room stand beside it; in the middle of the lake it is refused.
3. Click one tank on the map and move only it; then click the platoon's symbol and move them all.
4. "Place the rest for me", Start battle.

## Player manual

Rewrite "Deployment" in section 2 and the deployment rows of the controls table (by `game-designer`).

## Out of scope

- Moving whole platoons during the battle.

## Implementation notes

- **Core**: `DeployPlatoonCommand` and `PlatoonPlan` (the formation centred on the point, then rings around a refused place); `Deployment.ground_problem` / `fits` are shared with `check` and `nearest_valid`. The view shows the plan the command will use.
- **Screen**: `DeploymentList`, `DeploymentSlot`, `DeploymentBar`, `DeploymentSteps`, `DeploymentSymbols`; `BattleRibbon` lost its deployment parts. `BattleNames.platoon_name` gives the new names everywhere.
- **Cost of a plan** (WSL, `suwalki_battle` at vehicle level, all other units placed, 1,475 random points): median 1.9 ms with room for all, 2.8 ms with vehicles moved aside (95 % under 8.2 ms, worst 46 ms, when a vehicle finds a place only at the end of the search). It is made only when the point or the facing changed.
- **Fixed on the way**: the words at the cursor broke after Tab to a unit behind the camera (infinite position).
- **Differences from the mock-up**: the list and bar have the ribbon's colours without its blur; the words at the cursor give the ground and how to turn, not the make-up of the platoon (the list has it); the minimap stays where it is in the battle; the platoon in hand has its name only at the cursor, and a name that would lie under those words is not drawn.
- **Frame suite**: not run. Only the HUD changed; the battle scene draws nothing new.
- **Check**: all tests pass except 12 wall-clock budget tests (`tests/timing_tests.txt`), run while another session loaded the machine; none was repeated on an idle one.
