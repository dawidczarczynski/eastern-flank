# TASK-269: Remove the Iron Shore scenario and the generated map

- **Status**: to playtest
- **Layers**: core, ai, presentation, tools
- **Depends on**: TASK-268
- **Sections**: ARCHITECTURE "Scenario" (BattleSetup, ADR 0015)
- **Model**: opus

## Goal

Battles are fought only on maps from real geography (human 2026-12-13). The old `default_battle` scenario ("Operation Iron Shore", a 12×10 generated map with a river) and the noise map generator behind it are removed.

## Acceptance criteria (testable)

- [x] `Scenario` has no `default_battle` / `default_battle_setup` / `OPERATION_NAME` / river constants; `Scenario.NAMES` = `["suwalki_battle"]`; the "Iron Shore" string is gone from code, i18n, MANUAL and GDD.
- [x] `BattleSetup.MAP_GENERATED_RIVER` is gone; a BattleSetup's map is a real map id; `MatchRecord`, `MatchRunner`, `tools/simulate.sh`, `BattleOptions`, run scripts and devtools default to `suwalki_battle`.
- [x] The noise generator is gone (`MapGenerator.generate` / `classify`, `TerrainField` noise, `TerrainGenerationSettings` and its data, the generated-map paths of TerrainSurface / MapScale / LandCover and the presentation); the hex helpers (`offset_to_axial`, `axial_to_offset`, `force_terrain`) and the hex size constant stay.
- [x] The dev arena builds its flat plains without the generator.
- [x] Tests that used the generated map use small hand-built grids from `tests/fixtures.gd` or the Suwalki map; the replay regression fixture is regenerated on `suwalki_battle`.
- [x] The perf suite's `default_battle` group is removed.

## Playtest (for the human)

1. Main menu → battle: Suwalki ("Szurpily Lakes") starts as before.
2. Devtools: the scenario choice lists only the real scenarios; the arena opens on flat plains.

## Player manual

Remove the `OP. IRON SHORE` example (the terrain panel shows the current operation's name).

## Out of scope

-

## Implementation notes

- `Scenario`: `default_battle` / `default_battle_setup`, `OPERATION_NAME`, the slot and river constants, `_add_river` and the generated branch of `_build_map` are gone; `NAMES` = `["suwalki_battle"]`; a spawn tile is forced to plains only on water / impassable ground; `deployment_tiles` is public (the auto-resolve fixture and calibration deploy with it). `BattleSetup.map_id` defaults to `&""` (no map: `from_setup` rejects it); `MAP_GENERATED_RIVER` is gone, as are its special cases in `MapScale`, `LandCover`, `BattleCover`, `SatelliteColour`.
- Generator removed: `MapGenerator.generate` / `classify`, `TerrainField` (noise), `TerrainGenerationSettings` + `data/map/terrain_generation.tres`, `HexGrid.field` and the field-correction path of `TerrainSurface`. What was left of `MapGenerator` (offset <-> axial, `force_terrain`) is now `MapTiles`, its clamp bands `ElevationBands` (`data/map/elevation_bands.tres`, the same numbers), the hex size `Hex.SIZE` (was `TerrainField.HEX_SIZE`).
- Defaults moved to `suwalki_battle`: `BattleOptions.DEFAULT_SCENARIO`, `MatchRecord`, `MatchRunner`, `tools/simulate.sh` / `SimulateOptions`, devtools, run scripts; the main menu's loading screen names the Suwalki operation. The dev arena builds its flat plains directly (one elevation, no relief).
- "Iron Shore" removed from i18n, MANUAL (terrain panel example), GDD (terrain generation section replaced by the elevation bands; the balance measurements stay as history with a note that they were taken on Iron Shore and `suwalki_battle` is not re-measured) and ARCHITECTURE.
- Tests: `default_battle` -> `suwalki_battle` (~30 files); test_scenario rewritten for the Suwalki battle (layout / river / slot tests dropped; its deployment is test_real_map_battle's); test_terrain_generation and the field-correction tests of test_terrain_surface deleted; tests that wanted "some varied map" use the new hand-built `Fixtures.mixed_map(seed)`; `Fixtures.auto_setup` deploys on the Suwalki map; the replay fixture is regenerated as `tests/fixtures/replays/suwalki_battle_12345.json` (79 commands, turn 9, Poland wins) and test_damage_field's golden marks / pictures re-recorded for it (37 marks).
- Not in the frame suite: TASK-268 already dropped the `default_battle` perf group; the Suwalki views draw the same.
- Follow-ups for the human: the Homar-K teaser (`tools/teaser.sh`, also the menu battle backdrop) has a camera path tuned on the Iron Shore map – it needs a new path on Suwalki; the AI-vs-AI balance has not been measured on `suwalki_battle`.
- test_unit_model_contract (a `--full`-only test) still measured the models against the old board scale (TASK-268): its length / width / ground / centre limits are now real metres (13 m, 4 m, 5 cm, 50 cm; K9 and 2S19 are ~12 m with the gun forward).
- Measurement note: a parent-commit frame suite run from a scratch worktree had synced the old code into the shared Windows mirror, so TASK-268's later `--record` run and its README shot read mostly old scripts (the mirror only copies files newer than its stamp). The mirror was resynced and cleaned; a clean `tools/perf.sh --suite --compare` on this tree exits 0 with the recorded numbers (avg ±0.2 ms, draws ±0 / stress +4), so the rows recorded by TASK-268 stand. README shot re-rendered: the Suwalki battle.

