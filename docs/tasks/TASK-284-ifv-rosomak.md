# TASK-284: IFV unit: KTO Rosomak (data, catalog entry, procedural model)

- **Status**: done
- **Layers**: data, presentation (model), docs (unit catalog)
- **Depends on**: TASK-283
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Single-unit stats, TO&E), "Stat derivation rules" → "Single-unit rules" (IFV derivation), "Factions and units"
- **Model**: sonnet
- **Topic**: Units
- **Tags**: units

## Goal

The Polish mechanised squads get their Rosomak as a separate battle unit.

## Acceptance criteria (testable)

- [x] Catalog entry `docs/design/units/units/rosomak/unit.json` (8×8, ≈ 22 t (?), 30 mm Mk44 in Hitfist-30P, no ATGM, 7.7 m, crew 3 + 8) via `tools/unit_catalog.sh`.
- [x] `data/units/rosomak.tres`: class `ifv`, wheeled, element HP 2, move 4, attack 5, defense 2, 1500 / 3000 m direct, shots 2, damaged `move_minus_1`, footprint 5 m; company `max_hp` = 2 (never a company type).
- [x] New class `ifv` with a translated class label (`CLASS_IFV`, pl "BWP") and short name `ROSOM`.
- [x] Polish mechanised TO&E pairs each squad with a Rosomak (+ command Rosomak at k = 1); expansion test: default battle Poland 20 mech units = 10 squads + 10 Rosomak.
- [x] Procedural model `src/presentation/models/rosomak.gd` built by `/model-unit`; contract test passes (≤ 8 draws, `wheels` mechanism, turret aim like `turret_traverse`).
- [x] Losses back of an expanded mechanised company counts the IFVs (end-to-end test with real IFVs data matches the GDD worked examples, "Losses back"; until now TASK-281 counts only the fielded squads).

## Playtest (for the human)

1. Flag on, Suwałki battle: every Polish squad has a Rosomak next to it; the model reads as an 8×8 with a small turret, in Polish camouflage.
2. Hover it: card header "IFV", name "KTO Rosomak".

## Player manual

None while behind the flag (TASK-296: IFVs as units, Rosomak stats).

## Out of scope

- Mount / dismount; the ZSSW-30 variant with Spike.

## Implementation notes

### Data / core part

