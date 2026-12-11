# TASK-202: Real-scale roads, tracks and paths – class, width, surface, edges

- **Status**: done
- **Layers**: importer (`tools/import_map.py`, python tests) + data (`RoadGeometry` sub-resource of `ImportedMap` / `TacticalChunk`, `RoadStyles` in `data/visuals/`) + presentation (road ribbons from polylines, `assets/shaders/road.gdshader`)
- **Depends on**: TASK-134 (soft: TASK-216, TASK-199b)
- **Sections**: ARCHITECTURE "Terrain rendering" (road ribbon bullet), "Two layers" (tactical layer); ADR 0034 (water geometry model to copy); look reference (TASK-190); read in code: `water_geometry.gd`, `region_water.gd`, `feature_ribbon_planner.gd`, `feature_ribbons.gd`, `road.gdshader`, `water_bridges.gd`, `imported_map.gd`, `tactical_layer.gd`, `tactical_chunk.gd`
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Roads are drawn from their real course in OpenStreetMap, not from hex links, and read like the reference at real scale: a village road is a few metres of asphalt, a field track is gravel or two dirt ruts with a grassy middle, a main road has a centre line, a motorway / expressway is two carriageways – with the right width in metres, soft verges and clean junctions.

## Decisions

### 2026-12-10 rescope (human): no hexes in drawing

- **Hexes do not exist when the map is drawn.** Roads get real geometry like the water (TASK-223b `WaterGeometry`): the importer keeps every OSM road way as a polyline with its class, surface and width; the battle draws road ribbons from these polylines. The hex road link masks (`HexGrid.road_links`) stay untouched only because today's movement rules read them; they are removed with the hexes (TASK-213) and are not extended. No road data is tied to movement in this task (TASK-133 reads the road geometry later, in the continuous `NavGrid`).
- **Drop the per-tile road style byte** built in the first pass (`HexGrid.road_style` / `set_road_style`, `ImportedMap.road_style_rows`, `TacticalChunk.road_style`, `TacticalLayer.road_style_at`, importer `tile_road_styles`). Keep the tag -> class / surface mapping (`road_style_byte`) and the look data (`RoadStyles` / `RoadClassStyle`, `data/visuals/road_styles.tres`).
- Storage: a `RoadGeometry` Resource (src/core/data/), sub-resource `roads` of `ImportedMap` and `TacticalChunk`, written by `tools/import_map.py` like `WaterGeometry`: runs of points in metres in the `ImportedMap.sample` frame (one decimal), per run the OSM way id, class id, surface id, width in metres (+ where it came from: tag / lanes / class default), flags (bridge, tunnel, oneway / carriageway), OSM `layer`; in a layer chunk only the runs that touch the chunk, with the run's start index in the whole way so neighbouring chunks rebuild one way (same scheme as reaches). Maps / chunks without `roads` keep today's hex ribbon (no re-import needed to load).
- Width: `width` tag (metres, clamped 1.5–30) > `lanes` × 3.5 m > class default. Motorway / trunk carriageways are separate OSM ways (oneway) – each drawn as its own ribbon, so dual carriageways with the gap between them come out of the data; a non-oneway trunk is one road.
- Classes and surfaces as before (class ids motorway/trunk 1, primary 2, secondary/tertiary 3, residential/unclassified 4, service/track 5, path/footway/cycleway 6; `*_link` = parent class; surfaces asphalt 1 / gravel 2 / dirt 3; no tag -> class default). Default widths (carriageway, m): motorway / trunk carriageway 7.5, primary 8.5, secondary / tertiary 5, residential 4.5, service / track 3, path 1.5 (data, not code).
- Drawing: the new look exists only on the `true` VisualScale preset and only when the map has `roads`; otherwise today's 5 m gravel hex ribbon, byte-identical (test). No new draw calls: the road ribbon mesh(es) and material of today, per-vertex data + shader parameters.
- Junctions come from the real shared OSM nodes; where two ribbons overlap the lower class is lifted by the ROAD_LIFT step (or the pieces merge) – no coplanar overlap. Ends get a cap inside the verge.
- Bridges: the road ribbon meets the existing water bridges (`WaterBridges` / `Bridges`); the bridge positions and models are unchanged by this task.
- Markings, ruts and grassy centres as before: centre line dashed 3 m / 6 m on secondary, solid on primary; motorway carriageways get edge lines, no centre line; ruts ±0.3 × width on dirt tracks, grassy centre 0.8 m by a hash of the way id / position < 0.4 (no `GameState.rng`, deterministic).
- Local roads for the tactical layer (human 2026-12-10): the layer import reads a new set of Overpass road tiles `rd1_*` (same 0.5° grid as `lu1`) besides the `op1` major roads; they feed only the road geometry, never the hex links. `data/maps/suwalki.tres` has all roads of its own query.
- Re-import `suwalki.tres` and `suwalki_tactical/` offline. The operational theatre (`suwalki_theatre.tres`) stores no road geometry (2026-12-11: it tripled the file past its size / load budget and nothing draws it there; battles cut their roads from the layer).

