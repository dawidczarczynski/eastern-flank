# TASK-269: Remove the Iron Shore scenario and the generated map

- **Status**: blocked
- **Layers**: core, ai, presentation, tools
- **Depends on**: TASK-268
- **Sections**: ARCHITECTURE "Scenario" (BattleSetup, ADR 0015)
- **Model**: opus

## Goal

Battles are fought only on maps from real geography (human 2026-12-13). The old `default_battle` scenario ("Operation Iron Shore", a 12×10 generated map with a river) and the noise map generator behind it are removed.

## Acceptance criteria (testable)

- [ ] `Scenario` has no `default_battle` / `default_battle_setup` / `OPERATION_NAME` / river constants; `Scenario.NAMES` = `["suwalki_battle"]`; the "Iron Shore" string is gone from code, i18n, MANUAL and GDD.
- [ ] `BattleSetup.MAP_GENERATED_RIVER` is gone; a BattleSetup's map is a real map id; `MatchRecord`, `MatchRunner`, `tools/simulate.sh`, `BattleOptions`, run scripts and devtools default to `suwalki_battle`.
- [ ] The noise generator is gone (`MapGenerator.generate` / `classify`, `TerrainField` noise, `TerrainGenerationSettings` and its data, the generated-map paths of TerrainSurface / MapScale / LandCover and the presentation); the hex helpers (`offset_to_axial`, `axial_to_offset`, `force_terrain`) and the hex size constant stay.
- [ ] The dev arena builds its flat plains without the generator.
- [ ] Tests that used the generated map use small hand-built grids from `tests/fixtures.gd` or the Suwalki map; the replay regression fixture is regenerated on `suwalki_battle`.
- [ ] The perf suite's `default_battle` group is removed.

## Playtest (for the human)

1. Main menu → battle: Suwalki ("Szurpily Lakes") starts as before.
2. Devtools: the scenario choice lists only the real scenarios; the arena opens on flat plains.

## Player manual

Remove the `OP. IRON SHORE` example (the terrain panel shows the current operation's name).

## Out of scope

-

## Implementation notes

_Filled in by the agent when done._
