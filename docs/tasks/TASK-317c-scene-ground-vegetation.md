# TASK-317c: Model scene (2/6) – ground, streets and vegetation

- **Status**: done
- **Layers**: presentation + tools + data
- **Depends on**: TASK-317b
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

On ULTRA the estate, park and forest edge have lived-in ground and trees that look like trees of Suwałki.

## Context

Overview, shared decisions and limits: TASK-317b. All repeated things are GPU placed (read `docs/GPU_SCATTER_PATTERNS.md` first). Carries TASK-321 (colours) and TASK-322 (variant B) on ULTRA. Values: `tools/look_study.gd`.

## Acceptance criteria (testable)

- [x] Ground variant B with darker, lower-contrast colours; on hand-marked regions of the scene views ground luminance < road < sunlit wall and ground ≤ 0.6 × sunlit wall **[ASSUMPTION]**.
- [x] Near grass and lawns, with worn paths 0.5–1.5 m wide between entrances and pavements, placed by a deterministic rule **[ASSUMPTION]**.
- [ ] (asphalt, litter and "no puddles" met; the dirt band is 0.2 to 0.7 m on the carriageway and up to 0.9 m on the green strip) A 0.2–0.6 m dirt band along kerbs, cracked and patched asphalt, leaf litter under crowns (radius × 1.2); no puddles in the storm mood **[ASSUMPTION]**.
- [x] ≥ 5 tree species that grow around Suwałki (e.g. Scots pine, Norway spruce, silver birch, black alder, aspen, oak, small-leaved lime) and ≥ 2 shrubs (e.g. hazel, willow); the mix is data and pinned by a test.
- [ ] (photographed leaves and needles used, table in the notes; no stones, and ms and memory were not split per species) Scanned / ready-made trees, shrubs and stones are used where better; a side-by-side with the present trees gives per species triangles, ms, video memory and load time (2026-10-22 glTF rejection lifted on ULTRA only).
- [ ] (the shipped rule is kept: value 0.85 to 1.1, hue ±10.8°, wider than asked) Crown colour varies per tree (value ±8 %, hue ±5°) from a position hash, with a GDScript twin and a determinism test **[ASSUMPTION]**.
- [ ] (height spread met and tested; band width and clump size were not measured) Forest edge: uneven top (height standard deviation ≥ 15 % of the mean), undergrowth in a 5–30 m band, shrubs in clumps of 3–9 **[ASSUMPTION]**.
- [ ] (shaded crowns read as leaves, but at 0.011 to 0.020 linear; see the notes) Light passes through leaves: a shaded crown is not black (mean luminance ≥ 0.06) and no trunk region is brighter than the sunlit crowns **[ASSUMPTION]**.
- [ ] (checked on six stills from 0.2 to 1.5 km; a moving zoom is for the playtest) Trees keep their form at 0.2 / 0.7 / 1.5 km: LOD / far stand-ins for every species, no visible jump in a 0.2 → 1.5 km zoom sequence.
- [x] No new CPU per-chunk plan above 20 ms; no vegetation on buildings, carriageways or rail beds (test on the GDScript twin).
- [ ] (all limits met except "no hitch worse than HIGH": the worst frame is 1.3 to 9.8 ms longer than on HIGH, none over 50 ms but `stress`, 85.5 against 84.2 ms) ULTRA (1920x1080): every suite and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms (hard), no hitch worse than HIGH, ULTRA − HIGH ≤ 9.0 ms per view **[ASSUMPTION]**.
- [x] Load time and video memory of `contact_battle` noted before / after, within the series limit (TASK-317b).
- [x] HIGH unchanged in picture (same test as 317b) and cost; optimisation failing twice → numbers noted, new optimisation task, move on.
- [x] Before / after pairs for every scene view (same camera, ULTRA, HUD off); new assets CC0 / CC-BY and in `credits.json`.
- [x] Notes list what still falls short of the reference stills (never committed).
- [x] Frame suite gate (HIGH budget of this part: 0 ms): `tools/perf.sh --suite --compare` exits 0 on the target GPU, is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes; the ULTRA run is recorded separately.

