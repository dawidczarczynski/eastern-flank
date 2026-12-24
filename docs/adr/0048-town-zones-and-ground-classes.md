# ADR 0048: Town zones and ground classes baked into the layer chunks

- **Status**: accepted (2026-12-24; scope and zones decided by the human in the interview of TASK-274a)
- **Date**: 2026-12-24
- **Task**: TASK-274a (data); TASK-274e draws it, TASK-274b, c, d, f build on it. Extends ADR 0028 and ADR 0043.

## Context

The land cover knows only "urban" for a whole built-up area, so town ground is a random mix that reads as mud. The game needs to know, for every few metres, what the ground is (setts, slabs, asphalt, lawn ...) and what part of the town it is in. The human decided: baked at import, six town zones plus a light village version, all OSM town area polygons, trodden ground only on OSM footpaths, look only (no rule, AI or balance reads it).

## Decision

1. **Storage.** `TacticalChunk.town` is a `TownData` sub-resource (null in old layers and in chunks without a settlement). `TownGround` (pure, immutable once made) reads it for a layer cut and for an imported map inside a layer (`RegionBuildings.home_of`), so both battles share one bake.
2. **Grid.** A class byte per 4 m cell and a zone byte per 32 m cell, on the grid of the land-cover raster (4 x 4 class cells per 16 m cover cell), in 256 m blocks. Only blocks with a settlement are stored, each in exactly one chunk: the one whose cover window holds the block's north-west cover cell.
3. **Format.** Segments of 8 x 8 blocks (2 km) compressed separately, with an index ("TGZ1"): a cut decodes only the segments it touches, not a whole 32 km chunk. Area polygons are one block ("TGA1", as `BGZ1` of ADR 0043). Both decode on first read behind a mutex. `problem()` checks the index only; `check_all()` decodes everything and is what `tools/layer_to_res.sh` runs before it stores a chunk.
4. **Ids** (append-only). Classes: 1 setts, 2 slabs, 3 asphalt, 4 gravel, 5 lawn, 6 rough grass, 7 scrub ground, 8 trodden earth. Zones: 1 old town, 2 inner city, 3 block estate, 4 detached houses, 5 outskirts, 6 wasteland, 7 village, 8 large village. 0 is "no town ground". Area kinds and surfaces are indices into `data/map/town_ground.tres`.
5. **Rules in one file.** `data/map/town_ground.tres` (`TownGroundRules`) holds the thresholds, shares and tables; the importer parses it. A changed number needs a re-bake. Fixed in `tools/import_map_town.py`, because they belong to the grid: the coverage window (5 x 5 zone cells = 160 m), "half of a zone cell" for land cover and land use, one zone cell (32 m) of built-up land around a footprint, and the 16 m patches of the fill.
6. **Settlements.** Built-up 32 m cells (half URBAN cover, or a footprint in the cell or one of its 8 neighbours), joined 8-connected; at least 3 buildings or any URBAN cover. A `place=city|town` node within 500 m makes it a town; without any place node 100 ha do. Cells beyond the town's reach and nearer to a village node are village, one row per such node.
7. **Zone of a town cell, first match**: old town (the centre square, or near the centre and dense), outskirts (half industrial / railway / garages / allotments), wasteland (half brownfield / scrub / landfill, or no building within two cells), block estate (half of the footprint area in the 160 m window is blocks), inner city (near and dense), else detached houses.
8. **Ground, later wins**: the zone's fill (an integer hash per 16 m patch), the strip around the footprints (exact distance of the cell centre), the area polygons (the smallest, then the lower OSM id; a `surface` tag overrides the kind), trodden OSM footpaths **on soft ground only** (a path does not turn slabs or setts into earth), then the land cover: forest and water always give 0, marsh, field and orchard give 0 outside a polygon. Roads are not in the raster.
9. **Bare-earth surfaces of polygons are gravel** (`surface=ground|dirt|sand` on a car park): trodden earth stays reserved for the footpaths and the village yards.
10. **Source.** `tools/osm_pbf.py areas` makes `ta1_*` tiles from the Geofabrik extracts (Overpass has banned this machine, ADR 0043). Cover and buildings come from the committed chunks (`tools/layer_dump.sh`), so nothing else of the layer is rebuilt.

## Size and time (Suwalki theatre, extracts of 2026-12-23T21:21:27Z)

- `data/maps/suwalki_tactical`: 113 781 358 -> 157 324 466 bytes (**+43.5 MB**; raster 30.8 MB, polygons 11.4 MB). 331 943 blocks in 120 of 121 chunks, the largest raster 0.94 MB. The other fields of all 121 chunks equal the ones before.
- 10 cities, 317 towns, 3 308 large villages, 89 469 villages (every farm group of three buildings is one); 309 216 stored polygons (one on a chunk border counts in each).
- 11 736 cycle path ways, 126 (1.1 %) not in the committed roads (the extract is two weeks newer).
- Tiles 7.3 min (319 MB, 1.0 GB of memory), bake 7.6 min on 4 cores (2.3 GB per process, mostly shared).
- Reading the Suwalki contact cut with its 500 m margin: 786 blocks in about 23 ms.

## Consequences

- The areas are newer than the committed buildings and cover: a new estate can have polygons but no footprints.
- Open land inside a town that is neither URBAN nor within one cell of a footprint (river meadows, the middle of a large park outside a residential area) belongs to no settlement and keeps today's look.
- A detached part of a town without its own place node is a village when it is under 100 ha.
- A post-war block of four levels beside the old centre counts as block estate, because that rule comes before the inner city.
- If the building or cover data is imported again, the bake must be run again after it.

## Addendum: drawing the classes (TASK-274e, 2026-12-24)

1. **One texture, read in the shared ground material.** The classes of the battle, its margin and the ring go into one R8 texture at 4 m (contact battle 4 544 x 3 648, 16.6 MB) read per pixel in `ground_surface`: no meshes, no draws, and the far macro bake shows the same ground. A paged or indirected texture would save about 10 MB for an extra fetch per pixel.
2. **A coarse texture for the early exit.** One linear fetch at 32 m tells a pixel that no class is near. Without it the four class fetches cost 0.1–0.5 ms on views without a town.
3. **Colour is data, the scan gives only the pattern.** Every class has a mean colour in `town_look.tres`; the scan is tinted to it. A new scan does not shift the palette.
4. **Field parcels win over the green classes, hard ground wins over the parcels**: parcels are erased under classes 1–4 and drawn over 5–8.
