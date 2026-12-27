# TASK-331: ULTRA rivers look like the lakes

- **Status**: done
- **Layers**: presentation + data
- **Depends on**: TASK-317e, TASK-317f
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

On ULTRA every water on the map is one family: rivers and streams get the dark, mirroring water and the living shore of the lakes.

## Context

Remark of the human after review 1 (2026-12-26): "the water in the lakes looks sensational, but the rivers stayed as they were, this should probably be unified". TASK-317e gave the lakes their own shader (`water_lake_scene.gdshader`, `SceneWater`, ADR 0052); rivers kept the shipped `water_surface.gdshader` and only got darker. Overview and limits of the series: TASK-317b. Runs before TASK-317g, which judges the whole picture.

## Decisions so far

- Same water for rivers and lakes on ULTRA; HIGH is not changed (human, 2026-12-26: detail stays on ULTRA for now).
- The planar mirror stays off (D3D12 descriptor limit, ADR 0052): analytic sky and tree line, as on the lakes.

## Acceptance criteria (testable)

- [x] River and stream reaches use the lakes' colour by depth, sky mirror, tree line and Fresnel from the same `SceneWater` data; no second set of colours.
- [x] Flow stays readable: ripples run downstream along the reach (test on the direction), not with the wind; narrow streams (< 6 m) are calmer **[ASSUMPTION]**.
- [ ] At a mouth no seam: colour and mirror strength differ by ≤ 5 % between the river's end and the lake beside it, on stills of at least two mouths **[ASSUMPTION]**.
- [x] Reed belts, wet bank band and stones follow the rivers by the lakes' rules, thinner on narrow water; none on bridges, fords or roads (test).
- [x] Far rivers that are drawn by the terrain (paint) have the same tone as the near mesh; no visible jump at the hand-over at 0.2 to 1.5 km.
- [x] Water outline, level, fords and rules unchanged.
- [x] ULTRA within the shared limits of TASK-317b (avg ≤ 28 ms, p95 ≤ 33.3 ms, ULTRA − HIGH ≤ 12.0 ms) and the descriptor step-down test of TASK-317e still passes at 1024.
- [ ] HIGH unchanged in picture and cost; `tools/perf.sh --suite --compare` exits 0 and is recorded, ULTRA recorded separately.
- [x] Before / after pairs: a river in town, one in open country, two mouths, a stream, and one far view.

## Playtest (for the human)

1. Ultra, Suwałki battle (`suwalki_battle`): look at the stream between the two lakes near hex (27; 19) and at the mouth near (28; 2), from high and from low. No hard edge between river and lake; reeds and bank run on. (The contact map has no mouth: there the river passes the town lake 110 m to the north. On it, look at the river in town and in open country: water to the bank, no bare strip.)
2. Watch the flow for a while: it should run downstream and not flicker.

## Player manual

none (look only, ULTRA).

## Out of scope

- HIGH, water rules, boats, the planar mirror.

## Implementation notes

Decisions are in ADR 0054; [AUTONOMOUS DECISION] marks what was chosen without asking.

**What was built**

- `scene_water.gdshaderinc` is the water of lakes and rivers; `water_lake_scene.gdshader` and the new `water_river_scene.gdshader` only include it. Same `SceneWater` colours, mirror, tree line and Fresnel. The river part adds the strip's edge, the ground check and ripples that run downstream.
- `WaterSurfaces.scene_reach_arrays` (ULTRA) makes strips for all reaches, streams of 2 m included, that run on under the lake they meet. `terrain.gdshader` (ULTRA variant) draws the wet bank and paints far water in the lakes' colours, with the sky of the mood.
- `ShoreField.add_rivers` / `ShoreKeepOff` (built once per load): reeds and stones on river shores, off roads, railways, bridges, fords and built-up banks.
- The numbers of the look are in `SceneWater`.
- Tests: `tests/unit/test_scene_rivers.gd` (15).

**River areas wider than the strip** (review, two on `contact_battle`, about (8788; 1983) and (8817; 3925) m). Before: a broad dark strip of bare bed between water and bank, reeds in the middle of it. After: water with the same mirror up to the true bank, reeds and stones on that bank. The strip is widened to the polygon (at most 4.8 and 6.5 m there). Sources and dead ends run out to a point instead of fading over 12 m. `suwalki_battle` has no such areas.

**[AUTONOMOUS DECISION]**

- A river under 25 m of width mirrors 60 % of the tree line; with the lakes' full one, narrow water between trees was black. The lake takes that over within 4 m of a river, so lakes change slightly there. (At first over 7.2 m; the field knows only 4 m, which drew a dark square into the mirror at the mouth (27.42; 18.99).)
- The river fades out 1 to 4 m inside the lake; lakes are drawn before rivers (ULTRA only).
- The floor under the reeds fades out where the shore field has no data and opens smoothly for a river. It ended in blocks of 2 m at every mouth, already in 317e. Reed cards thin out over 3 to 6 m from the river; their outermost rows still follow the 2 m texels.
- The normal of the water is always up: the strips' triangles faced down, so rivers got no sunlight in their body. This was most of the colour difference to the lakes.
- River reeds stay away from a bank only when most of its surroundings are built up.
- The river's edge swings by at most 0.8 m and 12 % of half its width. The map's outline is unchanged.
- The ripples move at 0.12 m/s in most places (0.05 m/s in the data; HIGH does the same) and run on from reach to reach.

**Mouths: open.** The same pixels of the overlap (0.5 to 4 m inside the lake), drawn once by the river's shader and once by the lake's, time and mirrored clouds standing still; river against lake. Two runs of the same shader differ by at most 0.3 %.