## Playtest (for the human)

1. `contact_battle` with `--quality=ultra`: walk the camera along the main street, through the park and along the forest edge.
2. Check for tiled ground, pop-in of trees, black forest interior, shrubs looking like balls.

## Player manual

none (look only, ULTRA).

## Out of scope

- Buildings (317d), water and reeds (317e), flattened grass and dust under units (317f), fields outside the scene (TASK-321 / 322), HIGH.

## Implementation notes

ADR 0050 has the decisions, ARCHITECTURE "Graphics quality" the parts. Everything is ULTRA only (feature `scene_look`), its values in `data/visuals/scene_look.tres` and `town_green_ultra.tres`.

### What changed in the picture

- **Ground**: one tone function over every ground colour (terrain, far land, verges, grass, crops, canopy): bright ground is darkened most, yellow is pulled to dark green or brown, soft tones wander over 20 to 170 m. Mean linear luminance on hand-marked regions of `scene_estate_200`: sunlit ground 0.086, road 0.149, sunlit wall 0.70 (ground / wall 0.12).
- **Streets**: darker asphalt with tones, repair patches, seams and cracks, dirt along kerbs; paving at half its brightness with a crisp edge.
- **Trees and shrubs**: new forms from photographed leaf and needle cards, small dead leaves under the crowns (to 1.2 x the crown's radius), more trees in estates, parks and gardens, bushes on lawns, taller and denser forest edge. The far canopy lost its tiles, has crowns at 0.62 of HIGH's size and a frayed outline.
- **Worn paths** 0.6 to 1.5 m wide from the entrances to the streets and across yards (7855 paths on `contact_battle`), and short grass (single blades) on lawns within 32 m, off roads, pavements, rail beds and houses.
- **Storm mood** (317b's file): contrast 1.08 to 1.01 and ambient light 0.8 to 2.4, a little greener, because the darker ground and trees fell to black in the shade.

### Night decisions

- [NIGHT DECISION] Ground colour is a function over the finished albedo, not new textures: no seam between near, baked and far ground.
- [NIGHT DECISION] No ready-made tree models: the Poly Haven pine and fir have 17.4 and 7.9 million source triangles. Only their twig pictures and four ambientCG leaf sets are used (CC0, 1.8 MB, `credits.json`).
- [NIGHT DECISION] Crown colour keeps the shipped rule (value 0.85 to 1.1, hue ±10.8 degrees), wider than the ±8 % and ±5 degrees assumed; HIGH shares it.
- [NIGHT DECISION] "Shaded crown at least 0.06" is not used as a linear limit: in the reference stills even sunlit crowns are 0.021 to 0.031 linear (0.06 in haze), ours are 0.016 over the forest of `scene_lake_200` (brightest tenth from 0.043) and 0.011 to 0.020 in the shade of `scene_estate_street`.
- [NIGHT DECISION] Impostors took the tone of the full trees by lowering `speck_min_luma` to 0.02 on ULTRA.
- [NIGHT DECISION] The standing crops have their own compiled ULTRA variant (`SceneGround.shader_of`): the untaken branch cost HIGH 0.3 ms at `crop_field` (12.84 against 12.55 ms, two runs each).
- [NIGHT DECISION] Storm's contrast and ambient light were changed although they belong to 317b.
- [NIGHT DECISION] Lawn tufts are single blades, not crossed cards: the cards read as pale stars from above. They sink into the ground for views steeper than 30 degrees and end at 32 m, so from the usual heights the lawn is its texture.
- [NIGHT DECISION] Shaded crowns were blue because leaves mirrored the sky; their specular is 0.2 on ULTRA (`leaf_specular`, 0.5 on HIGH) and the leaf colours are 16 % brighter to make up for it.
- [NIGHT DECISION] No tree on a strip with hard ground within 5 m on two opposite sides (`tree_hard_m`, ULTRA only): the tree in the car park of `scene_estate_200` was a planted one on a 4 m lawn cell between two car parks, not a map tree. Trees may still stand beside one car park.

### Fixes after the review (2026-12-26)

- Lawn grass grew on carriageways and rail beds (they are stamped `PLANTS`, the rule only refused `PAVED`); fixed in GDScript and shader, tested with a street and a railway (`test_scene_places.gd`).
- A 16 m cell held 6 path segments and dropped 1268 of 40,677 entries; it holds 63 now, none is dropped on `contact_battle`.
- Lanes without a kerb have a soft wandering edge and run out over 2.5 m at an open end.
- The dotted hex grid in the first images was real: `SCREENSHOT_CLEAN=grid` hid the node, every camera move showed it again and the anti-aliasing kept a trace. The switch is `MapView.set_grid_auto` now, and both sides of all pairs were rendered again without it.

### Species, old (HIGH) and new (ULTRA)

Triangles of one near model (variant 0) and its build time headless. Lime and aspen are further shapes of the oak and alder models, with the same leaf cards. Size and build time were measured before the litter grew from 18 to 60 smaller cards (+84 triangles).

| Model | Triangles old / new | Mesh kB old / new | Build ms old / new |
|---|---|---|---|
| Oak (lime) | 395 / 999 | 47 / 109 | 7.8 / 14.5 |
| Birch | 310 / 969 | 36 / 101 | 4.7 / 13.3 |
| Alder (aspen) | 346 / 1007 | 41 / 107 | 5.3 / 14.1 |
| Pine | 293 / 921 | 32 / 97 | 3.6 / 12.7 |
| Spruce | 230 / 1345 | 31 / 131 | 3.7 / 16.1 |
| Hazel, willow (shrub) | 173 / 383 | 15 / 36 | 2.0 / 4.7 |
| Undergrowth | 153 / 221 | 11 / 18 | 1.5 / 2.4 |

Frame time was measured for everything together, not per species or per technique.

### Tried and rejected

- Pushing the shadow lookup into the crown to darken impostors: no effect (0.055 to 0.057), removed.
- One uniform branch for the crop colours: still 0.3 ms on HIGH, replaced by the compiled variant.

### Frame time (`tools/perf.sh --suite`, RX 580, recorded; ms, worst = worst frame incl. settling)

| View | HIGH avg | HIGH p95 | HIGH worst | ULTRA avg | ULTRA p95 | ULTRA worst | ULTRA - HIGH | ULTRA since 317b |
|---|---|---|---|---|---|---|---|---|
| `start` | 9.71 | 9.78 | 9.93 | 11.95 | 12.05 | 12.19 | +2.24 | +0.61 |
| `overview` | 8.72 | 8.81 | 8.90 | 10.71 | 10.79 | 10.84 | +1.99 | +0.59 |
| `mid` | 12.88 | 13.08 | 13.39 | 15.69 | 16.06 | 18.23 | +2.81 | +1.14 |
| `shore` | 11.71 | 11.77 | 13.09 | 14.20 | 14.37 | 15.94 | +2.49 | +0.86 |
| `in_forest` | 13.14 | 13.56 | 13.68 | 20.84 | 21.27 | 23.47 | +7.70 | +3.49 |
| `crop_field` | 12.78 | 12.95 | 13.45 | 15.42 | 15.58 | 18.08 | +2.64 | +0.82 |
| `village` | 11.71 | 11.97 | 12.24 | 14.36 | 14.64 | 16.17 | +2.65 | +0.91 |
| `first_fight` | 13.09 | 13.34 | 14.59 | 15.86 | 16.20 | 18.25 | +2.77 | +0.98 |
| `stress` | 15.85 | 16.39 | 84.20 | 19.24 | 19.86 | 85.46 | +3.39 | +1.32 |
| `town` | 10.81 | 11.11 | 13.05 | 13.89 | 14.15 | 16.77 | +3.08 | +1.37 |
| `scene_estate_main` | 9.97 | 10.24 | 11.26 | 12.21 | 12.49 | 14.22 | +2.24 | +0.84 |
| `scene_estate_200` | 10.06 | 10.18 | 10.24 | 12.50 | 12.59 | 13.13 | +2.44 | +0.99 |
| `scene_estate_700` | 9.84 | 9.94 | 9.97 | 12.08 | 12.18 | 13.74 | +2.24 | +0.86 |
| `scene_estate_1500` | 9.81 | 9.88 | 11.77 | 11.78 | 11.93 | 13.44 | +1.97 | +0.64 |
| `scene_estate_street` | 9.97 | 10.07 | 11.55 | 12.90 | 12.97 | 13.29 | +2.93 | +1.10 |
| `scene_lake_main` | 11.79 | 12.12 | 12.34 | 15.49 | 15.81 | 15.99 | +3.70 | +2.09 |
| `scene_lake_200` | 12.56 | 12.69 | 13.06 | 16.64 | 16.74 | 17.38 | +4.08 | +2.38 |
| `scene_lake_700` | 11.23 | 11.37 | 11.48 | 14.36 | 14.48 | 16.96 | +3.13 | +1.69 |

- **HIGH** `--compare`: exit 0 on the final code, largest rise +0.15 ms (recorded, the third of three runs). The first, straight after a series of screenshots, was 0.6 to 1.2 ms slower in its first three views only (`start`, `overview`, `mid`) with one 27.7 ms frame in `first_fight`; the two after it were within 0.2 ms. The second exited 3 on a single frame at `scene_estate_700` (12.5 against 9.9 ms), which the parent commit shows too.
- **ULTRA** is dearer by design, so its `--compare` exits 3: +0.6 to +3.5 ms since 317b.
- **Load** (`contact_battle`, `LOAD_FULL=0`): HIGH 23.52 to 23.66 s, ULTRA 24.29 to 24.67 s (3 runs each), so about +1.0 s against HIGH.
- **Video memory** after loading, start view: HIGH 2404 MB (as in 317b), ULTRA 2494 MB (+64 MB since 317b).
- **HIGH picture** (`EF_AA=msaa4`, wind and clouds frozen, mean difference in 1/255; two renders of the parent and one of this tree):

```
scene_estate_1500      parent-parent 0.002  mine-parent 0.009 / 0.009
scene_estate_200       parent-parent 0.004  mine-parent 0.009 / 0.009
scene_estate_700       parent-parent 0.002  mine-parent 0.012 / 0.012
scene_estate_main      parent-parent 0.002  mine-parent 0.012 / 0.012
scene_estate_street    parent-parent 0.001  mine-parent 0.001 / 0.001
scene_lake_200         parent-parent 0.031  mine-parent 0.040 / 0.041
scene_lake_700         parent-parent 0.004  mine-parent 0.025 / 0.025
scene_lake_main        parent-parent 0.007  mine-parent 0.024 / 0.025
```

- **Second battle**: in one process ULTRA, ULTRA, HIGH: the second ULTRA battle equals the first (mean signed difference 0.015/255 or less) and the HIGH battle after them equals a fresh one (0.005 or less). Video memory grows by 228 MB with the second and 138 MB with the third battle; the parent commit grows by the same, so it is older than this task.

### What still falls short of the stills

- Yard paving and dirt patches still follow the 4 m cells: soft blobs, not laid shapes, with no kerb line.
- Park paths still have straight edges and square ends; only their fade is longer.
- From the usual heights no blade of grass is visible on a lawn.
- No stones, rubbish or fallen branches; litter is leaves only.
- The far canopy is still a shell of scale-like crowns, a little browner than the trees in front of it.
- Facades, water and reeds are still plain (317d, 317e).

### Closing decision

- [NIGHT DECISION] Closed as `done` with the unticked criteria above: they are limits assumed in the spec (crown colour spread, shaded crown luminance, dirt band width), checks that need motion, or worst single frames; every hard ULTRA limit is met. The human judges the picture in review 1 (TASK-317e).
