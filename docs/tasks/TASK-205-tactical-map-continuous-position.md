# TASK-205: Continuous tactical space (1/9): `TacticalMap` and `TacticalSpace`

- **Status**: done
- **Layers**: core
- **Depends on**: –
- **Sections**: ADR 0029; ARCHITECTURE "Coordinates"
- **Model**: opus
- **Topic**: Continuous tactical space
- **Tags**: continuous-space

## Goal

The types the rest of the continuous-space work stands on, added **beside** `Hex` / `HexGrid` (nothing switches yet): a battle map that answers terrain questions at any metre point, and position helpers.

## Acceptance criteria (testable)

- [ ] `TacticalSpace` (pure, static): `snap(Vector2) -> Vector2` to a 1 cm grid (deterministic, idempotent), `distance`, `facing_of(from, to)`, conversion to / from the world `Vector3` of `TerrainSurface`; tests incl. snap idempotence.
- [ ] `TacticalMap` (`RefCounted`): built from an existing `HexGrid` + `LandCover` + roads / rivers (and from a generated map); `terrain_at(p)`, `height_at(p)`, `cover_at(p)` (land cover class), `road_at(p)`, `river_at(p)`, `in_bounds(p)`, `size_m`. Values agree with `HexGrid` / `TerrainSurface` at hex centres (test on `Fixtures` maps).
- [ ] Every query is defined off the map (returns impassable / out of bounds, no error).
- [ ] No `Node`, no autoload, no `GameState.rng`; existing tests untouched and green.

## Playtest (for the human)

None (core only).

## Player manual

none

## Out of scope

- Changing `GameState`, commands or the view (TASK-208 and later).

## Implementation notes

- `src/core/tactical_space.gd` `TacticalSpace` (static, pure): `DEFAULT_METRES_PER_UNIT` (250 / sqrt(3), same as `MapScale` / `ImportedMap.metres_per_world_unit()`; lives in core because `MapScale` is presentation), `snap` (1 cm, `roundf(x * 100) / 100`, halves away from zero), `distance`, `facing_of(from, to)` (compass bearing in radians, 0 = north = -y, clockwise, [0, TAU), 0 for equal points), `facing_vector`, `to_world(p_m, metres_per_unit, surface = null)` (y = `TerrainSurface.ground_height`), `from_world(w, metres_per_unit)` (snapped). Metre frame = metres east / south of tile (0, 0)'s centre, as `ImportedMap.sample` and `WaterNetwork` use.
- `src/core/tactical_map.gd` `TacticalMap` (`RefCounted`): `from_grid(grid, cover = null, metres_per_unit = DEFAULT, surface = null)` (fallback `LandCover.from_grid`, plain `TerrainSurface`), `from_imported(map)` (grid, 16 m raster, map scale; null on malformed data); `metres_per_unit`, `bounds_m` (corner to corner around every hex), `size_m`; `grid()`, `hex_centre(c)`, `hex_at(p)`, `in_bounds(p)` (inside a map hex), `terrain_at` (type of the containing hex, ADR 0028), `move_cost_at` (bare `HexGrid.move_cost`), `passable_at`, `height_at`, `cover_at` (`LandCover.class_at`), `road_at` / `river_at` (every link = strip from the hex centre to the midpoint of the linked edge; own links plus neighbours' links pointing back; road +-`road_half_width_m`, river +-`river_width_m / 2` of the link's hex). Off the map: WATER / IMPASSABLE / not passable / height 0 / cover WATER / no road / no river.
- New balance number `TerrainFeatures.road_half_width_m` (`data/terrain/features.tres` = 6.0).
- Tests: `tests/unit/test_tactical_space.gd`, `tests/unit/test_tactical_map.gd` (agreement at every hex centre of `Fixtures.mixed_map` and `tests/fixtures/maps/sample_map.tres`, 16 m cover raster inside a hex, road / river strip widths, size of a 12 x 10 map, every query off the map, empty grid).
- Open points for the later tasks:
  - `Vector2` is float32: `snap` is idempotent everywhere, but distinct centimetres stay distinct only within ~+-131 km of the origin (float32 spacing exceeds 1 cm beyond 2^17 m). Battle maps are far smaller; the operational one-world frame (TASK-214) must not reuse this type over a whole theatre without a local origin.
  - `height_at` is in game elevation units (`TerrainSurface.height_at`), not metres; TASK-207 LOS may need a `height_m_at` from `HexGrid.elevation_m`. `from_imported` uses the tile blend without the WaterNetwork channels (building `WaterTerrain` is expensive); pass a water-shaped `TerrainSurface` to `from_grid` when it matters.
  - `road_at` uses the hex link masks, not the real `RoadGeometry` polylines; TASK-206 (navigation grid) may replace the strips with the road geometry.
  - `move_cost_at` is the bare terrain cost; the road / river step rules of `HexGrid.step_cost` are for the TASK-206 navigation grid to define per metre.
- Verification (orchestrator, 2026-12-22): new tests green; `tools/check.sh` ran while three other sessions loaded the 4-core machine (load 3.3–6.5) – 3 wall-clock budget tests failed (`test_building_field` 51.3 ms / 50, `test_building_mask` 1.09 ms / 1, `test_real_scale_suwalki` crop chunk one frame late). They pass alone on this branch (twice) and on the base commit 1180269, and TASK-205 touches no building / crop code – load noise, not this change.
