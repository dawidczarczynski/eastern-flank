# TASK-274e: Real-scale look: Towns (2/6): draw the town ground – flat textured classes instead of mud

- **Status**: to playtest
- **Layers**: presentation (terrain material, textures, vegetation masks), data (look numbers in `.tres`)
- **Depends on**: TASK-274a
- **Sections**: ARCHITECTURE "Terrain rendering" (only the bullets Layers, Weights, Shader, Far macro texture, Satellite colour); ADR of TASK-274a, ADR 0031, ADR 0038, ADR 0039; docs/design/look_references.md §5
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Towns stand on paving, asphalt, lawns and rough grass, and villages on grass yards, instead of one brown mix of gravel and dirt.

## Decisions (interview with the human, 2026-12-24)

- Each baked class is drawn as flat textured ground. Kerbs, plants, objects and fences come in TASK-274b, c, d and f.
- Look only: no rule reads the ground classes.
- No mockup needed (no HUD element); the target is look_references.md §5 ("readable blocks with roofs and parking lots").

## Defaults **[ASSUMPTION]**

- The classes are read per pixel in the shared terrain material (`terrain_material.gdshaderinc`), so the near ground and the far macro texture show the same thing; no new meshes or draw calls.
- Textures: gravel, rough grass (`dry_grass`), trodden earth (`dirt`) and asphalt reuse committed scans; lawn is `grass`, tinted shorter and more even; scrub ground mixes `dry_grass_2` and `dirt_2`. New CC0 scans only for concrete slabs and granite setts.
- Class edges are softened over about 1 m so the 4 m cells do not show as stairs.
- Tints, repeats and edge width are data in a `.tres`.

## Acceptance criteria (testable)

- [x] Every class 1–8 maps to a texture layer, tint and real repeat size in metres; a new class id without a row fails a test.
- [x] Where the class is > 0 it replaces the urban splat mix, so no town pixel shows the old gravel / soil weights; class 0 and maps without town data render as before (shader off-branch, GDScript twin tested).
- [x] A GDScript twin of the shader's class lookup returns the baked class at cell centres and changes class only within the edge width.
- [x] Priority: road ribbons, railways, water and buildings draw over the town ground; forest floor and field parcels never show it.
- [x] Existing grass, shrubs and crops do not grow on classes 1–4 (setts, slabs, asphalt, gravel); tested on the vegetation mask.
- [x] Far zoom: the macro bake contains the classes, and the satellite colour takes over at its usual distances (ADR 0031) with no visible jump at the 450–600 m band.
- [x] The off-map margin and ring around both battle maps show the classes from the same layer data.
- [x] LOW quality shows the same classes with the 512 texture size.
- [x] New textures are CC0 or CC-BY, credited in `credits.json`; added video memory ≤ 60 MB on HIGH, recorded in the notes.
- [x] Load: the class data is prepared on a worker; "scene built" grows by ≤ 0.3 s for `contact_battle` and `suwalki_battle` (measured before and after on the target GPU).
- [x] Layer budget: ≤ 0.5 ms avg and ≤ 10 % draws at the views `town` (9.72 ms, 707 draws on 2026-12-23) and `village` (11.47 ms, 519 draws), ≤ 0.2 ms at `stress` (15.57 ms; budget of the series in TASK-274b); all views hold 60 FPS.
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [x] Before / after images (`tools/side_by_side.sh`) for `town`, `village` and a far zoom over Suwałki; `tools/readme_screenshot.sh` re-run and its image checked.

## Playtest (for the human)

1. Start `contact_battle` and fly to Suwałki town: setts and paving in the centre, asphalt yards and lawns further out, rough grass at the edge. No brown mud between the buildings.
2. Zoom from the closest to the farthest view over the town: the ground keeps its colours, with no visible ring, stairs or flicker.
3. Start `suwalki_battle` and look at a village: grass yards with a few gravel or bare patches at the houses, no paving.
4. Check that grass does not grow through asphalt or paving, and that roads and fields look as before.

## Player manual

None (look only).

## Out of scope

- Kerbs, sidewalks, markings, parking bays (TASK-274b); trees, flower beds, weeds (TASK-274c); furniture (TASK-274d); fences (TASK-274f).
- The thin OSM footpath ribbons, which stay on top of the new ground until TASK-274b removes them in towns.
- Changing the zone rules or the bake (TASK-274a), except numbers in its `.tres` followed by a re-bake.

## Implementation notes

