# TASK-283: Single-unit stats in the unit data (element HP, shots, damage effect, footprint)

- **Status**: done
- **Layers**: data, core (`UnitDefinition` fields)
- **Depends on**: TASK-281
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Single-unit stats), "Stat derivation rules" → "Single-unit rules"
- **Model**: sonnet
- **Topic**: Units
- **Tags**: units

## Goal

Every existing unit carries its single-unit values next to its company values, so the expansion uses real numbers instead of placeholders.

## Acceptance criteria (testable)

- [ ] `UnitDefinition` gains `element_hp`, `element_shots`, `damaged_effect` (`&"shots_halved"` / `&"move_minus_1"`), `footprint_radius_m`; company fields unchanged.
- [ ] Values per the GDD table: Abrams 4 / 2 / shots / 6; T-72B3 3 / 2 / shots / 6; Homar-K 2 / 2 / shots / 7; Uragan 2 / 2 / shots / 6; K9 and 2S19 3 / 2 / shots / 7; both squads 4 / 2 / shots / 15.
- [ ] A data test checks every unit against the HP rule (`round_half_up(0.4 × max_hp)` equals `element_hp` for the company units) and that HP is 2–4.
- [ ] The expansion (TASK-281) uses `element_hp` as the unit's HP when the flag is on.
- [ ] Unit catalog (`docs/design/units/`) lengths behind the footprints confirmed or marked (?) where unknown.

## Playtest (for the human)

None – data; visible once TASK-282 uses it (forecast, damage states).

## Player manual

None while behind the flag (TASK-296: unit stat table per vehicle / squad).

## Out of scope

- IFV units (TASK-284 … 286).

## Implementation notes

- `UnitDefinition` gained `element_hp`, `element_shots`, `damaged_effect` (consts `EFFECT_SHOTS_HALVED` / `EFFECT_MOVE_MINUS_1`), `footprint_radius_m`; the company fields are unchanged. The eight `data/units/*.tres` carry the values; `Scenario._spawn_expanded` sets `unit.hp = definition.element_hp` for vehicle-level units (flag on). Company-level battles are untouched.
- Values (GDD "Single-unit stats" table): HP = round_half_up(0.4 x max_hp), shots 2 everywhere, effect `shots_halved` for all eight (`move_minus_1` is for the IFVs, TASK-284 ... 286).

| Unit | element_hp | shots | effect | footprint r (m) |
|---|---|---|---|---|
| m1a2_sepv3 | 4 | 2 | shots_halved | 6 |
| t72b3 | 3 | 2 | shots_halved | 6 |
| homar_k | 2 | 2 | shots_halved | 7 (?) |
| bm27_uragan | 2 | 2 | shots_halved | 6 |
| k9_thunder, 2s19_msta_s | 3 | 2 | shots_halved | 7 |
| pl_mech_infantry, ru_motor_rifle | 4 | 2 | shots_halved | 15 (assumption) |

- Tests: `tests/unit/test_unit_element_stats.gd` (table, HP rule + range 2-4, company fields unchanged, expansion uses element HP while a flag-off battle keeps company HP).
- Catalog lengths behind the footprints (`docs/design/units/units/*/unit.json`): Abrams hull 7.93 / overall 9.77 m, T-72B3 6.86 / 9.53, Homar-K 11 (single source, the (?) stays), Uragan 9.3 / 9.63, K9 7.44 / 12.0, 2S19 7.15 / 12; the squads have no length (spread assumed 15 m). The radii are game-scale footprints (about half the overall length rounded), consistent with the catalog; no catalog file changed.
- [NIGHT DECISION] No catalog JSON edits: lengths are present and consistent; the Homar-K (?) and squad 15 m assumption are recorded here and in the GDD table.
- [NIGHT DECISION] `element_shots` / `damaged_effect` are data only; behaviour is TASK-282.
- [NIGHT DECISION] `unit.hp` is set after `add_unit` (not in `Unit._init`) so company-level paths are not touched; `record_starting_hp` runs later and sees it.

- Losses back (`CompanyExpansion.strength_back`) now measures a unit's HP against its `element_hp` (it used `max_hp`, which with element HP would read a full-health unit as 40 %); `test_losses_back.gd` helper sets `element_hp` too.
- [NIGHT DECISION] Expansion tests that read HP use `element_hp`; no new events/commands.
- check.sh --full (before this last fix): 4407 tests, 6 failed: 2 test_losses_back (fixed above, rerun green) and wall-clock tests in code not touched (test_building_field x2, test_building_mask, test_chunk_manager instant-layer) – load from parallel sessions.
