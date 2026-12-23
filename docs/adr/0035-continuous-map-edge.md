# ADR 0035: Continuous map edge – one ring height raster, the GPU forest over the ring, the theatre layer beyond the map

- **Status**: accepted
- **Date**: 2026-11-29
- **Task**: TASK-204 (builds on ADR 0024 chunked world, ADR 0026 real-scale vegetation, ADR 0027 / 0033 GPU-placed vegetation, ADR 0028 sub-hex land cover, ADR 0031 satellite colour)

## Context

Under the `true` preset the end of the playable map showed: the border tiles stood as a rock-like wall of hexes above a flat olive plain with sparse dots for trees. Measured on Suwałki (2026-11-29): the cause was not the seam of `BackdropMesh` (it shares the lattice's border heights) but `TerrainSurface` on an authored map – it returns 0 off the map, so every border tile dropped from its elevation (up to 1.2 units, ~170 m drawn) to 0 within a quarter unit of its hex edge, and the 6-unit off-map margin of the playable mesh and the ring around it were flat at 0 (the water plane even showed through as fake lakes). The ring also had its own vegetation pipeline (CPU `ScatterPlanner` ring trees, `BackdropCanopy`) with another density, colour and fade, and the imported Suwałki map's land cover and colour ended at the hexes.

## Decision

1. **The drawn surface continues past the map** (`RingSurface`, a presentation subclass of `TerrainSurface`; no rule reads TerrainSurface): a triangulated DEM of tile elevations (linear barycentric between three tile centres – no plateau, no hex outline) over the map's tiles and virtual off-map tiles. Inside a border tile the map's own surface (water channels, lake shores) blends into that DEM from the tile's centre to its edge towards an off-map tile, so the surface is continuous everywhere and the interior is untouched.
2. **The theatre layer is the land beyond the map** (`TheatreMargin`): for an imported map the tactical layer with the same CRS and hex spacing that holds the map plus the margin, cut once around it with the frame shift; for a tactical cut, the layer itself. It gives the virtual tiles' real DEM (layer metres, converted with the map's relief scale), continues the land-cover raster (16 m cells blitted onto the map's cell lattice) and the satellite colour (read every 120 m, feathered into the map's own 10 m raster). Where there is no layer the virtual tiles copy the nearest map tile and the ring adds `BackdropHeights.true_noise` (0 within 2 units, full at 9). All of it is made on a worker while the main thread shapes the water.
3. **One ring height raster**: `BackdropMesh` evaluates the ring height function once per ring vertex on the worker pool; the ring ground (eight sector meshes, frustum-culled), the ring trees' height image (`ForestGround.extended`) and the ring shell read it, so they cannot disagree and `TerrainSurface` is not called per consumer.
4. **Ring trees are the existing GPU forest over a larger area**: `ForestField` covers the tree band (the playable mesh grown by `CameraRig.CLAMP_MARGIN` + the largest impostor reach, clipped to the ring: the whole ring at HIGH). Same hash, species, density and hand-over; cost scales with the trees in view range, not the ring area. Under `true` the CPU ring scatter (trees, bushes, rocks) and `BackdropCanopy` are not built.
5. **One shell look**: `ForestShell` over the eight ring sectors at `RING_STEP` 0.5 (its own step 0.125 on the map), sharing the map shell's material (`near_fade`, coverage), no shadow.
6. **The map's own look**: ring and off-map margin value / saturation 1 under `true`, no off-map blend; haze makes the distance.
7. `balanced` / LOW are byte-identical (golden test).

## Consequences

- (+) No step at the border, the landscape continues as real terrain, forest and colour; the CPU ring plan is gone.
- (+) The ring costs build time once (the raster, the band's stand mask, the shell) and GPU time only for what is in view range.
- (−) The stand mask over the whole ring is larger (Suwałki: 2976 × 2464 L8, 7.3 MB instead of 2080 × 1568).
- (−) Real water does not continue past the map: off-map lakes are flat ground at their DEM level with the satellite's water colour, rivers end at the border (WaterTerrain covers the map only; follow-up).
- (−) Two DEM sources meet at the border (the map's 250 m tile means from GLO-30, the layer's from GLO-90): on Suwałki mean 0.4 m, RMS 3.8 m, worst 27 m (a lake) apart; the blend inside the border tiles hides it.

## Addendum: water past the map edge (TASK-226b, 2026-12-23)

- At HIGH (`GraphicsQuality` feature `ring_water`) on a map with a `MapRing` (TASK-226a) the battle's `WaterTerrain` is built over the map and its ring (`WaterTerrain.for_ring`, on a worker; the ring is made first on the main thread because it reads the theatre layer), and `RingSurface.use_ring_water` makes that water's terrain the ground on and off the map wherever its heightfield has the real DEM. The border blend of decision 1 is no longer needed there: one surface, carved by the off-map rivers and lakes, so off-map water neither floats nor sinks; the DEM field stays beyond the heightfield (outside the drawn ring).
- `RingSurface.corners` and `TheatreMargin.metres_at` delegate to `MapRing` (one triangulation, one sum), and `RingSurface.of_map` reads the ring's tile heights, so the drawn ring and the water read one DEM by construction (bit-identical to the old theatre read).
- Off-map lakes are water surfaces (`WaterSurfaces` lakes) over a carved bed; rivers that cross the border are stamped into the water field past it. The water field covers only the drawn map and ring (not the whole area the ring's water is shaped over); its lakes and mouths are stamped on workers.
- Reeds, lilies and the riparian belt stay on the map's lakes (`ShoreField` clipped to the map's hexes plus `Scenario.WATER_MARGIN_M`).
- LOW and maps without a theatre layer keep the map's own water (`for_grid`) and the border blend.
- This replaces the consequence "Real water does not continue past the map". On Suwałki rivers still stop ~2 km past the map: the import trims reaches 2 km out (`TRIM_MARGIN_M`); a re-import with ≥ 3.1 km fixes it.
