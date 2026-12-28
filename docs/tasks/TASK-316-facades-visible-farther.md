# TASK-316: Windows and doors visible from farther away

- **Status**: done (closed 2026-12-28 without a playtest: this look goes with the old HIGH, ADR 0056)
- **Layers**: presentation (building shaders, `BuildingMeshes`, `BuildingField`, `BuildingStyle`)
- **Depends on**: TASK-196b (soft: TASK-274f)
- **Sections**: ARCHITECTURE "Terrain rendering"; Implementation notes of TASK-196b ("Detail distance")
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Buildings read as houses, not bare blocks, at the distances the game is played at.

## Context

- Human, 2026-12-25: "improve the rendering of buildings too - windows and doors should be visible from a greater distance".
- Today the facade grammar (`building_facade.gdshaderinc`) shares the fade of the wall material: 100 -> 200 m (`BuildingStyle.FADE_START_M / FADE_END_M`). It is drawn at LOD0 only (to ~400 m, `BuildingLod.NEAR_M`); LOD1 meshes carry no facade data (CUSTOM1).
- The shader already falls back to the area average of the windows when a pixel nears the window size, so it can go farther without moire.

## Acceptance criteria (testable)

- [x] The facade has its own fade distances, separate from the material detail; the material and relief fades keep their values (test).
- [x] Windows, doors and gates are drawn at full strength over the whole LOD0 range (~400 m).
- [x] LOD1 draws a simplified facade (windows, doors, no curtains / stains / shutters) and fades it out by ~1 km (**[ASSUMPTION]**, final value from the measurements). Beyond that the wall keeps the average tone: no jump in wall brightness at the end of the fade. As built, only the windows fade out by 1 km; doors, gates and the plinth stay until LOD1 ends at 2 km.
- [x] No visible change of the window layout at the LOD0 -> LOD1 hand-over for buildings whose LOD1 walls match LOD0; simplified outlines are listed as a known limit.
- [x] No moire or shimmer in still images at 200, 400, 700 and 1000 m; before / after pairs of a village and of a town attached.
- [x] Load time of `contact_battle` and `suwalki_battle` grows by at most 0.3 s each; the added mesh memory is recorded.
- [ ] Layer budget: at most +0.3 ms at `town` and `village`, no extra draw calls.
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Zoom out slowly from a village and from the town: windows and doors stay visible to several hundred metres and dissolve without a visible step.
2. Pan at a medium zoom: the walls do not shimmer.

## Player manual

None.

## Out of scope

- Wall and roof textures, colours and light (TASK-317).
- Shop fronts and signs (TASK-273), landmark buildings (TASK-197).

## Implementation notes

### Technique
- **Fades** (`BuildingStyle.FACADE_*`, `building_body.gdshaderinc`; a test compares). Material 100 -> 200 m and relief 30 -> 90 m are unchanged; moss, stains, plaster lift and wall noise stay with the material. Curtains, shutters, sills and the tint of single panes fade to their mean at 200 -> 340 m, before the nearest LOD0 -> LOD1 hand-over (360 m). Windows are full to 600 m and become the even tone of the window band by 1000 m. Doors, gates and plinth do not fade; they are filtered over the pixel.
- **Filtered grid.** Far away a pixel's share of window is the exact box filter of the whole grid (`building_train`; blocks `SHADER_COVER`, `SHADER_GRID`, `SHADER_LOST`), including thinned bays and the windows a door removes. It replaces the old area average, which was too light for one-storey walls (it counted a window row as part of a full floor height). The GDScript twin is `BuildingFacadeLayout.train` / `cover`; tests compare it with the window list, check that the window area is the same at every pixel size and at the end of the fade, and evaluate the shader text against it. The windows a door removes ease from their own floors to the whole band with the same weight as the windows (review fix: they stayed in the ground-floor rows, which left a lighter stripe on far door walls of several floors and lost window area on one-bay walls), so at the end of the fade a door wall has one tone; a test checks this for one to several bays and 1 to 4 floors.
- **LOD1** has CUSTOM1 and compiles the same function without the per-window part. LOD0 takes that same path beyond 340 m, so both LODs shade a wall alike at the hand-over.
- **Silhouette** (from 2 km): its wall colour holds the windows' share of their mean colour (`BuildingMeshes.far_wall`), so there is no step there either.
- **Same layout at the hand-over** needed two changes: a LOD1 plan whose outline has no more corners than its boxes keeps LOD0's outline (`BuildingMass`, 3-4 % fewer LOD1 vertices), and the door rule no longer depends on wall ids. Without a road within reach the door now goes to the southern one of the longest walls, so **some houses without a road have their door on another wall than before**.
- ADR 0043 has an amendment.

### Hand-over probe (headless, every building of the map)

| | suwalki_battle | contact_battle |
|---|---|---|
| buildings | 1468 | 10957 |
| LOD1 walls equal LOD0's (5 cm) | 1399 (95 %) | 9391 (86 %) |
| of these: door on another wall / other number of bays | 0 / 0 | 0 / 0 |

Before the two changes, with a looser match (0.6 m), 346 of 1119 and 317 of 6746 matching buildings had their door on another wall, and 39 and 248 another number of bays.

### Load and memory (`LOAD_FULL=0`, "scene built", alternating with the parent commit in a worktree, first round dropped, s)

| | before | after | mean |
|---|---|---|---|
| contact_battle | 30.78 / 28.98 / 29.05 | 29.42 / 29.27 / 29.10 | -0.34 (noise) |
| suwalki_battle | 23.83 / 24.54 / 23.80 | 24.02 / 23.89 / 23.91 | -0.12 (noise) |

