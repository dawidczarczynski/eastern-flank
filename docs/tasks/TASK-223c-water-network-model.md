# TASK-223c: Water network (3/7): `WaterNetwork` in core – reaches, bodies, junctions, water surface profiles

- **Status**: done
- **Layers**: core (`WaterNetwork`, pure, immutable after build)
- **Depends on**: TASK-223b, TASK-223a
- **Sections**: ADR 0034 decisions 1, 2, 5
- **Model**: opus
- **Tags**: battle-look

## Goal

One model of all water that rendering and rules read, whose water surface is hydrologically consistent: rivers never run uphill, tributaries and lakes meet at one level.

## Acceptance criteria (testable)

- [ ] `WaterNetwork.build(map data, DEM sampler)` → reaches (polyline in world metres, per vertex: width, surface height, bed depth, bank height and steepness left / right, current), bodies (polygon with holes, level), junctions (confluence, inflow, outflow, with the shared level), crossings (bridges, fords). Queries: `surface_at(p)`, `water_at(p) -> reach / body / none`, `crossings_of(segment)` (every water polygon a straight move crosses, with entry / exit points).
- [ ] Surface profile: DEM sampled along the line, smoothed over ~200 m, non-increasing downstream, pinned to the lake level at an inflow / outflow and to the main river at a confluence (a tributary is solved after its main river, lakes first).
- [ ] Bed depth by width (stream 0.5–1 m … 60 m river 4 m, a table in a `.tres` resource, not constants); bank height from the DEM above the surface; cut bank on the outer side of a bend (curvature above a threshold), low bank on the inner side.
- [ ] 223a's validator runs on the network: zero `surface_rises`, `junction_step`, `lake_step`, `steep_water` on Suwałki (the terrain rules wait for 223d).
- [ ] Deterministic (same input → identical network), no `GameState.rng`; build time on Suwałki theatre cut measured and < 300 ms.

## Playtest (for the human)

None visible yet; the validator report shows the surface rules at zero.

## Player manual

None.

## Out of scope

- Terrain shaping (223d), rendering (223e), rules (223f).

## Implementation notes

- **Core** (all pure `RefCounted`, no `GameState.rng`):
  - `WaterNetwork` (`src/core/water_network.gd`): `build(water: WaterGeometry, dem: Callable(p) -> m, settings = null)`; inner classes `Reach` (polyline in metres, flow order; per vertex `along`, `width`, `surface`, `bed_depth`, `bank_height_*`, `bank_steepness_*` (rise over run), `cut_bank_*`, `current` m/s), `Body` (rings with islands, `level`), `Junction` (`CONFLUENCE` / `INFLOW` / `OUTFLOW`, shared `level`, `at_start`), `Crossing` (bridge / ford). Queries `surface_at(p)` (NAN off water), `water_at(p)` (`&"body"` / `&"reach"` / `&"none"`; a lake wins over a channel, a channel over a river area), `crossings_of(a, b)` (every channel / body interval with entry, exit and t), `nearest_reach`, `body_at`. Spatial hash (100 m segments, 500 m bodies). `to_sample(metres_per_unit, ground)` feeds `WaterValidator` (lakes = STILL bodies; `ground` empty until 223d).
  - `WaterProfile`: topology (end on a continuation's start first, else the nearest reach within `join_m`, else a lake at the end / `lake_probe_m` ahead, as the validator; start on another reach's interior or a lake behind), lake settling, root order (rivers / canals, wider, longer, index) and a DFS that solves a reach after the reach it flows into and the one it leaves (cycles broken by order). Per reach: DEM sampled every 25 m, averaged over 200 m, pins (lake vertices, inflow / outflow, confluence level on the solved reach), then an envelope solve: closest to the smoothed DEM, never rising, at most `max_gradient` 0.015 per metre (more only between two pins that need it); a pin higher than the one below it is raised so the validated downstream end holds.
  - `WaterBanks`: bed depth from the table; bank height = DEM 30 m beyond the edge above the surface; signed curvature over 60 m, above 1/250 m the outer bank is a cut bank (>= 1.5 m, steepness 1.2) and the inner a low bank (<= 0.5 m, 0.08); current by Manning (n 0.035) from depth and the 200 m surface gradient.
  - `WaterGeom` (2D helpers: projection, even-odd point in polygon, segment / polygon intervals, Cyrus-Beck clip for channel quads), `HexDem` (metres at any point, linear over the three nearest tile centres; off the grid the nearest edge tile), `RegionWater.cut(layer, region, margin_m)` (a cut's water from the chunks it touches, joined by vertex index, in the cut frame) and `TacticalLayer.water_chunk(key)`.
- **Data**: `WaterNetworkSettings` (`src/core/data/water_network_settings.gd`) + `data/map/water_network.tres`: bed depth table width 0 / 2 / 5 / 10 / 20 / 40 / 60 m -> 0.5 / 0.7 / 1.0 / 1.5 / 2.2 / 3.2 / 4.0 m, smoothing, gradient cap, junction / lake probes, bank and current numbers.
- **Deviation**: lake levels are not always the data's. Where one reach links two lakes, the lower one is clamped to [upper - 0.015 x gap, upper] (gap = distance along the reach between the last vertex in one and the first in the other), repeated until stable (`adjusted_lakes` counts them). Without it a sweep of 100 theatre cuts had 474 `steep_water` (DEM shore levels of chained Suwalki lakes 25-300 m apart differ by up to 2 m). Also a DEM bug found on the way: water drawn beyond a cut read height 0 (fixed in `HexDem` by clamping to the edge tile).
- **Measured** (2026-11-28, `tests/unit/test_water_network.gd`, headless): theatre cut 47:45 (`suwalki_tactical` region 940, 898, 40 x 30, water margin 500 m): 11 reaches, 29 bodies, 3 junctions, build **19 ms** (cut water gathering ~75 ms and the region grid ~80 ms are separate). `suwalki` battle map (5 m detail): 10 reaches, 69 bodies, 8 junctions, 41-53 ms. Both: `surface_rises`, `junction_step`, `lake_step`, `steep_water` = 0. A one-off sweep over 100 cuts (columns 30-66, rows 25-61, step 4): worst build 84 ms, all four surface rules 0.
- Tests: `tests/unit/test_water_network.gd` (18: table, profile rules, inflow / outflow / confluence pins, lake settling both ways, cut / low bank, queries, crossings, determinism, validator on a hand-made network and on both Suwalki maps), `tests/unit/test_hex_dem.gd` (4).
- `tests/unit/test_infantry_fire.gd` now resets VisualScale / LookPreset in `after_each`: `DevTunables.deactivate()` applies the true-size scale (on by default), and the new test files moved `test_map_view_grass.gd` behind it in a shard (7 grass failures).
- Not done here: `tools/water_report.sh` still reads the old `WaterSampleAdapter`; switching it (and the devtools overlay) to `WaterNetwork.to_sample` is presentation work, best done with 223d when the ground rules become meaningful.
