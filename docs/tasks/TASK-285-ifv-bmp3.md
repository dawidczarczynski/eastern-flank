# TASK-285: IFV unit: BMP-3 (data, catalog entry, procedural model; later TO&E variant)

- **Status**: done
- **Layers**: data, presentation (model), docs (unit catalog)
- **Depends on**: TASK-283 (soft: TASK-284 – class `ifv` first)
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Single-unit stats, TO&E), "Stat derivation rules" → "Single-unit rules" (IFV derivation)
- **Model**: sonnet
- **Topic**: Units
- **Tags**: units

## Goal

Russia gets a tracked IFV with an ATGM, available as a TO&E variant of the motor rifle company (BMP-3 companies).

## Acceptance criteria (testable)

- [x] Catalog entry `bmp_3` (tracked, 18.7 t, 500 hp, 100 mm 2A70 with Arkan ATGM + 30 mm 2A72, 7.14 m hull, crew 3 + 7).
- [x] `data/units/bmp_3.tres`: class `ifv`, tracked, element HP 2, move 5 (26.7 hp/t), attack 6 (+1 vehicle ATGM), defense 2, 1500 / 3000 m, shots 2, `move_minus_1`, footprint 5 m.
- [x] A second Russian TO&E (`ru_motor_rifle` BMP variant) selectable per formation; the default stays BTR-82A (decided by the human 2026-12-22: BTR-82A now, BMP-3 as this later, separate variant).
- [x] Procedural model `src/presentation/models/bmp_3.gd` via `/model-unit`; contract test passes (≤ 8 draws).

## Playtest (for the human)

1. Flag on, a formation using the BMP variant: the BMP-3 reads as a low tracked hull with a turret carrying a short 100 mm and a 30 mm barrel, Russian camouflage.

## Player manual

None while behind the flag (TASK-296: BMP-3 stats).

## Out of scope

- Modelling the 5.5 km ATGM reach as a second weapon profile.

## Implementation notes

### Data / core part

- `data/units/bmp_3.tres`: class `ifv`, tracked, numbers from GDD "IFV derivation"; `max_hp` = element HP 2 (never a company type), footprint 5 m. In Russia's roster (not its `default_force`) and in `CatalogUnits.PATHS`.
- **TO&E variant**: `data/toe/ru_motor_rifle_bmp_3.tres`, the structure of `ru_motor_rifle.tres` with `bmp_3` as carrier and command vehicle. `data/toe/<company unit id>.tres` stays the default; a file with another name is a variant of its `company_unit`. `CompanyToe.for_company(unit_type, toe_id)` is the one place that resolves and checks it.
- **How it travels**: `FormationPlacement.toe` → `Formation.Company.toe` (the companies the variant is made for; the others keep their default) → `BattleSetup.Company.toe` in a contact battle → `CompanyExpansion.plan`. In the setup JSON only when set; `from_dict` rejects an empty, unknown or mismatched id. `Operation.from_definition` rejects a placement whose `toe` fits none of its companies.
- **How to assign it**: on a formation's `FormationPlacement` in `data/operations/<id>.tres` (start formations, country contributions and support packages alike) add `toe = &"ru_motor_rifle_bmp_3"`. No shipped formation has it: that is a scenario decision. In a hand-made setup set `BattleSetup.Company.toe`.
- Losses back needed no code change: it reads the units the company entered with (tested with the GDD's 5-pair examples).
- Class `ifv` + tracked works in what exists: blind fire 1–2, dust / exhaust by class, track marks by mobility (`GroundMarks.IFV_TRACK_M`); no code change.
- Tests: new `tests/unit/test_ifv_bmp_3.gd`; lists updated in `test_unit_definitions`, `test_unit_element_stats`, `test_factions`, `test_lt_by_factions` (comment).
- [AUTONOMOUS DECISION] Unit id `bmp_3` everywhere (= catalog folder id); GDD changed from `bmp3`.
- [AUTONOMOUS DECISION] The variant is chosen on the placement, not on the `FormationDefinition`: two battalions of one type can differ, and no second formation type is needed.
- [AUTONOMOUS DECISION] Contact setups carry `toe` only with the vehicle-level flag on, so with the flag off setups and campaign records stay the same even after a formation gets the variant. A campaign saved with the flag **on** replays against the operation data, so giving a formation the variant later invalidates such a save if that formation has fought.
- [AUTONOMOUS DECISION] `toe` is not in the operational snapshot: it is static placement data, like `faction`.
- [AUTONOMOUS DECISION] Short name `BMP-3`; sounds `tank_cannon`, `diesel_heavy`, `tracks`, as for the other tracked vehicles. Belarus keeps its roster without it (catalog operators = russia), so there the variant would field squads only.
- Left for presentation: `StaffMapContactPreview.draft` copies companies by hand and does not copy `toe`; it matters only if the preview ever expands companies.

### Model part

- `src/presentation/models/bmp_3.gd`, blueprint and photo measurements in `docs/design/units/units/bmp_3/blueprint.md`; tracks and wheels from the shared `TrackedRunningGear` (no skirts), no shared part changed; catalog status `modeled`; `KINDS` entry `ifv`.
- Render: 7.2 × 3.15 × 2.45 m, +0.0 % on all three; 31 750 triangles, 2 draws at rest, 6 with the turret aimed. `far_triangles` 3 870 in the contract test (game scale), 12 830 in `render_unit.sh` (model scale). Cold build 163 ms.
- The track carries straight inner bands: without them the simplifier could not reduce the thin shoes (11 160 far triangles).
- Checked in renders: rear view, gun at −5° and +60° with the turret forward. Not checked: a battle screenshot and the frame suite.
- Deviations: antenna bases with stubs instead of whips and a lowered searchlight, both to keep the catalog height of 2.45 m; hatches closed.
- No recoil: the catalog entry declares no `gun_recoil`, so the model has no `Barrel` pivot. Needs the mechanism in `unit.json` first (as the BTR-82A has).

### Verification (2026-12-23)

- Seen in a flag-on battle render with the default Russian TO&E temporarily switched to BMP-3: the vehicle stands in the field with the IFV symbol and label; Russia has 29 units. Movement and firing were not seen in the game.
- `StaffMapContactPreview.draft` carries the variant too (vehicle-level setups only).
- Follow-up idea: `gun_recoil` is not declared in the catalog for the BMP-3 and the Rosomak, so their barrels do not recoil.
- `tools/check.sh --full`: 4692 tests, 12 failed, all wall-clock budgets under load from parallel work. `test_battle_minimap.gd:test_bake_is_fast_and_sized_to_the_letterbox` (50 ms bake) was missing from `tests/timing_tests.txt`; it passes on a rerun and is now listed.
- Frame suite, flag off: `--compare` exit 0, all averages 0.11–0.57 ms below the last row. A first run exited 3 on one long stress frame (115 ms, was 89) while other work ran; the repeat gave 91 ms. Row recorded.
