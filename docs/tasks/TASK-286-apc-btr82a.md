# TASK-286: IFV unit: BTR-82A (data, catalog entry, procedural model)

- **Status**: done
- **Layers**: data, presentation (model), docs (unit catalog)
- **Depends on**: TASK-283 (soft: TASK-284 – class `ifv` first)
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Single-unit stats, TO&E), "Stat derivation rules" → "Single-unit rules" (IFV derivation)
- **Model**: sonnet
- **Topic**: Units
- **Tags**: units

## Goal

The Russian motor rifle squads get their BTR-82A as a separate battle unit.

## Acceptance criteria (testable)

- [x] Catalog entry `btr_82a` (8×8, 16.0 t, 30 mm 2A72, no ATGM, 7.58 m, crew 3 + 7).
- [x] `data/units/btr_82a.tres`: class `ifv`, wheeled, element HP 2, move 4, attack 5, defense 2, 1500 / 3000 m, shots 2, `move_minus_1`, footprint 5 m; short name `BTR`.
- [x] Russian motor rifle TO&E pairs each squad with a BTR-82A (+ command BTR at k = 1); expansion test: default battle Russia 24 motor rifle units = 12 squads + 12 BTR-82A.
- [x] Procedural model `src/presentation/models/btr_82a.gd` via `/model-unit`; contract test passes (≤ 8 draws, `wheels`).
- [x] Losses back of an expanded motor-rifle company counts the APCs (end-to-end test with real APCs data matches the GDD worked examples, "Losses back"; until now TASK-281 counts only the fielded squads).

## Playtest (for the human)

1. Flag on, Suwałki battle: every Russian squad has a BTR-82A next to it; the model reads as a boat-shaped 8×8 with a small turret.

## Player manual

None while behind the flag (TASK-296: BTR-82A stats).

## Out of scope

- Mount / dismount.

## Implementation notes

### Data / core part

- `data/units/btr_82a.tres`: class `ifv`, the same numbers as the Rosomak (GDD "IFV derivation"); `max_hp` = element HP 2, never a company type, footprint 5 m (catalog hull 7.58 m -> ceil(3.79 + 1) = 5), short name `BTR`.
- Russia's roster lists it (not its `default_force`), so `CompanyExpansion.fieldable()` fields the pairs and the command BTR of `data/toe/ru_motor_rifle.tres`. Default (Suwałki) battle with the flag: Russia 29 units = 4 x (3 squads + 3 BTR-82A) + 3 T-72B3 + 2 Uragan; contact battle Russia 58. Flag off: unchanged (10 units).
- Losses back needed no code change. End-to-end tests use the GDD's 5-pair examples (a)–(e) and "entering at 5" on a Russian company (cap 50 gives it 5 pairs), plus the default battle's 3 pairs.
- Blind fire, motion effects, tyre marks and the empty class-order slot work through class `ifv` + `mobility` (TASK-284); no code change.
- `fieldable()`: only its comment, warning text and the ARCHITECTURE.md line changed (a part is skipped when the faction's roster lacks the unit).
- Tests: new `tests/unit/test_ifv_btr_82a.gd`; updated `test_unit_definitions`, `test_unit_element_stats`, `test_factions`, `test_lt_by_factions`, `test_losses_back` (17 -> 29, 40 -> 58), `test_company_expansion` (carriers missing from a roster are checked with Lithuania / Belarus).
- [AUTONOMOUS DECISION] Unit id `btr_82a` everywhere (the catalog folder id; unit id, model file and catalog id must match): TO&E, tests, GDD table and this task's criteria changed from `btr82a`. Done tasks (TASK-281) keep the old text.
- [AUTONOMOUS DECISION] Belarus keeps its roster without the BTR-82A (catalog operators = russia), like Lithuania without the Rosomak; its motor rifle company fields squads only.
- [AUTONOMOUS DECISION] Sounds as for the Rosomak (`tank_cannon`, `diesel_light`, `wheels`). No CSV row for `BTR`: designations fall through untranslated.
- [AUTONOMOUS DECISION] Catalog class `apc` (the real vehicle), game class `ifv` (GDD): the consistency test maps `apc` to `ifv` by an explicit rule, noted in `docs/design/units/README.md`.
- [AUTONOMOUS DECISION] The catalog's sourced values win over the first criterion's estimates: 16.0 t and 7.58 m hull (criterion corrected from 15.4 t, 7.65 m).

### Model part

- `src/presentation/models/btr_82a.gd` + `docs/design/units/units/btr_82a/blueprint.md`; reuses
  `WheeledRunningGear`, `vehicle_frame` and `MeshKits` unchanged; catalog status `modeled`, KINDS entry
  `ifv` in `test_unit_model_contract.gd`.
- 7.58 × 2.985 × 3.025 m within 0.2 %, 25 304 triangles, 9 174 far triangles in the unit render, draws
  2 at rest / 6 aimed (max 8), cold build 64 ms, no render-rule violations.
- Hull above the chine is one stack; below it a narrow tub and separate bow / stern wedges leave the
  wheel arches open. Barrel measured on `side_1.jpg`: 2.72 m ahead of the trunnions, thickness rounded
  up. `gun_recoil` has its own `Turret/Gun/Barrel` pivot.
- Not modelled: snorkels, mirrors, antenna, tow ropes, side stowage boxes.

### Verification (2026-12-23)

- `tools/check.sh --full`: 4676 tests, 12 failed, all wall-clock budgets listed in `tests/timing_tests.txt` (other agents were loading the machine). None concerns the BTR-82A.
- Frame suite, flag off: `--compare` exit 0, all views within +0.34 ms, draws unchanged. An earlier run under load exited 3 on every Suwałki view with the same draws; it was repeated on a quieter machine.
- Frame suite, flag on (60 units, not recorded): every view under 16.6 ms; first_fight 13.46 ms / 1113 draws, stress 16.11 ms / 1297 draws. Stress varies by about 0.6 ms between runs (TASK-284 measured 16.72), so its margin is not safe (TASK-294).
- Seen in a flag-on battle render: the BTR-82A stands in the field with the IFV symbol and the label BTR; Russia has 29 units. Movement, firing and recoil were not seen in the game.