### 2026-11-23 (kept where not replaced above)

- ONE task; out of scope: close-up pebbles / cracks and puddles (follow-up); skid marks stay with TASK-058.
- Verge 1.5 m each side on asphalt, 1 m on tracks; widths and colours live in `data/`.
- Frame time within 0.3 ms of before on `true`.

## Acceptance criteria (testable)

- [ ] Importer (python tests): every `highway` way becomes one run with class / surface per the tables, `_link` = parent class, unknown -> 0; width from `width` > `lanes` > class default; bridge / tunnel / oneway / layer flags; chunk runs share vertices and rebuild the whole way; same input twice -> identical output.
- [ ] The per-tile road style byte is gone (grid, `ImportedMap`, `TacticalChunk`, `TacticalLayer`, importer) and the fixtures carry `roads` instead.
- [ ] Loader: `RoadGeometry` round-trips through `ImportedMap` and `TacticalChunk`; a map / chunk without `roads` loads and draws the old hex ribbon; `TacticalLayer` cuts give the roads of the cut region in the cut's frame (like `RegionWater`).
- [ ] Planner on `true` with `roads`: centrelines follow the OSM points (no hex-side midpoints); ribbon width per run equals the data width (via `MapScale`); the surface tag overrides the class default.
- [ ] Verge widths per class; marking segments only on primary / secondary / motorway (dashed 3 m / 6 m on secondary); two oneway motorway ways give two ribbons with a gap.
- [ ] Dirt tracks: rut pair at ±0.3 × width and, by hash < 0.4, a grassy centre; same map twice -> identical planner output.
- [ ] Ribbon edges within 0.1 m of the drawn terrain on a 15 % slope fixture (TASK-134); shader edge alpha reaches 0 at the verge outer edge.
- [ ] At a T-junction and a crossing of two classes no overlapping coplanar quads; a dead end has a cap inside the verge.
- [ ] Bridges: the bridge sites / models on a fixture are identical before and after; the road ribbon is continuous onto the bridge ends.
- [ ] `balanced` preset and maps without `roads`: planner output byte-identical to before (test).
- [ ] Re-import of `suwalki.tres` and the tactical layer: hex road links unchanged; road runs present; counts per class in Implementation notes.
- [ ] Before / after screenshots (`tools/side_by_side.sh`, one image per view) at camera distance 0.4 / 1.2 / 5 for a village road, a field track, a forest track and a main road / expressway, Read and compared with the look reference (TASK-190); deviations stated.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0, recorded (`--record`, `docs/perf/history.csv`), table rows in Implementation notes.

## Playtest (for the human)

1. `tools/run.sh --scenario=suwalki_battle` on the `true` scale: village roads are narrow asphalt, main roads wider with a centre line, field and forest tracks are gravel or dirt with ruts, some with a grass middle; edges are soft.
2. Follow a road over hills and through a junction and over a bridge: no floating or sunken edges, no z-fighting flicker, bridges look as before.
3. Find the S61 / a main road: two carriageways where OSM has two ways, centre line on single main roads.
4. Switch to the default scale: roads look exactly as before.

## Player manual

docs/MANUAL.md "Roads and rivers": on the true-size scale a road's look follows its class – wide asphalt with a centre line for main roads, narrow asphalt in villages, gravel or dirt tracks with ruts and grassy middles, thin earth paths; roads follow their real course and motorways / expressways have two carriageways; the default scale keeps the single gravel road look. No rule or movement change.

## GDD

No rule changes – GDD stays untouched (roads still only give the existing movement bonus by link).

## Out of scope

