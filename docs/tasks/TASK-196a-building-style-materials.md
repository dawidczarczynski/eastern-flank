# TASK-196a: Building style rules and wall / roof materials

- **Status**: done
- **Layers**: presentation (`BuildingStyle`, building shaders, texture array), data
- **Depends on**: TASK-194a, TASK-194b, TASK-195a
- **Sections**: ADR 0043 (decision 6), ADR 0025, ADR 0039, docs/GPU_SCATTER_PATTERNS.md; no GDD section
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Buildings get real wall and roof materials chosen by rules from type, era, region and a footprint hash, instead of flat palette colours: a village reads as one region's style and each house still differs.

## Acceptance criteria (testable)

- [ ] Style rules are data in `data/buildings/*.tres` (class beside `building_defaults.gd`): per type (house, farm, barn, apartments, industrial, silo, shed) a wall pool, a roof pool, floor height, per-era weights (pre-war, 1960-89, post-2000) and colour jitter; the era-dependent window grid, door rule and plinth are 196b.
- [ ] Wall pool entries: plaster (regional palette, tints from one base layer), brick, wood, concrete panel, sheet metal; roof pool: red clay tile, grey cement tile, bitumen, asbestos-cement, sheet metal.
- [ ] Pure `BuildingStyle.pick(tags, footprint_hash) -> params` (no Node): same tags and hash give identical params in 2 calls and across 2 processes.
- [ ] Spread over 1 000 hashed houses: every wall and roof pool entry of type house is picked at least once; no entry exceeds its weight by more than 5 percentage points.
- [ ] OSM overrides: `building:material=brick` always yields brick, `roof:colour` picks the nearest roof entry, `start_date` selects the era (1950 -> pre-war, 1975 -> 1960-89, 2010 -> post-2000) and beats the hash.
- [ ] Era without `start_date`: per-type era weights hashed per building plus a coarse-cell (settlement) hash bias; within one 500 m cell at least 60 % of 200 houses share the dominant era; over 1 000 houses across cells all three eras occur.
- [ ] One texture array, 1024 px, albedo + normal + roughness, mipmapped and compressed, 12-16 layers (plaster base, brick, wood, concrete panel, sheet metal, clay tile, cement tile, bitumen, asbestos-cement); a test loads it and checks layer count and mip count; memory in MB recorded in Implementation notes.
- [ ] Only CC0 / CC-BY assets (ambientCG / Poly Haven), each credited in `assets/third_party/credits.json` with licence and URL (ADR 0039); a test checks every layer source has an entry.
- [ ] Texture scale in real metres through `MapScale`: a brick layer repeats every 1.0 m (data value), a roof tile layer every 0.4 m along the slope; no UV stretch on gables (same metre scale on both axes, walls use CUSTOM0 uv = metres).
- [ ] Style picks run on the planning worker (a few hash lookups per building) and travel as per-vertex / instance custom data; no per-building texture; the slowest LOD0 job stays <= 50 ms.
- [ ] `building_body.gdshaderinc` / LOD0 / LOD1 sample wall and roof layers (albedo, normal, roughness); roofs get a tile or sheet pattern in metres, ridge and edge trim and a lighter sun side; LOD1 uses material only; far silhouette uses the style's average colour (flat).
- [ ] `BuildingPalette` stays the fallback and far-LOD colour source (details, plates); a building without a style entry still renders with palette colours; only the `true` VisualScale preset changes.
- [ ] Material detail fades in between ~60 m and ~120 m (mip bias plus fade to the average colour): shader constants checked by a test, no texture swimming.
- [ ] Budget: <= 0.4 ms more than flat-shaded buildings at suwalki_town/town and suwalki/village, draw calls +0 (same batches).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [ ] Before/after screenshots via `tools/side_by_side.sh` (village 0.4 / 1.2 / 5, block estate 1.2) Read against docs/design/look_references.md; `tools/readme_screenshot.sh` refreshed.

## Playtest (for the human)

1. Fly over villages and Suwałki: houses differ but share one regional style; roofs red / grey / dark; blocks look like concrete.
2. Zoom from far to ~100 m: material detail fades in without swimming textures.

## Player manual

None.

## Out of scope

- Windows, doors, plinth, weathering (TASK-196b); interiors; landmark buildings (TASK-197); weather and seasons.

## Assumptions

- Plaster tints come from a hash-derived tint of one base layer, not extra layers.
- Region palette: Poland (Podlasie / Mazovia) and Lithuania (Suwałki Gap) variants if cheap, else one shared Central-European palette.

## Implementation notes

