# TASK-350: Model scene of the countryside – fields, meadows and tree lines read from far away

- **Status**: to playtest
- **Layers**: presentation (parcels, ground shaders, vegetation), look data
- **Depends on**: TASK-317g (done) (soft: TASK-322, TASK-252, TASK-198)
- **Sections**: docs/design/look_references.md 4 and 5; ARCHITECTURE "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

On a farmland hex of the operational map the land reads as countryside from 700 m to 3.5 km up: a patchwork of narrow fields in distinct crops, meadows, and green between them.

## Context (human, 2026-12-31)

- "The town is fine, but the fields look poor"; "all of the vegetation on the fields and the ground texturing looks weak and bland, above all from a distance". Machine tracks are not the point.
- Judge on a hex of the operational map, not on a scenario. Hex 38:34 (east of Suwalki): `SCREENSHOT_SCENE=terrain_view SCREENSHOT_TERRAIN=38:34`, views `at:27;10;30;4.85` (fields), `at:14;20;30;4.85` (village), `at:20;15;30;10.4`, `at:20;15;30;24`; light `EF_MOOD=clear`, storm as a check.
- 47:45, called "rural / lakes" in older tasks, is a town with a river: not a field reference.
- Land without mapped field borders gets small narrow fields, as around Suwalki and in Podlasie.

## Stages

1. Patchwork to the horizon and distinct crop colours, then a before / after for the human. (accepted 2026-12-31)
2. Structure of grain, meadow and plough readable from afar. (accepted 2026-12-31)
3. Balks, tree lines, shrubs and the surroundings of farmsteads. (accepted 2026-12-31)

## Acceptance criteria (testable)

- [ ] A battle cut from the operational map fills its open land with fields; most are at least 2.5 times longer than wide, some are big (test).
- [ ] Fields stay off town lawns and parks, and take no trees from forests (tests).
- [ ] Rape is at least 1.3 times as bright as wheat after the ULTRA tone; ground outside fields keeps its tone (test).
- [ ] The town views `scene_estate_*` look as before.
- [ ] `suwalki_battle` keeps its parcels.
- [ ] `tools/perf.sh --suite --compare` passes and is recorded; load time of 38:34 is measured before and after.

## Playtest (for the human)

1. Terrain viewer, hex 38:34, `--quality=ultra`: look from 700 m, 1.5 km and 3.5 km, then turn the camera.
2. Check for forests without trees, wheat between town blocks, hard field edges at villages, flicker while zooming.

## Player manual

none (look only)

## Out of scope

- Town look, unit models, HUD, regular machine streaks (TASK-322).

## Implementation notes

_In progress._

**Stage 2 (2026-12-31).** `field_structure.gdshaderinc` / `FieldStructure` (ULTRA only): soil hollows and knolls across parcels, uneven passes along the rows, spots; meadows in their own colour; the tiled ground detail (9 m repeat) weakened on fields. Values per crop in `data/fields/crops.tres`. Town views unchanged.

Hex 38:34, group `rural_hex`, ULTRA, avg ms, one run each: 200 m 13.5 -> 14.5, 700 m 12.5 -> 13.0, 1.5 km 13.0 -> 13.6, 3.5 km 11.1 -> 11.8 (limit 28). Not recorded yet.

**Stage 3 (2026-12-31).** `FieldBelts` (stretches of unequal cover on every border), `FarmGreen` (orchards and wind breaks, off buildings and out of towns), balks drawn as grass; ADR 0059.

**Checks before the merge (2026-12-31, master merged in), against master in turns, two runs each:**

- HIGH, group `suwalki`: at most about +0.15 ms. The gate itself exits 3 against its old rows.
- ULTRA, group `suwalki`: start +0.5, overview +0.6, crop_field +0.75, village +0.7, first_fight +0.7, stress +1.1 ms; mid, shore and in_forest within 0.25. Over the 0.5 ms gate, inside the ULTRA limits. It comes from the field structure (`fs_factor` returning 1: back to master). Tried without gain and reverted: noise from a table texture, one call instead of two, soil tones in a texture, the switch compiled in, values packed into one register.
- The stage 1 hitch regressions did not come back (`scene_lake_main` 23.5 ms, `first_fight` 28 ms).
- Load time, two runs: town 43.2 -> 46.7 s, 38:34 63.8 -> 67.9 s (the last run beside other load).
- `tools/check.sh`: 5342 tests, 10 failed, all listed in `tests/timing_tests.txt`, with other sessions running on the machine; not repeated on a quiet machine.

The human accepted the ULTRA cost (2026-12-31); winning it back is TASK-351. Open: `tools/perf.sh --suite --record` for both levels and the README image, on a quiet machine.