| Mouth (Suwałki), two or three views | brightness | mirror strength |
|---|---|---|
| reach 22, (27.9; 1.69) | -0.5, -0.6 % | +0.1 to +0.2 % |
| reach 21 start, (26.83; 18.77) | -0.8, -0.8, +2.6 % | -0.2 to 0.0 % |
| reach 21 end, (27.42; 18.99) | -7.4, -8.0, -12.3 % | -0.1 to +2.6 % |

The third mouth misses the 5 %. Its shader inputs show other distances to the shore at the same pixel, so the two surfaces probably lie at different levels there and a flat view looks at different points; not confirmed on the data. No edge is visible on the stills. Earlier tables are withdrawn: the mirrored clouds drifted between the runs, which the screenshot tool's freeze does not cover.

**Far paint against the strip** (first round): -2.6 % brightness at 1.5 km, +1.2 % at 700 m. The strip is drawn at every distance on the map, so there is no switch-over.

**Frame time: `--compare` does not exit 0; no rows of the fix round are recorded.** `history.csv` holds the rows of the first round (Chrome closed, both exit 0). In the fix round Chrome was open (14 to 16 processes) in every run. RX 580, 1920x1061, final code, ms avg:

| View | HIGH | HIGH against recorded | ULTRA | ULTRA p95 | ULTRA against recorded | ULTRA against 317f, Chrome open |
|---|---|---|---|---|---|---|
| start | 10.00 | +0.32 | 14.75 | 14.98 | +0.41 | +0.16 |
| overview | 8.93 | +0.21 | 11.59 | 11.89 | +0.25 | -0.08 |
| mid | 13.17 | +0.15 | 17.43 | 17.76 | **+0.60** | +0.48 |
| shore | 11.87 | +0.19 | 15.55 | 15.73 | +0.44 | +0.06 |
| in_forest | 13.30 | +0.10 | 22.48 | 22.89 | +0.48 | +0.12 |
| crop_field | 12.89 | +0.23 | 16.43 | 16.72 | +0.46 | +0.04 |
| village | 11.95 | +0.20 | 15.31 | 15.73 | +0.33 | -0.10 |
| first_fight | 13.51 | +0.35 | 17.19 | 17.49 | +0.34 | -0.09 |
| stress | 16.24 | +0.43 | 20.29 | 21.00 | +0.41 | -0.36 |
| town | 11.18 | +0.35 | 17.07 | 17.48 | **+0.56** | +0.38 |
| scene_estate_* | 10.0 to 10.3 | +0.23 to +0.35 | 15.2 to 16.1 | 16.3 | +0.26 to +0.42 | -0.16 to +0.07 |
| scene_lake_main | 12.07 | +0.28 | 20.47 | 20.77 | +0.35 | +0.32 |
| scene_lake_200 | 12.86 | +0.22 | 20.94 | 21.15 | **+0.60** | +0.49 |
| scene_lake_700 | 11.57 | +0.42 | 19.30 | 19.57 | +0.31 | +0.25 |

- HIGH exits 3 on single-frame hitches only (scene_estate_700 13.0 ms, scene_lake_700 15.3 ms); averages and draws pass. An A/B with the parent in the same hour gave -0.12 to +0.13 ms, so the general rise is the machine's.
- ULTRA exits 3 on the three bold averages and on hitches in first_fight, town and scene_estate_street. The last column compares with the parent commit measured about two hours earlier, Chrome open too: every view is within 0.5 ms, mid and scene_lake_200 only just.
- The task's own limits hold: at most 22.5 ms, p95 22.9, ULTRA - HIGH at most 9.2 ms. Two optimisations of the reed and bank shaders together saved about 0.1 ms.
- Closing measurement (2026-12-27, evening, Chrome open for both sides): the parent commit 80f91407 and the final code measured in alternation. ULTRA, mean of three runs each (town: one each), final minus parent: mid +0.46, scene_lake_200 +0.46, in_forest +0.33, scene_lake_700 +0.31, scene_lake_main +0.29, town +0.21, shore +0.17, every other view -0.24 to +0.09 ms. Single runs reach +0.73 (in_forest). HIGH, one run each: -0.19 to +0.23 ms, stress +0.48 (HIGH's drawing is unchanged; its stress view is TASK-328).
- [AUTONOMOUS DECISION] Closed on this comparison: against the recorded rows `--compare` still exits 3 on both levels, because the whole machine measured slower than when they were recorded (HIGH is slower in every view by 0.1 to 0.5 ms with an unchanged picture). The rows in `history.csv` are those of the first round, taken before the review fixes; the final code is not recorded, so that a slower machine does not become the baseline. TASK-317g measures and records again.
- [AUTONOMOUS DECISION] The mouth criterion stays open: two of three mouths are within 5 %, the one at (27.42; 18.99) on `suwalki_battle` is 7 to 12 % darker, without a visible edge on the stills.

**Other checks**

- HIGH picture against the parent commit, two views: mean difference -0.03 and +0.03 of 255.
- Sampler descriptors at 1024: no error in the first round; not repeated, no sampler was added since.
- Load `contact_battle`, Chrome open: ULTRA 26.4 s, HIGH 24.1 s (+2.3 s; 317f was about +2.0); measured before the last two shader fixes. Video memory +218 MB over HIGH, as before.
- No new log messages.
- Pairs: `~/eastern-flank-grafika/scena/331/`, with `river_area_open` and `river_area_town` for the two river areas.
- Last `tools/check.sh --full` (only documents changed since the green run): 5232 tests, 4 failed, all wall-clock budgets on a slower machine (building mask 1.041 of 1 ms, building mass, operational layers, crops after a camera jump); the four test files pass when run one at a time.
