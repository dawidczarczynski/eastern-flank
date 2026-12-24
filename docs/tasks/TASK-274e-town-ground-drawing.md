# TASK-274e: Real-scale look: Towns (2/6): draw the town ground – flat textured classes instead of mud

- **Status**: blocked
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

- [ ] Every class 1–8 maps to a texture layer, tint and real repeat size in metres; a new class id without a row fails a test.
- [ ] Where the class is > 0 it replaces the urban splat mix, so no town pixel shows the old gravel / soil weights; class 0 and maps without town data render as before (shader off-branch, GDScript twin tested).
- [ ] A GDScript twin of the shader's class lookup returns the baked class at cell centres and changes class only within the edge width.
- [ ] Priority: road ribbons, railways, water and buildings draw over the town ground; forest floor and field parcels never show it.
- [ ] Existing grass, shrubs and crops do not grow on classes 1–4 (setts, slabs, asphalt, gravel); tested on the vegetation mask.
- [ ] Far zoom: the macro bake contains the classes, and the satellite colour takes over at its usual distances (ADR 0031) with no visible jump at the 450–600 m band.
- [ ] The off-map margin and ring around both battle maps show the classes from the same layer data.
- [ ] LOW quality shows the same classes with the 512 texture size.
- [ ] New textures are CC0 or CC-BY, credited in `credits.json`; added video memory ≤ 60 MB on HIGH, recorded in the notes.
- [ ] Load: the class data is prepared on a worker; "scene built" grows by ≤ 0.3 s for `contact_battle` and `suwalki_battle` (measured before and after on the target GPU).
- [ ] Layer budget: ≤ 0.5 ms avg and ≤ 10 % draws at the views `town` (9.72 ms, 707 draws on 2026-12-23) and `village` (11.47 ms, 519 draws), ≤ 0.2 ms at `stress` (15.57 ms; budget of the series in TASK-274b); all views hold 60 FPS.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [ ] Before / after images (`tools/side_by_side.sh`) for `town`, `village` and a far zoom over Suwałki; `tools/readme_screenshot.sh` re-run and its image checked.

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

_Filled in by the agent when done._