- Close-up pebbles / cracks detail and puddle patches (possible follow-up); skid marks (TASK-058).
- Traffic; bridge models; railway detail; per-link class inside one tile; movement rules by road class.

## Implementation notes

- **Rescope 2026-12-10** (human): the first per-hex design (road style byte per tile, hex-link ribbons) was dropped mid-task – hexes do not exist in drawing. Roads are real OSM polylines (`RoadGeometry`, like `WaterGeometry`); the hex road links are untouched (movement only, removed with TASK-213).
- **Data**: `RoadGeometry` (runs of points, way id, start index, class, surface, width + source, flags bridge / tunnel / oneway, OSM layer; `merged_way`), sub-resource `roads` of `ImportedMap` / `TacticalChunk`; `RegionRoads.cut` gives a tactical-layer cut its roads (wired in `Scenario._build_map` beside `RegionWater`). `HexGrid.roads()` / `set_roads` / `set_roads_source` / `roads_version`. Look data `RoadStyles` / `RoadClassStyle` in `data/visuals/road_styles.tres` (widths, verges, markings incl. motorway edge lines, colours, ruts, grassy centre hashed by way id + 80 m stretch).
- **Importer**: `tools/import_map_roads.py` (Douglas-Peucker 1 m tactical / 2 m layer, way ends and shared nodes exact, `oneway=-1` reversed; width `width` > `lanes` × 3.5 > class default). The layer reads new Overpass road tiles `rd1_*` (72 tiles, local roads down to paths) besides `op1`; they never feed the hex links. The operational theatre stores no road geometry (it tripled `suwalki_theatre.tres` past its size / load budget and nothing draws it there).
- **Re-imports**: `suwalki.tres` 240 runs / 115.6 km (class 3: 16, 4: 64, 5: 160; no main roads in the Szurpiły box – DW655 is the biggest; its cached query has no service / path). `suwalki_tactical/` 853 173 runs / 246 860 km (class 1: 11 038, 2: 17 590, 3: 44 638, 4: 119 294, 5: 459 744, 6: 200 869); hex, cover, colour and water planes byte-identical in all 121 chunks. The contact battle cut gets 6 717 runs (all classes incl. motorway) in 215 ms. **The layer grew 63.5 → 190 MB of text** – left uncommitted for the human to decide (commit as is, or a compressed binary road format first).
- **Drawing** (`true` preset + map with roads only; `balanced` and old data byte-identical, tested): `RoadRibbons` builds one `Roads` mesh (one material, no new draw call) from the polylines, sections ≤ 4 m, draped within 0.1 m on the 15 % slope fixture; `road.gdshader` `real_roads` branch: Poly Haven asphalt_04 scan (CC0, 4 m, albedo + roughness) on mid-dark asphalt with lighter wheel paths and patches, gravel shoulder, centre / edge lines; tracks beige-brown gravel / earth with ruts (all unpaved class-5 tracks) and a hashed grassy middle, noise-ragged edges; junctions: higher class drawn last and lifted per rank; dead-end caps; ribbons end on the existing bridge decks. Build: suwalki.tres 30 776 sections in 567 ms (timing test 24 300 sections < 1.5 s).
- **Plants off roads**: forest, shrubs, grass and crops already read road clearance through `FeatureRibbonPlanner` (keep-off masks), which now returns the polylines on `true` (carriageway + verge + 3 m); avenues stand past the verge, not along paths (class 6).
- **Not done / deviations**: the asphalt normal map is not used (the ribbon has no tangents); service roads share class 5 with tracks (3 m, not 3.5 m); tertiary shares class 3 (dashed line); no screenshot of a layer-cut battle (`tools/screenshot.sh` supports only `default_battle` / `suwalki_battle`) – the cut was verified headless; the theatre staff map look is unchanged.
- **Frame suite** (RX 580, HIGH, recorded): default_battle overview 6.71 ms / 303 draws; suwalki overview 8.03 / 368, mid 12.85 / 636, shore 11.84 / 629, in_forest 13.54 / 576, crop_field 12.54 / 475, first_fight 13.32 / 624, stress 15.64 / 810 – every avg within −0.5…+0.1 ms of before, draws ±2, no new compiles. `first_fight` hitch (one frame, 16–38 ms) failed `--compare` in most runs; it is **not this task's**: on the parent commit a46cd75 (worktree) the same view hit 34.7 / 36.7 / 37.1 / 37.05 ms in 4 of 6 runs (recorded 16.2 ms was a lucky run).
- **Screenshots**: before / after pairs `.screenshots/compare/TASK202_<village|field|forest|main>_<0.4|1.2|5>.png` (Szurpiły map, `true`).
- **Playtest feedback 2026-12-11** (human: roads too angular; junctions need rules):
  - **Rounded bends** (`RoadCurves`): every bend vertex of a run is a circular fillet of the class's `curve_radius_m` (`road_styles.tres`: trunk 300, primary 150, secondary 60, residential 20, track 15, path 8 m), at most half of each segment, arc steps ≤ 0.1 rad; junction vertices (a node another run passes) stay sharp; two run ends alone (one road split into two OSM ways) are rounded across the joint and meet on the arc middle. `RoadRibbons.courses` (cached per grid / roads_version) feeds both the drawn ribbon and `plan` (plant clearance, tree lines, bridge sites).
  - **Junction rules** (`RoadJunctions`, header lists them): (1) a junction is a node with ≥ 3 arms; (2) through road = the straightest pair of top-rank arms ≥ 135° apart unless a second disjoint pair exists – drawn unbroken with markings, two runs ending there share one mitre; (3) minor arms stop at their kerb returns (arc of the lower class's `corner_radius_m`: trunk 15, primary 12, secondary 9, residential 6, track 4, path 1.5 m), the mouth between them and the through carriageway is one patch of the best minor surface, lifted one rank above the through road, 0.3 m into its carriageway, covering its verge; (4) no through road (crossing of equals, fork): all arms cut, one pad patch above all; (5) patches have no markings / ruts / wheel paths (CUSTOM1.w = 1 in `road.gdshader`), verge only along outer edges; (6) an arm < 25° from its neighbour (slip road) meets it in a straight taper to the gore nose. (7) arms leaving a node along the same line (within 2°, overlapping ways) are one arm. Repeated consecutive vertices (in the data, and where two fillets meet on a segment middle) are dropped – they made false junctions and mitre spikes. Grade-separated crossings share no OSM node and are left alone. Suwałki map: 233 junction patches, mesh build 0.9 s headless. Screenshots: `.screenshots/compare/JCT_<village_cross|secondary_mouth|straight_road>_<0.15|0.4>.png` (before = HEAD 1df0626) and `JCT_<village|field|forest|main>_<0.4|1.2|5>.png`.
  - **Windows mirror was stale**: the shared render mirror held the pre-TASK-202 versions of 19 source files and `suwalki.tres` with newer mtimes (left by the TASK-202 before-render from a worktree), so incremental syncs never replaced them and every Windows render / perf run since drew the old hex ribbon. Fixed by copying the differing files; worktree renders now use their own `WINDOWS_MIRROR`.
  - **Frame suite** (RX 580, HIGH, recorded, first run with the real roads really drawn): default_battle overview 6.81 ms / 303 draws; suwalki overview 8.26 / 369, mid 13.09 / 634, shore 12.18 / 627, in_forest 14.06 / 576, crop_field 12.84 / 475, first_fight 13.86 / 621, stress 15.89 / 826 – `--compare` exit 0, +0.1…+0.4 ms against the rows recorded with the stale mirror (that is TASK-202's ribbon itself, not only this change), no new compiles.
  - **Layer size** (human 2026-12-11: compress): layer chunks store the roads as one `packed` zlib block (`RoadGeometry.packed`, `import_map_roads.pack_runs`: int32 decimetre steps per run, run fields in binary); `data/maps/suwalki_tactical/` 190.6 → 96.2 MB (63.5 MB before roads); converted from the text chunks with every field checked equal (885 489 runs, 4 851 378 points read back by Godot); decoding the densest chunk takes 31 ms. Small maps (`suwalki.tres`) keep the text arrays. Second step (human: compress more): the chunks' water vertex arrays packed the same way (`WaterGeometry.packed`, `import_map_water.pack_geometry`), 96.2 → 84.9 MB; 119 chunks converted with every value checked (197 921 reach and 504 917 ring points read back by Godot). What is left is already binary: roads 32.6 MB, land cover 24.7 MB, colour JPEGs 19.6 MB (base64 in the text `.tres`).
  - Not done: viaducts / overpasses are still drawn flat on the ground (OSM has `bridge=yes` + `layer` on the upper way, already in `RoadGeometry`) – proposed as a follow-up task.