- **Style data**: `BuildingStyleData` (`src/core/data/building_style_data.gd`, `data/buildings/building_styles.tres`): 14 texture layers with their real repeat in metres, 5 wall kinds (plaster with a 7-colour regional palette, brick, wood, concrete panel, sheet metal) and 5 roof kinds (clay tile, cement tile, bitumen, asbestos-cement, sheet metal), each with one or more layer variants and a palette of target (average) colours; 7 types (house, farm, barn, apartments, industrial, silo, shed) with OSM `building=*` names and BuildingDefaults classes, floor height, colour jitter, era weights and per-era wall / roof weights; `building:material` / `roof:material` aliases; `flat_roof_kinds`. `prepare()` builds the hot-path tables once (cumulative shares, alias maps, linear palettes), so the worker reads them without locks. One shared Central-European palette (no PL / LT split).
- **Pick**: `BuildingStyle.pick(tags, footprint_hash)` (pure, static) and `vertex_colours(...)` (the worker path: no Dictionary, no strings built) share `_resolve`: 3 hashes of the id give every draw. Order: `start_year` -> era (1960 / 1990 cuts), else the type's era weights with the 500 m cell's dominant era x10; `building:material` -> wall kind; `roof:material`, else `roof:colour` -> nearest roof kind palette entry (the tagged colour itself is kept); flat roofs only draw `flat_roof_kinds`. Cross-process determinism: a test compares against values recorded in another process.
- **Meshes**: `BuildingMeshes._colours` puts the style's target colour into COLOR.rgb and the layer index into COLOR.a (255 = flat: details, plates, far silhouette, no style data -> `BuildingPalette` as before). UV is already metres (BuildingMass, walls along x height, roofs in their plane), so the shader divides by `layer_repeat_m`: same scale on both axes, no gable stretch. The slowest LOD0 job of the densest town tile: 40.4 ms (was 39-40 ms), LOD1 27.8 ms.
- **Textures**: 14 CC0 ambientCG sets (credits.json, test checks every file), packed by `tools/build_building_textures.sh` into `assets/textures/buildings/building_textures.res` (`BuildingTextures`: images, the two `Texture2DArray`s are created at load, since a headless-built array cannot be saved): albedo + roughness in A (DXT5), normal RG (RGTC), 1024 px, 11 mips, **37.3 MB** of video memory.
- **Shader** (`building_body.gdshaderinc`): LOD0 albedo detail (texture / its own average x vertex colour, so the far colour equals the near average), roughness, normal (derivative tangent frame, the meshes have no tangents); LOD1 albedo + roughness only; LOD2 flat style colour. Roofs: darker ridge band (0.18 m), +10 % on the sun side. Detail fades 60 -> 120 m with mip bias up to 4 (test compares the shader constants with `BuildingStyle.FADE_*`). Same materials, same batches: draw calls unchanged.
- **Frame suite** (RX 580, 1920x1061, HIGH/fsr2_quality, warm; recorded 3f9a4a3+dirty), avg ms vs the last row (fa37103+dirty):

| view | avg | before | draws | hitch ms |
|---|---|---|---|---|
| default_battle/overview | 6.89 | 6.80 | 303 (+3) | 7.40 |
| suwalki/overview | 8.28 | 8.23 | 402 | 8.65 |
| suwalki/mid | 13.07 | 13.08 | 676 | 57.36 |
| suwalki/shore | 12.20 | 12.21 | 659 | 23.96 |
| suwalki/in_forest | 14.24 | 13.95 | 615 | 47.21 |
| suwalki/crop_field | 13.02 | 13.01 | 502 | 38.19 |
| suwalki/village | 11.99 | 12.18 | 475 | 65.59 |
| suwalki/first_fight | 14.08 | 14.16 | 648 | 18.46 |
| suwalki/stress | 16.31 | 16.40 | 852 (+4) | 84.35 |
| suwalki_town/town | 10.57 | 10.77 | 566 | 47.16 |

  Budget met (village -0.19 ms, town -0.20 ms against flat-shaded, draws +0). Five full runs: avg and draws stable; the hitch gate flagged a different single view each time (run 1 overview 10.4 / first_fight 24.4 and stress avg 16.67, run 2 town 60.0, run 4 clean exit 0, recorded run 5 village 65.6 while runs 1, 2, 4 gave village 52.6 / 52.4 / 54.3) – worst-frame noise of the view load (TASK-265 tracks the building layer's first-frame hitch), not a steady cost.
- **Screenshots** (before = HEAD worktree with its own Windows mirror, frozen clouds / wind): `.screenshots/compare/196a_village_0.4.png`, `_village_1.2`, `_village_5`, `_barn_close`, `_town_1.2`, `_town_0.3`.
- Dead code of an earlier era path and duplicate accessors in `BuildingStyleData` removed; BACKLOG battle-look plan line now names 196a / 196b.
- **Playtest (human, 2026-12-13)** – done; findings deferred to one review of the building look after TASK-196b (and possibly TASK-197), not fixed now:
  - Close up the houses look very flat – expected without windows, doors and plinths (TASK-196b); judge again after it.
  - Too many dark facades: in reality light ones dominate. Data only (`data/buildings/building_styles.tres`): house walls draw brick 25–45 % and wood, both with dark target colours – shift the weights towards light plaster and lighten the brick / wood palettes.