Single runs differ by up to 1.8 s; no growth is measurable. Mesh memory: CUSTOM1 of LOD1 is 16 bytes a vertex, 6.3 MB (`contact_battle`) and 0.8 MB (`suwalki_battle`) if every tile of the map were built; only the 2 km ring is.

### Frame suite (RX 580, HIGH)
**Recorded run** (2026-12-25, final code with the review fix, `--suite --compare --record`): **exit 0**.

| view | avg ms | change | draws | worst frame ms | before |
|---|---|---|---|---|---|
| start | 9.68 | +0.01 | 562 | 10.2 | 10.0 |
| overview | 8.67 | 0.00 | 539 | 8.9 | 9.0 |
| mid | 12.90 | +0.22 | 741 | 13.6 | 13.3 |
| shore | 11.70 | +0.12 | 714 | 12.0 | 11.9 |
| in_forest | 13.10 | +0.13 | 655 | 13.5 | 13.9 |
| crop_field | 12.62 | +0.08 | 574 | 13.2 | 13.3 |
| village | 11.69 | +0.36 | 542 | 12.2 | 11.9 |
| first_fight | 13.42 | +0.44 | 666 | 14.9 | 23.7 |
| stress | 15.77 | -0.19 | 856 | 86.3 | 85.4 |
| town | 10.88 | +0.45 | 764 | 13.1 | 15.2 |

#### Earlier comparison with the parent commit (exit 3, not recorded)
Final code (second run) against the recorded row, and the layer's own cost: this tree and the parent commit alternating, two runs each, mean avg ms. No view has more draws or compiles. Measured before the review fix (a few more scalar operations on door walls).

| view | recorded | this run | change | draws | worst frame ms | parent today (mean) | this tree (mean) | layer |
|---|---|---|---|---|---|---|---|---|
| start | 9.67 | 9.90 | +0.23 | 562 | 10.2 | 9.91 | 9.94 | +0.03 |
| overview | 8.67 | 8.89 | +0.22 | 538 | 9.9 | 8.85 | 8.90 | +0.05 |
| mid | 12.68 | 13.17 | +0.49 | 741 | 13.7 | 12.98 | 13.17 | +0.19 |
| shore | 11.58 | 11.88 | +0.30 | 714 | 12.2 | 11.95 | 11.90 | -0.04 |
| in_forest | 12.97 | 13.40 | +0.43 | 655 | 13.9 | 13.41 | 13.57 | +0.16 |
| crop_field | 12.54 | 13.05 | +0.51 | 574 | 13.8 | 12.93 | 12.94 | +0.01 |
| village | 11.33 | 11.98 | +0.65 | 542 | 12.6 | 11.81 | 11.99 | +0.18 |
| first_fight | 12.98 | 13.27 | +0.29 | 666 | 14.6 | 13.49 | 13.36 | -0.13 |
| stress | 15.96 | 16.23 | +0.27 | 853 | 83.8 | 16.24 | 16.23 | -0.02 |
| town | 10.43 | 11.09 | +0.66 | 764 | 16.4 | 10.61 | 11.12 | +0.51 |

- The parent commit also exits 3 today: the machine is 0.2-0.6 ms slower than when the row was recorded.
- The layer itself costs **+0.5 ms in `town`** (over the 0.3 ms budget) and +0.2 to +0.3 ms in `village` (first round +0.33, second +0.18). `mid` was +0.2 in both rounds; the other views are within the noise.
- Two optimisation attempts. (1) Branches: no grid outside the window band, no per-window work once it is not seen, no noise beyond the material fade: `village` +0.33 -> +0.18, `town` unchanged (kept). (2) CUSTOM1 read only outside the shadow passes and for drawn buildings, then also as half floats: 11.07-11.13 ms against 11.04-11.11, no gain (not kept).
- Where the `town` cost is, single runs of the town view: whole layer 11.04-11.11, no facade shading at LOD1 10.91, none at LOD0 11.14, none at all 11.03, LOD1 vertex shader not reading CUSTOM1 10.79, parent 10.57-10.66. So most of it is not the window shading; reading the extra vertex attribute at LOD1 is the best lead, but runs differ by about 0.1 ms. Next step if wanted: pack the facade data into the attributes LOD1 already has.

### Images (left before, right after; `.screenshots/compare/316_*.png`)
The left images were rendered from the parent state before any change. `suwalki_battle` 26.0;29.9, yaw 0: `316_village_z0.4`, `_z1.2`, `_z1.38` (200 m), `_z2.5`, `_z2.76` (400 m), `_z4.83` (700 m), `_z5`, `_z6.9` (1000 m). `contact_battle` 62.64;40.54, yaw 0: `316_town_z0.4`, `_z1.2`, `_z1.38`, `_z2.5`, `_z2.76`, `_z4.83`, `_z6.9`. `docs/images/gameplay.png` was re-rendered; its framing shows no buildings up close.

### Open criteria
- **Layer budget** (TASK-319): `town` +0.5 ms (limit 0.3); `village` at the limit; draws unchanged.

### Limits
- 5 % (`suwalki_battle`) to 14 % (`contact_battle`) of the buildings have a simplified LOD1 outline; their windows and door can move at about 400 m.
- The silhouette's tone leaves out doors and the plinth, and uses the mean of the style's glass and frame colours instead of the building's own.
- Shutters and sills end at 340 m, so a house with shutters gets a little plainer between 200 and 340 m.
- Shimmer in motion was not checked (still images only).
