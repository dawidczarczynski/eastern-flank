# TASK-223e: Water network (5/7): rendering – flat water surfaces per river and lake, shoreline from the terrain, bank materials, bridges

- **Status**: to playtest
- **Layers**: presentation (water meshes, `water.gdshader` / `river.gdshader`, terrain splat, bridges)
- **Depends on**: TASK-223d
- **Sections**: ADR 0034 decision 4; ARCHITECTURE "River water and bridges"
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Water looks real and reads as a barrier: a calm, sky-reflecting surface whose shoreline is where the ground meets it, banks that look like soil, grass or reeds as their slope demands, bridges that span it.

## Acceptance criteria (testable)

- [ ] Each reach and each body gets a flat water mesh at its `WaterNetwork` level, wider than the channel by the bank band, so the terrain cuts the shoreline; the global plane stays for the sea only; the ribbon's painted water edge is removed.
- [ ] Reach meshes follow the surface profile (flat across, falling along); at junctions the meshes meet without a gap or overlap step (test: heights equal at the seam).
- [ ] Bank material from slope and context (terrain splat): ≥ 30° exposed soil / clay, gentle banks grass, reeds on flat banks of shallow water, sand only on point bars and tagged beaches; thresholds in a `.tres`.
- [ ] Shape smoothing: river outlines from data smoothed (Catmull-Rom); noise only as bank detail ≤ 10 % of the width, never moving the centre line.
- [ ] Bridges from 223b data: span = the water crossing + abutments, deck above the surface with clearance; validator `bridge_short` zero.
- [ ] Readability: from the default gameplay camera over Suwałki, water contrasts with forest, fields and meadow (screenshots Read by the agent, compared and described in the notes).
- [ ] 60 FPS on HIGH kept (measured with `SCREENSHOT_MEASURE_FRAMES`).

## Playtest (for the human)

1. Battle on Suwałki: rivers and lakes calm and reflective, shoreline follows the ground, no painted strip.
2. Zoom close at a bend: steep soil bank outside, grass / reeds inside; bridges reach both banks.

## Player manual

"Roads and rivers": rivers and lakes drawn from real geography.

## Out of scope

- Riparian vegetation (223g), crossing rules (223f).

## Implementation notes

Rendering part (2026-11-28); status left `in progress` until the human playtests.

- **Water meshes** (`WaterSurfaces`, `assets/shaders/water_surface.gdshader`): one merged `Reaches` mesh and one `Lakes` mesh, added by `FeatureRibbons.add_to` when the map has a `WaterTerrain`. Reaches: Catmull-Rom through the data points (uniform, 1 subdivision per 12 m, at most 8), width / surface linear between data points so the surface never rises downstream; flat across, mesh margin 4 m + 50 % of the half width past the channel; source ends fade in. Lakes: each still body's outer ring grown 6 m, `Geometry2D.triangulate_polygon`, flat at `Body.level` (islands are left to the ground, which stands above the level). The global `WaterPlane` stays (sea); the hex-line river ribbon and its painted water edge are not built on maps with real water (maps without keep them).
- **Shader**: calm surface, deep blue-teal to shallow, sky colour by fresnel as emission plus the sky reflection of the PBR specular (roughness 0.04), two ripple layers drifting downstream (reaches, `river_flow` quality) / with the wind (lakes). Lakes: colour and alpha from the scene depth (metres), alpha 0 where the ground meets the surface, so the terrain mesh cuts the shoreline. Reaches: shoreline = data outline with bank detail <= 10 % of the half width (noise along the shore, centre line fixed), soft edge, pulled towards the camera along the view ray and kept >= 1.5 px wide like the road ribbons. Lesson: writing `POSITION` in `vertex()` on any path replaces the default projection on every path (the lake mesh vanished until `POSITION` was written always).
- **Banks** (`WaterBankLook`, `WaterBankSettings` + `data/map/water_banks.tres`): `probe` reads wet share, depth, slope (central difference of the shaped ground, 2 m) and the point-bar side (reach cut-bank flags); `apply` mixes TerrainSplat weights: >= 30 degrees soil (+ dirt, fading in from 22), gentle banks keep their base cover (grass), flat (<= 10 degrees) banks and shallows (<= 0.6 m) get marsh ground (mud + grass, the reeds' bed), mud bed under deeper water, sand (gravel / soil / dry grass mix) only on the inner side of a bend and <= 12 degrees. `TerrainChunks.vertex_attributes` uses it with the y = 0 shore band switched off; the ground shader's bed darkening by height over y = 0 is off on these maps (`TerrainGround.set_water`).
- **Bridges** (`WaterBridges`): the data bridges (WaterNetwork crossings: span = max(OSM length, water + 2 x 4 m abutments), across the nearest reach) plus every drawn road centreline crossing a reach; `Bridges.build` unchanged (deck >= 1.5 m above the surface, tested). `bridge_short` is 0 on Suwalki (the validator reads the data bridge lengths).
- **Tests** (`tests/unit/test_water_surfaces.gd`, 16): thresholds are data, Catmull-Rom passes the points, smoothed reaches keep their data points and never rise, reach mesh flat across and wider than the channel, reach ends equal the junction level (confluence seam within the validator step), lake vertices at body levels, ring growth for both windings, bank rules (30 degrees soil, grass on gentle, reeds only flat + shallow, sand only inner), weights sum to 1, probe sees the bed, bridge span >= water + abutments, deck clearance, `bridge_short` 0.
- **Readability** (screenshots Windows GPU HIGH, `suwalki_battle`, default camera): the lakes now read as blue surfaces with a soft pale shallow fringe, clearly separate from the near-black forest, the olive / ochre / brown fields and the green meadows (before: dark olive hollows that looked like forest). Close-up of a lake (focus 36.6, 6.8, distance 5): the shoreline follows the ground and the forest edge, no painted strip.
- **FPS**: `SCREENSHOT_MEASURE_FRAMES=300` (uncapped, Radeon RX 580, HIGH, default view): avg 8.99 ms (111 FPS), max 12.7 ms, 1413 draws, 1077 k tris, GPU 8.5 ms. The water adds 2 draw calls; build adds the mesh planning at load (a few ms).
- **Deviations / limits**: (1) A 3-20 m river is narrower than the terrain vertex spacing (36 m, 4.5 m near), so the ground cannot cut its shoreline; the reach mesh shows the data outline (pulled in depth) and the terrain cuts only where it resolves (lakes, wide water). A stream can look slightly lifted off a slope. (2) Bank materials are per terrain vertex (the near LOD takes the 36 m lattice's weights), so soil / reeds / sand show as soft patches along the bank, not as a 3 m band; a finer bank mask (texture or shader-side) is a follow-up. (3) Catmull-Rom smoothing is in the mesh only; the terrain channel and the rules still follow the data polyline (deviation of a smoothed curve from its chords is < the 5 m simplification); smoothing in `WaterNetwork` would make both one line (gameplay-engineer). (4) Scatter water cutoffs (grass / shrub / forest `WATER_SURFACE`) were not switched: the land-cover raster already keeps them out of lakes (checked on screenshots, no trees or grass in a lake); a narrow-river cutoff belongs to the riparian task (223g). Several other planners still read the hex-line river index (`FeatureRibbonPlanner.clearance_index`) for clearances. (5) Sand patches on point bars are the only beach rule; tagged beaches need data. (6) No reed meshes: "reeds" in the splat are the marshy ground only; the scatter is 223g.
