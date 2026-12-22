# ADR 0034: Water network – one hydrologically consistent model of rivers and lakes, water first, terrain second

- **Status**: proposed
- **Date**: 2026-11-28
- **Task**: follow-up of TASK-216 (river widths); replaces the river geometry of TASK-108c and the lake depth of ADR 0018 for real-data maps

## Context

Rivers will be a key tactical mechanic (crossing them), so they must look and behave like real rivers. Playtests of TASK-216 on Suwałki (hex 47,45 of the theatre) showed errors the current model cannot fix by tuning:

1. **The course is reconstructed, not real.** The importer keeps a river only as links between neighbouring 250 m hexes (`river_rows`); `FeatureRibbonPlanner` rebuilds a line through hex centres and adds noise meanders. The real OSM course is lost.
2. **Water follows the terrain instead of the terrain following the water.** Elevation is one DEM value per hex, blended between centres; valleys narrower than a hex do not exist. The channel is dug into that surface afterwards, so the water surface rose and fell with it (rivers running uphill) or cut through hills.
3. **Every lake lies on one global plane (y = 0)** with its bed at `water_elevation` -0.4 – a pit hundreds of metres deep at true scale, whatever the real lake level. River mouths end in a step or a bowl.
4. **No single source of truth.** Width, depth and banks are derived separately in the importer, the ribbon planner, `river.gdshader` and `RiverChannel`; nothing checks that they agree.

The look target (two reference frames from another game, not stored): a calm, flat, sky-reflecting water surface whose **shoreline is where the terrain cuts it**; an asymmetric valley – steep cut bank with exposed soil on the outer side of a bend, a low floodplain on the inner side; bank material by slope; a dark riparian belt of trees and scrub between water and fields; islands and side arms; bridges spanning the whole water width; from the gameplay camera the river reads at once as a barrier.

The hex grid is being removed in favour of free movement within a unit's range (ADR 0029, `continuous-space` TASK-205 … TASK-213; confirmed by the human 2026-11-28), so nothing in this model may depend on hexes.

## Decision

1. **`WaterNetwork` (`src/core/`, pure, immutable after build) is the one source of truth** for rendering and rules. It is a graph of:
   - **river reaches**: a real polyline in world metres (OSM, simplified to ~10–20 m), downstream direction, and per vertex the water width, the water-surface height, bed depth, bank height and steepness on each side, bed type and current;
   - **water bodies** (lakes, ponds, wide-river areas, islands as holes): a polygon and one surface level;
   - **junctions**: confluences, lake inflows / outflows, with the shared level;
   - **crossings**: bridges (span, deck height) and fords from OSM.
2. **Water first, terrain second.** The order of the build is: water surface profile → terrain conditioning → everything else.
   - Downstream direction = the OSM way direction (the OSM convention for `waterway`), not a guess from heights.
   - Lake level from the DEM along the shore (or OSM `ele`); a river's surface is sampled from the DEM along the real line, smoothed, forced **non-increasing downstream**, and pinned to the lake level at inflows and outflows and to the main river at confluences.
   - The terrain is then shaped by the network: channel and bed under the water, banks and floodplain beside it. Valley shape follows curvature: steep cut bank on the outer side of a bend (height from the DEM above the water), low point bar / floodplain on the inner side. Lakes are flattened to their level with a shore slope.
3. **A finer render heightfield** (~25–50 m, chunked, independent of any grid) carries the conditioned terrain. 250 m cells cannot show a valley, a cut bank or a floodplain. It is render-only data; rules that need heights read the same field.
4. **Rendering**:
   - each river reach and each water body gets its own flat water-surface mesh at its own level, wider than the channel – **the terrain defines the shoreline**; the global plane stays only for the sea. The ribbon's painted water edge goes;
   - bank material by slope and context: exposed soil / clay above ~30°, grass on gentle banks, reeds only on flat shallow banks; sand only where the data says so (beaches, point bars);
   - a riparian belt (willow, alder, reed, scrub) placed on the GPU (ADR 0033, docs/GPU_SCATTER_PATTERNS.md); fields, meadows and buildings stop before it;
   - shape from data, smoothed with curves; noise only as small bank detail seen up close, never as the meander;
   - readability: water colour and brightness contrast with every land cover from the default gameplay camera (a screenshot acceptance criterion).
