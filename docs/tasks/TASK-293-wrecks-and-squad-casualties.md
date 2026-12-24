# TASK-293: Wrecks per vehicle and squad losses

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-281, TASK-282 (soft: TASK-065)
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Damage states), "Visual direction"
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: units, battle-look

## Goal

Every destroyed vehicle leaves its wreck where it stood, a squad shows its losses (lost soldiers vanish, a dead squad leaves nothing behind), and a damaged unit looks damaged.

## Acceptance criteria (testable)

- [ ] `unit_died` of a vehicle → a wreck at its position (TASK-065 look, one per vehicle); of a squad → nothing stays on the map (no figures, no wreck; review 2026-12-24).
- [ ] A squad shows soldiers in proportion to HP (4 HP → full squad, 1 HP → a quarter, at least 1 figure).
- [ ] A damaged vehicle (HP ≤ half) smokes lightly (no rule effect).
- [ ] Wrecks have no rule effect (test: line of sight and moves unchanged).
- [ ] Draws: a wreck within the wreck budget of the stress view (TASK-230).

## Playtest (for the human)

1. Flag on: destroy a T-72B3 – its wreck stays; destroy a squad – it fades away and nothing stays on the ground; hit an Abrams twice – it smokes.

## Player manual

None while behind the flag (TASK-296: wrecks and damaged look).

## Out of scope

- Frame suite gate (TASK-294).

## Implementation notes

**What changed (presentation only, all behind `GameState.vehicle_level`; flag off = the company-level look exactly as before, `UnitView.condition` stays null).**
- `CasualtyPlan` (pure, `tests/unit/test_casualty_plan.gd`, 11 tests): `figures(hp, element_hp)` = round-half-up share of the 5-soldier squad, at least 1 while alive (4 of 4 HP: 5, 3: 4, 2: 3, 1: 1, 0: 0); `fallen_slots` (highest slot first, so the first rifleman and the AT gunner stay longest); `shows_losses` (squads only), `smokes` (vehicle, `VehicleCombat.is_damaged_at`, alive).
- `UnitCondition` (owned by `UnitView.condition`, set by `BattleController._create_unit_view` when `state.vehicle_level`): a squad hides `Soldier<slot>` pivots (`ModelMerge.sync`, so the merged model stays one draw) and lays each fallen soldier down on the `CasualtyField` from the moment of the hit (`play_hit` / `set_shown_hp`); at death the rest of the squad falls and there is no wreck. A vehicle at or below half its element HP gets a `DamageSmoke`. The HP label counts against `element_hp` in this mode (4 / 4 instead of 4 / 10).
- `CasualtyField` (child of `WreckField`): all fallen soldiers are one MultiMesh (one draw, capacity 96, oldest overwritten), lying 1.8 m capsules tinted by owner; no collision, never read by the state.
- Vehicle death uses the existing TASK-065 path unchanged (`WreckPlan.leaves_wreck`, one `WreckView` per vehicle where it stood, smoke / burnt ground from TASK-137 sizes). Wrecks and figures are view-only: `test_tank_wreck_and_figures_change_no_game_state` compares the whole `GameState.snapshot()` before / after, so line of sight and moves cannot change.
- `DamageSmoke` is a `SmokeSource` (new base class of `WreckView`, `WreckSmokePool` now talks to `SmokeSource`): it uses only the pool's cheap billboard column (3 puffs of the shared MultiMesh, 0.6 x puff size, 0.2 x height, 0.8 x opacity), never a pooled particle emitter, so it costs no extra draw beyond the existing column MultiMesh and no GPUParticles.
- Screenshot hook `SCREENSHOT_HURT=<unit id>:<hp>,...` (`BattleController.debug_hurt`, TOOLS.md) shows the look view-only in the arena.
- Tests: `tests/unit/test_casualties_view.gd` (12): soldiers per HP and lying figures, a hurt squad at start, squad death (rest lies down, no wreck), flag off untouched, damaged vehicle smoke on / off, label denominator, state snapshot unchanged by wreck + figures, field capacity, pool registration, no emitter for damage smoke.

**Wreck budget.** The stress view already carries 40 wrecks with smoke (TASK-230/233); this task adds no per-wreck cost (a vehicle-level wreck is the same `WreckView`). The extra layers are one MultiMesh of figures (1 draw) and billboard puffs of damaged vehicles that share the wrecks' column MultiMesh (capacity `wreck_billboards_max`); the flag is off in the suite, so the rows below are unchanged.

**Frame suite** (`tools/perf.sh --suite --compare`, exit 0, RX 580, 1920x1061 HIGH; flag off): start 9.36, overview 8.19, mid 12.35, shore 11.52, in_forest 12.82 (+0.20), crop_field 12.18, village 11.39, first_fight 12.74, stress 15.13 (+0.01), town 9.60 (+0.10); draws unchanged, 0 compiles. Recorded in docs/perf/history.csv. Not measured: a flagged battle (the expanded army frame gate is TASK-294).