**Technique.** `TownGroundMap` (view, made in the "land beyond the map" worker job) puts the classes of the map, margin and ring into one R8 texture at 4 m plus a 32 m "is any class near" texture. `ground_surface` in `terrain_material.gdshaderinc` looks the class up (bilinear weights of the four nearest cells, a point that wanders up to 1.1 m, borders 1 m wide, 4 m between two green classes) and replaces the splat layers. The macro bake, the near ground and the ring share that code. Look numbers: `data/map/town_look.tres` (`TownLookSettings`); each scan is tinted to the mean colour of its class. Paving takes 20 % of the procedural ground detail and none of the far grass tone. Decisions: ADR 0048, addendum.

**Textures.** New CC0 scans from Poly Haven: `setts` (Cobblestone 04, 2.02 m) and `slabs` (Concrete Pavement 02, 1.8 m); `asphalt` was on disk and is now packed too.

**Frame suite** (2026-12-24, RX 580, HIGH; avg ms / draws; `--compare` exit 0, max 16.28 ms at `stress`). One run each:

| view | parent ee04599c | this task |
|---|---|---|
| start | 9.65 / 547 | 9.55 / 547 |
| overview | 8.52 / 523 | 8.57 / 523 |
| mid | 12.65 / 726 | 12.63 / 726 |
| shore | 11.80 / 703 | 11.62 / 703 |
| in_forest | 13.38 / 614 | 13.16 / 614 |
| crop_field | 12.56 / 545 | 12.58 / 545 |
| village | 11.71 / 519 | 11.43 / 519 |
| first_fight | 13.18 / 656 | 13.00 / 656 |
| stress | 15.69 / 845 | 15.55 / 845 |
| town | 9.98 / 707 | 9.84 / 707 |

The first version, without the 32 m texture, cost up to +0.47 ms on views without a town (one optimisation attempt). The colours of the green classes were tuned after this run; the shader was not touched.

**Video memory** (contact battle, HIGH, computed from the sizes): 32 MB for the three texture layers + 16.6 MB classes (4 544 x 3 648) + 0.3 MB = 49 MB.

**Load** (screenshot tool, scene built, parent / this task): `contact_battle` 46.8 / 46.3 s, `suwalki_battle` 37.6 / 37.7 s. The class data takes ~0.24 s on the worker (contact). The first run after the texture change packs the texture cache again: +34 s, once.

**Priority.** Field parcels draw over the green classes 5–8. Hard ground (1–4) wins over parcels: they are erased under it (`TownGroundMap.clear_parcels`, at the end of the parcel bake's worker job, so on LOW and without worker threads too), so no crop stands on a car park. Forest and water are class 0 in the bake; roads, railways and buildings are drawn on top as before.

**Vegetation.** The masks keep plants off every texel that hard ground touches. Built-up land cover was and stays free of grass, so town lawns have no blades (TASK-274c).

**Review fixes (2026-12-24).** The erasure no longer depends on the shrub masks, which LOW never builds. `ShrubField` gets the town ground for the masks it makes itself (the path without threads). Stage `parcels_apply` in `contact_battle`, HIGH, one run each: 475 ms before, 450 ms after (the rest is the lake-shore belt); LOW 19 ms. The erasure now runs on the worker: `parcel_bake` 198 -> 892 ms in a busy pool (~230 ms measured alone); it ended ~3.4 s before `parcels_apply` started. Scene built 47.1 s. Hard cells that showed a parcel: `contact_battle` 61, `suwalki_battle` 2 620 (240 still do, see Limits). New: `tests/unit/test_town_ground_view.gd` (three real `MapView` builds), margin and imported-map tests. Final tree, recorded in `docs/perf/history.csv` (`--compare` exit 0): start 9.56, overview 8.56, mid 12.55, shore 11.60, in_forest 12.85, crop_field 12.54, village 11.42, first_fight 13.30, stress 15.57, town 9.91 ms; draws unchanged.

**Limits.**
- `suwalki_battle`: beside an exact parcel edge the shader reads the parcel 7.5 m inside its side of the edge and draws a balk on track and hedge edges, so about 240 hard cells (of 4 m) next to such edges still show a parcel or balk.
- The shoulders of roads and tracks (orange-brown bands of `road.gdshader`) and the OSM footpath ribbons now stand out against the clean ground: TASK-274b.
- The strip round a building follows the 4 m cells: close up (~100 m) its border is slightly scalloped.
- Single cells of setts in the slabs of the main square show as ~10 m round spots (they are in the bake).
- Beyond ~1.5 km the satellite colour covers the ground, so the farthest zoom looks as before (as specified).
- The allotments view (`at:55.45;35.9`) has class 0 in the bake and is unchanged.
- The fixed view `industry` (`at:62.87;8.2`) lies in a block estate (zone 3, `landuse=residential`), so it shows lawns; the outskirts zone starts near x 68-74, z 19-23.
- Up to 28 m at the west and east edge of the vegetation masks (off the map) are not painted.

Images: `.screenshots/274/after_e/`, pairs `.screenshots/compare/274e_*.png`.