5. **Validators – the ruleset.** `WaterNetwork.validate()` returns every violation with its world position; it runs in tests on every shipped map and as a devtools overlay:
   - the surface never rises downstream;
   - a tributary's surface at the confluence equals the main river's (± ε); inflow / outflow levels equal the lake's;
   - under the water the bed is at least the minimum depth below the surface; along the shoreline the bank is above it; no dry ground inside a water body, no water outside it;
   - width changes smoothly except at junctions and islands;
   - a bridge spans the whole water width with clearance above the surface;
   - water never lies on a slope (a reach's surface gradient stays below a maximum).
6. **Crossing mechanics read the same parameters** (rules to be written in the GDD by the game-designer): a unit's movement path that crosses a reach's water polygon is a crossing; its cost / possibility follows width, depth (vs the vehicle's fording depth), current and bank height / steepness on the exit side (a steep bank blocks leaving even at a ford); bridges and fords are explicit crossing points. No hex edges.
7. **Data**: the importer writes the network (polylines, polygons, attributes, bridges, fords) with the theatre and the tactical layer; Suwałki is re-imported (approved 2026-11-28). The old `river_rows` / `river_width_rows` stay readable until the hex grid goes.

## Consequences

- (+) What the player sees is what the rules compute: one model, checked by validators.
- (+) Errors are listed by the validator and the overlay instead of being found by eye.
- (+) Independent of hexes, so it survives the move to free movement.
- (−) Large: importer, core model, heightfield, terrain mesh, water meshes, riparian layer, rules. Phased (validators first, so the current errors are measured before the rewrite).
- (−) The finer heightfield costs memory and load time; it must be measured (`ChunkManager.stats()`) and stay within the 60 FPS budget.
- (−) The stop-gap of 2026-11-28 (monotone river level in `RiverChannel`) is replaced, not extended; a shallow-lake stop-gap was tried and reverted (it broke the close-camera clearance and the grass ring), so lakes stay deep pits until phase 4.

## Phases (TASK-223a … TASK-223g)

Order: 223a and 223b in parallel → 223c → 223d → 223e → 223g; 223f after 223c and TASK-208 (continuous movement).

1. TASK-223a: Validators + devtools overlay on the current data (measure).
2. TASK-223b: Importer: real polylines with flow direction, water polygons, bridges, fords, lake levels; re-import Suwałki.
3. TASK-223c: `WaterNetwork` build: surface profiles, junction levels.
4. TASK-223d: Render heightfield + terrain conditioning (channel, banks, cut bank / floodplain, lake shores).
5. TASK-223e: Rendering: per-body water meshes, bank materials, bridges.
6. TASK-223f: Crossing rules (GDD by the game-designer, then implementation) – after TASK-208 (ADR 0029).
7. TASK-223g: Riparian belt and details.

## Addendum (TASK-223g): the riparian belt

The belt of decision 4 is three new habitat codes in `VegetationMasks` (`RIPARIAN_OUTER / MID / NEAR`, painted from the `WaterNetwork` by `RiparianBelt`'s width rules: stream 5-10 m, river 15-40 m, lake 10-25 m, half along fields, none through built-up land) read by the existing GPU shrub and grass layers of ADR 0033 - two new shrub kinds (alder, tall willow, drawn with the alder tree model), no new layer and no CPU plan. Water texels (channels, polygons by scan line, data bridges) are keep-off with a half-texel-diagonal pad, and the ParcelMap pixels under the belt are erased so fields end at its outer edge. Texel size (4 m) sets the resolution of the belt edge.

## Addendum (TASK-223h): rivers join lakes

- **Importer**: an unnamed `stream` / `ditch` is kept when it comes within 30 m of a kept water polygon or a kept way (lake outlets are usually unnamed); a `tunnel=culvert` way of at most 50 m stays part of its waterway (dropping culverts cut reaches in two - the real cause of most river ends stopping 175-300 m short of a lake on Suwałki); a reach is trimmed 2 km beyond the map (joined through culverts a river can run for 100 km); chord widths come from river areas only (a lake's chord is no river width).
- **Network** (`WaterJoins`, before the profile): a reach drawn across a lake is split at the shores (the part inside is the lake's water); a reach end with no confluence within `lake_snap_m` (100 m) of a lake is extended to its shore (straight ahead, or the shortest way when that is less than half as far) and becomes an inflow / outflow. A lake whose outflow is forced above the lake's level (the water it drains into lies higher - the DEM shore level is rough) is raised to it by at most `max_lake_raise_m` (8 m) and the surface is solved again.
- **Validator**: `orphan_end` - an end within 100 m of a lake that is no confluence, not on the shore or more than 1 m off the lake level.
- **Profile**: a reach whose start lies on another reach's end continues it (no side-arm junction there); a link between two reaches whose end would lie higher than its start ends up to `link_step_m` (0.08 m) below the reach it joins.

## Addendum (TASK-223j): river shape

- **Widths** (`WaterWidths`, after the profile, so the junction list is known): a vertex whose width is measured (`WidthSource` TAG / POLYGON, kept per vertex in `Reach.width_source`) keeps it; every other vertex gets the Hack-style width of its **upstream length** (the reach so far, a chain continuation's length before it, every tributary above it entering over 60 m, a lake outflow starting at 4 km), a table in `WaterNetworkSettings` clamped by class (ditches stay 2 m), times a deterministic hash noise (+-15 %, 180 m wavelength) and up to +20 % in a bend (symmetric: the centre line is never moved, so the outer-bank / point-bar asymmetry is not modelled).
- **Mouths**: a tributary is trimmed to the bank of the reach it joins (never more than `join_m` from its line, so `orphan_end` holds) and flares to 1.4 x over its last 2 widths (a vertex is inserted where the flare starts); a reach into / out of a lake flares the same over 3 widths; ditches do not flare. Junction positions follow the trimmed end.
- **Taper is render-only**: a source start and a dead end (no junction at the end) taper to 20 % of their width over 3 widths and fade out in `WaterSurfaces.reach_plan` (so `width_jump` on the data stays clean); `WaterField` reads the same plan, stamps reaches at least 1.1 m half width (just over half a texel; was 1.5) and stamps narrower tapering vertices as they are, so a ditch is no longer painted 3 m wide and its end has no cap.

## Addendum (2026-11-30, playtest): narrow channels are painted, not meshed

- **Problem**: the near terrain mesh (4.5 m vertices) cannot hold a channel narrower than about two mesh steps. A vertex in the bed of a 2 m ditch pulled a trough ~9 m wide, and the flat surface strip of the data width hung over it as a straight dark band above a lighter, ground-following one.
- **Terrain**: `WaterTerrain.drawn_height_at` lifts a vertex in the water of a channel narrower than `WaterTerrainSettings.bed_min_steps` (2) mesh steps to the surface. With the bank vertices already lowered to it, the drawn ground lies at the water level across the channel (no bed on the mesh). Wider channels keep their bed.
- **Rendering** (amends decision 4): such a reach (never as wide as `bed_min_steps` near steps, ~9 m, anywhere: ditches and streams) gets **no surface mesh** (`WaterSurfaces.draws_surface`). Its water is only the terrain shader's paint along the smooth `WaterField` outline. Ripples, flow, glint and the bank reflection stay on wider rivers and lakes. A wide reach continuing from a narrow one does not fade in at the join.

## Addendum (2026-11-30, playtest, TASK-229): mouths are bays of the lake

- **Problem**: a narrow reach entering a lake ended in a straight strip with a hard end at the shoreline, sharp shore corners and a colour cut at the shore (river colours against lake colours).
- **Geometry** (`WaterMouths`, last step of `WaterNetwork.build`): every reach end on a lake (inflow / outflow) is a `WaterNetwork.Mouth`. The lake's outer ring gets a funnel bay along the reach's last `mouth_funnel_widths` widths (min `mouth_funnel_min_m`, max `mouth_funnel_max_share` of the reach), the reach's width at the tip, `mouth_share` x it at the shore, widening quadratically (a trumpet); its corners with the shore are rounded by a local morphological closing (grow, shrink by `mouth_fillet_share` x the mouth half width, kept within a disc round the mouth). The bay is the lake's own water, so the lake ground, mesh, shore field (reeds), plant keep-off and forest mask follow without special cases. A reach's segments in its funnel lie inside the lake; the reach surface is not flattened there (it would break `max_gradient`), but a narrow channel lifted to its surface on the near mesh is capped at the lake level inside a lake.
- **Colour**: the reach strip carries the lake's share per vertex (0 at the tip, 1 at the shore) and fades out from 0.35; the lake mesh and the ground's painted water read `WaterField`'s mouth raster (RGBA8, 8 m: premultiplied share, weight, marsh). Colour, sky and glint blend from the reach's to the lake's.
- **Marsh**: `WaterMouths.marsh_of` (noisy disc round the funnel's middle): wet sedge / mud ground in the terrain shader, BANK habitat (reeds, no alder carr), no forest or open-country trees in its open core (`OPEN_MARSH`). Marsh reeds within a lake's shore band count as lake reeds (drawn by the far-reaching lake reed bands). The reach channel is kept free of lake reeds and lilies (`ShoreField`).
- Confluences of two reaches keep the TASK-223j flare.
- **Playtest fix (same day)**: a wide river got a 170 m funnel with a 190 m mouth and the mouth raster painted river colour on the lake beside it in 8 m blocks. The funnel is capped (`mouth_funnel_max_m` 60 m, `mouth_extra_max_m` 15 m a side), and the raster's lake share rises to 1 across the funnel's edge (`WaterMouths.funnel_half`). Where the coarse mesh stands above a lake inside its outline (the bay's corners), the ground's painted lake now mirrors the same sky as the lake mesh (emission with the water's sky colour, fresnel and reach sky share), so it is no darker patch; and by a lake the land takes the lake's low shore even beside a river's higher bank.
- **Playtest fix 2 (systemic)**: (a) a bay never reaches into another water body (its added parts are clipped by every other lake and river area, `WaterMouths._off_other_water`): it floated at its lake's level over the lower water there. (b) `WaterTerrain._lake` takes each body's own nearest edge: the sign of another body's edge says nothing about `p`, so a point in one body's water next to another body's shore was land (+0.3 m bank inside the lake). In the water of several bodies the ground is the lowest of their beds. (c) A river area of the data is river water as a whole in `WaterField` (its bed is carved over its whole outline, but only the reach's strip was drawn: a bare bed beside the reach where the line runs off the polygon's middle).
- **Playtest fix 3: data normalisation** (`WaterNormalize`, in `WaterNetwork.build` right after the bodies are read and smoothed, so every map and every re-import gets it; the data files stay as imported). The OSM polygons overlap: on the Suwalki theatre 8 lake pairs share 2.7 km2 (3 with levels 0.3 m+ apart), 3 river-area pairs and 3 lake / river-area pairs overlap. Overlapping lakes are one lake (union, level and id of the largest; an island stays land unless another of them covers it), overlapping river areas are one area, a river area is cut by every lake. Theatre build with it: 17 s, 240 MB. Also `WaterTerrain._lake`: the body a shore cell lies in always counts (edges are indexed by their bounding box grown by the band, so a long straight shore of another lake lands in cells deep inside a lake; only that far edge was weighed and the ground stayed the raw DEM: a block standing out of the water). Not normalised yet: 23 raw rings cross themselves (resolving them by a Clipper offset exploded on this data: a 30-point ring gave 6760 pieces), left for a follow-up.

## Addendum (TASK-226a): the network over the map and its ring

- On an authored map inside a theatre layer the one network covers the map **and the view's whole ring** (`WaterTerrainSettings.ring_margin_units` 21 = MapView.EXTENT 6 + BACKDROP_WIDTH 14 + 1), not a second ring-only model: `MapRing` (core; `HexGrid.ring()`, set by `Scenario` for a theatre cut and by `ImportedMap.to_grid`) holds the off-map tiles' real heights (the theatre layer read at the map's off-map tile centres – the same cut, shift and sum as the view's `TheatreMargin` / `RingSurface`) and the water of map + ring; `RenderHeightfield` takes those heights (no clamped edge tile) and `WaterTerrain.for_grid_ring` builds the network on it. Without a ring (generated maps) it is `for_grid`.
- Water of the ring: on a theatre cut the layer's water gathered over the ring; on an imported map the map's own water (its import keeps the reaches 2 km past the map and every polygon touching it) plus the layer's polygons that touch neither the map nor one of the map's polygons (the two imports have different ids and filters). Reaches that never cross the map are dropped (rivers wholly beyond the map get none); lakes are kept everywhere; river-area polygons only on a kept reach or touching the map; bridges and fords only within `Scenario.WATER_MARGIN_M` (where the roads are). A reach cut by the ring's box starts at its first measured width (WaterWidths would give it the width of a river with no upstream length).
- Inside the map the water changes on purpose only within ~600 m of the map's edge (the DEM past the edge is real now) and along water that crosses the edge or is joined to it (its surface is solved over its whole length on the real DEM; on the Suwalki theatre cut the main river's surface at the border drops ~10 m to the level of the river area it flows through). Elsewhere it is bit-identical. Rules never read it.
- Cost (TASK-226a measurements): the build grows with the area (about four times) and the ring's lakes – on the Suwalki battle map ~1.1 s → ~2.9 s, memory 2.75 → 9.4 MB (heightfield 0.37 → 1.33 MB). The view (TASK-226b) should build it on a worker.