**Screenshots** (arena, flag look forced by `SCREENSHOT_HURT`): `.screenshots/c293k.png` (squad at 1 of 4 HP: one soldier stands, fallen ones lie nearby), `.screenshots/c293i.png` (2 of 4 HP: three soldiers; the fallen hide in the grass), `.screenshots/c293h.png` (Abrams at 2 of 4 HP: thin grey column above it). A vehicle wreck in the arena was not photographed (the existing TASK-065 path, unchanged).

[NIGHT DECISION] Soldiers per HP use round-half-up of hp / element_hp x 5 with a floor of 1 (4 HP: 5, 3: 4, 2: 3, 1: 1) so "a quarter" at 1 HP is one soldier.
[NIGHT DECISION] The soldiers that fall are the highest slots first; slot 0 (rifleman) and slot 1 (AT gunner) survive longest.
[NIGHT DECISION] Fallen soldiers are plain lying capsules in one MultiMesh (khaki tinted by owner) rather than posed soldier models: a posed corpse would need the unit-modeler's soldier rig and a draw per figure. It reads as a body from the default camera but is crude close up; a posed prone soldier belongs to the unit-modeler.
[NIGHT DECISION] Figures stay for the rest of the battle (cap 96, oldest overwritten) and do not hide when a unit walks over them (unlike a wreck, which hides under a unit ending its move).
[NIGHT DECISION] A damaged vehicle's smoke is billboard-column only (no pooled emitter, so the 8 particle emitters stay for wrecks) and goes out when the vehicle dies (the wreck's own smoke takes over).
[NIGHT DECISION] The label of a flagged unit counts against `element_hp` (4 / 4) – the squad / vehicle HP of the vehicle-level rules – instead of the company `max_hp`.
[NIGHT DECISION] No MANUAL.md change (behind the flag; TASK-296).
[NIGHT DECISION] `tools/check.sh`: 4498 tests, 0 failed; the run ends with "script errors in the log" from `RoadJunctionSites._packed_of` / `_arm` (`src/presentation/road_junction_sites.gd`, untouched code, test_road_junction_sites) – not from this task. README screenshot not refreshed: the default battle view is unchanged with the flag off.

**Playtest (human).**
1. Start `tools/run.sh --debug`, main menu DEVTOOLS page, light **Vehicle-level units**, start the Suwalki battle (or an operation contact battle) – the army is now vehicles and squads.
2. Fire at a squad until it drops: each lost HP removes soldiers (4 HP: 5 soldiers, 1 HP: 1) and the fallen lie where they stood; kill the squad: the rest lie down, no wreck, no smoke.
3. Hit an Abrams twice (4 element HP, half = 2): a thin grey column rises from it; a T-72B3 (3 HP) smokes at 1 HP. Destroy one: the burning wreck of that single vehicle stays on its tile (TASK-065 look), the light smoke is replaced by the wreck smoke.
4. With the switch off nothing of this appears (company models never lose soldiers, no damage smoke).
5. Dev check without a battle: `SCREENSHOT_SCENE=arena SCREENSHOT_ARENA=0:pl_mech_infantry:5:5 SCREENSHOT_HURT=1:1 SCREENSHOT_CAMERA=1,20,0.1 SCREENSHOT_MIN_DISTANCE=0.05 tools/screenshot.sh .screenshots/x.png`.


Closed as done 2026-12-23 on the human's instruction (autonomous run; the human reviews everything later – playtest steps above).

**Review fix 2026-12-24.** The human's review: "Po zniszczeniu drużyny jej figurki leżą na ziemi – tylko pojazdy zostają na mapie, jeśli są zniszczone" (after a squad is destroyed its figures lie on the ground; only destroyed vehicles should stay on the map). Removed `CasualtyField` (the lying capsules) from `WreckField`; `UnitCondition` now only hides the lost `Soldier<slot>` pivots (no `drop`), and a dead squad fades away with its view like a company-level unit (no figures, no wreck). Vehicle wrecks and damage smoke are unchanged. Tests (`test_casualties_view.gd`): a hit hides soldiers and adds no node under the wreck field; a squad death adds no node and no wreck. GDD "Damage states" updated. The night decisions about fallen-soldier figures above are void. Back to `to playtest`.

**Playtest (review fix).** As step 2 above, with the vehicle-level switch on: each lost HP removes soldiers from the squad and nothing lies where they stood; a destroyed squad darkens, shrinks away and leaves nothing on the ground. A destroyed vehicle still leaves its burning wreck.