- `data/units/rosomak.tres`: class `ifv`, wheeled, element HP 2, company `max_hp` 2, move 4, attack 5, defense 2, direct 1500 / 3000 m, shots 2, damaged `move_minus_1`, footprint 5 m (catalog hull 7.77 m -> ceil(3.885 + 1) = 5). Model id = unit id `rosomak` (`UnitModels` loads `src/presentation/models/<id>.gd`, as for every unit).
- Poland's roster lists the Rosomak (not its `default_force`), so `CompanyExpansion.fieldable()` now fields the pairs and the command Rosomak from the existing `data/toe/pl_mech_infantry.tres`. Default (Suwałki) battle with the flag: Poland 31 units = 2 x (5 squads + 5 Rosomak) + 8 Abrams + 3 Homar-K; contact battle Poland 59. Flag off: unchanged (10 units, no Rosomak).
- Losses back needed no code change: `ExpansionRules.weight_of` already weighs class `ifv` 1 and `strength_back` measures against `element_hp`. The TASK-281 deviation is gone for Poland: one squad lost in a company entering at 5 -> 4 (GDD), was 3.
- Strings: `CLASS_IFV` (en "IFV", pl "BWP"), `ROSOM`.
- Tests: new `tests/unit/test_ifv_rosomak.gd` (data, roster, damaged move 4 -> 3 with 2 shots kept, 10 squads + 10 Rosomak in the default battle with pairs sharing a platoon, command Rosomak in p4 at k = 1, flag off, losses back end to end with real data for GDD examples (a)–(e) + full strength + entering at 5). Updated: `test_unit_definitions` (table, ranges, class labels), `test_unit_element_stats` (table; the 0.4 x max_hp cross-check skips IFVs), `test_losses_back` (21 -> 31, 39 -> 59, one squad lost 8 -> 9 = 10 x 13 / 15), `test_company_expansion` (IFVs have no TO&E; only BTR-82A still unfielded), `test_factions`, `test_lt_by_factions`.
- [AUTONOMOUS DECISION] Lithuania keeps its roster without the Rosomak (it does not operate it; catalog operators = poland); `test_lt_by_factions` now expects the Polish roster minus `rosomak`. A Lithuanian mech company still fields squads only.
- [AUTONOMOUS DECISION] An IFV is never a company type: no `data/toe/rosomak.tres`, and `max_hp` = element HP 2 (the criterion's company `max_hp` 2), so the 0.4 x max_hp element-HP cross-check does not apply to class `ifv`.
- [AUTONOMOUS DECISION] Sounds: no autocannon sound exists; `fire_sound` `tank_cannon`, `engine_sound` `diesel_light`, `move_sound` `wheels` (like the wheeled Homar-K). A 30 mm burst sound is a later audio task.
- [AUTONOMOUS DECISION] `ROSOM` has a CSV row (same text in en / pl) as asked, although designations normally fall through without one.
- Open (not done here): the catalog entry has no `effective_range_m` / `max_range_m`, so `test_unit_catalog_consistency.test_every_unit_range_matches_its_catalog_entry` fails for `rosomak` (1500 / 3000 vs 0). The values are the GDD's [ASSUMPTION] (IFV derivation); they need to be added to `docs/design/units/units/rosomak/unit.json` with honest provenance (unverified design values of TASK-254) via `tools/unit_catalog.sh`.
- `tools/check.sh --full`: 4619 tests, 7 failed. Two were `test_unit_catalog` (`CatalogUnits.PATHS`, fixed since); one is the open catalog-range point above. Four are wall-clock budgets in code this part does not touch (`test_building_mask` 1 ms window update, `test_water_ring_suwalki` ring build, `test_water_terrain` x2). Afterwards only two comments and a duplicate assert changed; the affected tests were rerun.

### Model part

- `src/presentation/models/rosomak.gd`: 17,740 triangles, far model 5,060; draws 2 at rest, 6 aimed (max 8). Size against the catalog: +1.3 / +1.0 / +0.3 %.
- Known limit: at full depression with the turret reversed the barrel dips slightly into the rear roof.

### Review fixes

- Blind fire allows `ifv` (range 1–2 like tanks and infantry, GDD "Per-order table").
- Slot 3 of the orders menu is empty for an IFV: the GDD defines no class order for `ifv`.
- Dust, exhaust and cloud size for `ifv` sit between a truck's and a tank's. `GroundMarks.track_segments` takes the unit's `mobility` and draws tyre marks for a wheeled IFV, track marks for a tracked one (default: wheeled).
- Track marks: `BattleController._play_track_marks` and `GroundMarksView.debug_demo` pass `unit.definition.mobility`, so a tracked IFV (TASK-285) gets track marks.
- The coaxial MG port sits on the mantlet face (it floated beside it).

### Frame suite (2026-12-23, RX 580, HIGH; vs the last recorded run)

| view | flag off avg ms (change) | flag on avg ms (change) | draws off / on |
|---|---|---|---|
| start | 9.36 (-0.07) | 9.65 (+0.22) | 546 / 906 |
| overview | 8.23 (-0.04) | 8.71 (+0.44) | 523 / 1072 |
| mid | 12.33 (-0.05) | 12.54 (+0.16) | 726 / 986 |
| shore | 11.40 (-0.06) | 11.57 (+0.11) | 703 / 873 |
| in_forest | 12.55 (-0.08) | 12.64 (+0.01) | 614 / 768 |
| crop_field | 12.07 (-0.02) | 12.24 (+0.15) | 545 / 791 |
| village | 11.28 (-0.15) | 11.28 (-0.15) | 519 / 596 |
| first_fight | 12.57 (-0.40) | 13.18 (+0.21) | 658 / 1051 |
| stress | 15.08 (-0.04) | 16.05 (+0.93) | 852 / 1245 |
| town | 9.55 (-0.10) | 10.02 (+0.37) | 691 / 1083 |

- Flag off (the shipped default): averages, draws and compiles unchanged. `--compare` still exited 3 on single long frames (first_fight 24.4 ms, was 15.3; a rerun during other work gave 159 ms, and 384 ms in stress). Two alternating rounds against master (each tree on its own Windows mirror; an earlier A/B and the table above ran on a shared mirror that mixed worktrees) show no regression over the 0.5 ms gate: first_fight 13.10 / 13.17 ms on master and 12.89 / 13.15 here, longest frame 22.8 / 14.8 and 15.6 / 16.3 ms; stress 15.39 / 15.46 and 15.58 / 15.60 ms, longest 85 / 88 and 84 / 96 ms. No row was recorded for this task.
- Flag on: more draws because the battle has 48 units instead of 10. This is the cost of the whole expansion, not of the Rosomak alone, and it is not recorded. Remeasured on a clean mirror: stress 16.72 ms, just over the 16.6 ms budget (the table's 16.05 is not reliable); start 10.23, overview 9.19, mid 13.21, shore 12.37, in_forest 14.15, crop_field 13.09, village 11.98, first_fight 13.76. The gate for expanded armies is TASK-294, which must win stress back before the flag becomes the default.
- Seen in the flag-on screenshot: the Rosomaks stand beside the squads with the IFV symbol; the READY segments push END TURN off the screen (TASK-304).
- Catalog ranges 1500 / 3000 m added with the human's approval (2026-12-23) as an unverified GDD assumption.
