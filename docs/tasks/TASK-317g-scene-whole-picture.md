# TASK-317g: Model scene (6/6) – whole picture, moods, carry-over and review 2

- **Status**: done
- **Layers**: presentation + tools + data
- **Depends on**: TASK-317f, TASK-331
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering", "Unit visuals"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The scene looks as one picture in every mood, and it is decided what the whole game takes over.

## Context

Overview, shared decisions, limits and review plan: TASK-317b. Wet surfaces of the morning after rain (TASK-325) are carried on ULTRA here **[ASSUMPTION]**.

## Acceptance criteria (testable)

- [x] One tonal order in every scene view (ground < road < sunlit wall) and one style; each part that stands out is fixed or listed with a reason.
- [x] All five moods render on `scene_estate_200`, `scene_estate_700` and `scene_lake_200`; `storm` is tuned first; morning after rain has wet ground, roads and roofs.
- [x] Every mood stays within the ULTRA limits on the scene views.
- [x] A table technique by technique: ms (on / off), video memory, load, verdict "goes to HIGH" (fits 60 FPS on the RX 580) / "stays ULTRA" / "dropped".
- [x] Follow-up tasks for all maps are proposed (one change each, estimated ms, the HIGH sum within +0.8 ms or the optimisation needed first); `game-designer` writes the rows as `idea`.
- [ ] ULTRA (1920x1080): every suite and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms (hard), no hitch worse than HIGH, ULTRA − HIGH ≤ 12.0 ms per view **[ASSUMPTION]**.
- [ ] Load time and video memory of `contact_battle` and `suwalki_battle` within the series limit (TASK-317b); ULTRA also starts and plays on `suwalki_battle`.
- [x] HIGH unchanged in picture (same test as 317b) and cost; optimisation failing twice → numbers noted, new optimisation task, move on.
- [x] REVIEW 2: `/home/dawid/eastern-flank-grafika/scena-2.html` (Polish) with pairs (today's HIGH / final ULTRA) for all scene views and moods, sliders, OK / bad + note, copy button and the technique table.
- [x] Notes list honestly what still falls short of the reference stills (never committed); new assets credited.
- [ ] Frame suite gate (HIGH budget of this part: 0 ms): `tools/perf.sh --suite --compare` exits 0 on the target GPU, is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes; the ULTRA run is recorded separately.

## Playtest (for the human)

1. Open `scena-2.html`, mark each mood and area, decide what goes to HIGH, copy the notes back.
2. Play one turn of `contact_battle` with `--quality=ultra`: smooth (above 30 FPS) and consistent.

## Player manual

none (moods per battle are described by TASK-324).

## Out of scope

- Changing HIGH (the follow-ups do), a mood per battle (TASK-324), HUD (TASK-327), destruction (TASK-326).

## Implementation notes

### Criteria left open

- ULTRA limits: averages, p95 and the distance to HIGH hold; "no hitch worse than HIGH" does not (`stress` 94 to 102 ms against 84 to 86 ms; as before this task).
- Load and memory: within the limits and ULTRA starts on `suwalki_battle`; playing on it is left to the playtest.
- Frame suite gate: HIGH passed one of three runs after the fixes, ULTRA exits 3; nothing recorded, see "Frame times".

### Faults found and fixed

Eight scene views in five moods, worst first: black shade in the four moods besides storm; far forest like fish scales; reeds from 400 m as pale pads with cut edges; rivers from above nearly white; lane dashes of far roads brighter than walls; hard pale line at the horizon in storm; lit windows at noon; worn path close up a blur; nothing wet in the rain; expressway barriers a white band. All ten are fixed; what is left is listed at the end.

### What changed

- **Moods** (`data/visuals/moods/`): clear, haze, rain and dusk got their own ambient light, exposure and haze; the storm light is untouched except for the band at the horizon. Lit windows follow the mood (`window_light`: none at noon, more than double at dusk).
- **Morning after rain is wet**: `BattleMood` group "Wet", global `scene_wet`, `scene_wet.gdshaderinc`, shader variants with `SCENE_WET` (`SceneGround.WET_SHADERS`: ground, roofs, roads; no other shader is compiled again). The far land darkens with them. Puddles on yards, roads and flat roofs. No texture, material or sampler added.
- **Far forest** (`canopy.gdshader`): standing crowns met by the view ray instead of flat scales; stand sides no longer slant; crowns under a pixel melt to their mean in shape, colour, shade and gaps.
- **Rivers** mirror the reeds and bushes of their bank instead of the pale low sky (`SceneWater.river_bank_m`, `river_bank_share`).
- **Reeds from afar** have an uneven foot and dark feet; no pads with cut edges.
- **Far roads**: lane lines as faint as their share of a pixel; the barriers of the expressway were a white band and are now as light as weathered concrete; only bright tones are held back, dark posts and sign pictures keep theirs (`road_furniture.gdshader`).
- **Horizon** of the storm: a soft band instead of a hard pale line (`horizon_deg`, `horizon_light`).
- **Tools**: `SCREENSHOT_SHOTS=seq:<x>;<z>;<yaw>;<distance>;<frames>;<step m>` keeps every frame of a slow camera move or a still camera; the `Timing:` line of `tools/screenshot.sh` also prints the video memory.

ADR 0055 has the reasons.

### Tonal order (linear brightness ground / road / sunlit wall, final ULTRA)

| View | storm | clear | haze | rain | dusk |
|---|---|---|---|---|---|
| scene_estate_main | 0.078 / 0.128 / 0.465 | 0.129 / 0.290 / 0.517 | 0.072 / 0.179 / 0.433 | 0.048 / 0.108 / 0.402 | 0.066 / 0.113 / 0.452 |
| scene_estate_200 | 0.073 / 0.153 / 0.573 | 0.168 / 0.325 / 0.540 | 0.096 / 0.213 / 0.576 | 0.059 / 0.132 / 0.553 | 0.041 / 0.117 / 0.506 |
| scene_estate_700 | 0.078 / 0.144 / 0.458 | 0.129 / 0.321 / 0.513 | 0.071 / 0.199 / 0.426 | 0.038 / 0.117 / 0.396 | 0.067 / 0.129 / 0.448 |
| scene_estate_1500 | 0.108 / 0.143 / 0.338 | 0.234 / 0.270 / 0.406 | 0.135 / 0.197 / 0.320 | 0.091 / 0.092 / 0.293 | 0.060 / 0.130 / 0.322 |
| scene_estate_street | 0.075 / 0.068 / 0.597 | 0.138 / 0.134 / 0.551 | 0.098 / 0.103 / 0.583 | 0.062 / 0.070 / 0.558 | 0.012 / 0.046 / 0.493 |
| scene_lake_main | 0.047 / 0.089 / 0.236 | 0.223 / 0.355 / 0.436 | 0.121 / 0.211 / 0.392 | 0.060 / 0.139 / 0.339 | 0.084 / 0.124 / 0.332 |
| scene_lake_200 | 0.050 / 0.078 / 0.224 | 0.229 / 0.309 / 0.415 | 0.126 / 0.186 / 0.379 | 0.063 / 0.162 / 0.329 | 0.079 / 0.130 / 0.328 |
| scene_lake_700 | 0.060 / 0.118 / 0.244 | 0.241 / 0.285 / 0.276 | 0.105 / 0.172 / 0.255 | 0.081 / 0.099 / 0.212 | 0.086 / 0.108 / 0.254 |

One patch per surface and view, checked by eye to hold nothing else. The order holds in all moods with these exceptions:

- `scene_estate_street` has no road in the sun; the `road` number is a trodden path, as dark as the grass beside it.
- clear, `scene_lake_700`: the road (0.285) is as bright as the wall (0.276), a beige tower with dark windows; the white houses beside the road reach 0.65.
- rain, `scene_estate_1500`: open ground and road are equal (0.091 / 0.092); the ground there is an open field of light soil.
- The clear mood's 0.325 against 0.327 at 200 m in the first version of this table was a wall patch with a strip of dark roof in it; the plain wall is 0.540. The clear mood's roads were left alone: how bright asphalt is belongs to `SceneLook` and applies to all moods, so data alone cannot darken one mood's roads.

### [AUTONOMOUS DECISION]

- The storm light stays as approved in review 1; only the horizon band changed. The other moods were tuned to it.
- Wetness is compiled in only in a wet mood, so dry moods pay nothing; the price is one more shader compile of the five wet shaders at the first wet battle: 64 s, once (scene built 126 s instead of 62; the same five take 61 s in a dry mood at the very first ULTRA battle).
- No sun glint on wet roads: Godot's specular light made the road shader compile for 50 to 70 s.
- The far forest got standing crowns although `overview` pays 0.55 ms for it: flat scales were the worst fault of the 700 m and 1500 m views. Its code is compiled out on HIGH.
- The step at the edge of the drawn world in rain (far land against terrain, camera 3.5 km away) went from 1.25 to 1.19 times brighter; in storm it is 1.03. Making the far land smoother as well changed nothing and was taken out again. The rest stays: two attempts.
- Vehicle tracks keep the dry, pale look in rain; they belong to a different layer (follow-up list).
- The README shot shows HIGH, which did not change, so it was not rendered again.

### Technique table

ULTRA without the part against the full ULTRA, storm, average ms in `scene_estate_main` / `_200` / `_street` / `scene_lake_200`. Runs of the same code differ by up to 0.2 ms. Video memory is given out in blocks of 64 MB, so "≤ 64" means the part tips one block. Load is one run without the part against three full runs (46.2 to 46.8 s with engine start); "below noise" is under 1 s. All of ULTRA together adds 2.3 to 2.6 s.

| Technique | ms | Video memory, MB | Load | Verdict |
|---|---|---|---|---|
| Mood: light, clouds, grade | on HIGH: +0.06 / 0.25 / 0.23 / 0.00 | about 20 | not clear (one run, 5 s slower without mood and scene than without the scene) | goes to HIGH (after TASK-328) |
| Ground, streets, far land, water paint cap | on HIGH, far forest included, on top of the mood: +0.5 / 0.3 / 0.1 / 0.6; `_1500` +0.8, `scene_lake_700` +0.9 | not separable | not measured alone | goes to HIGH, without the far forest crowns (after TASK-328) |
| Far forest crowns | +0.1 here; `overview` +0.55, `start` up to +0.5, `mid` +0.36 (against the parent) | not measured (nothing added) | not measured (one shader) | stays ULTRA |
| Water of lakes and rivers, reeds | 0 / 0 / 0 / +0.6; on HIGH +0.5 at `scene_lake_main` and `_200`, +0.2 at `_700` | ≤ 64 | below noise (-1 s) | to HIGH only when 0.4 ms cheaper |
| Facades, balconies, roof clutter | +1.6 / 1.4 / 1.3 / 2.2; `scene_lake_700` +2.7 | ≤ 64 | below noise | stays ULTRA |
| Near tree models | +0.2 / 0.4 / 0.7 / 0.3 | ≤ 64 | not clear: one run without them was 7 s slower | stays ULTRA |
| Town green | +0.2 / 0.4 / 0.5 / 1.3 | ≤ 64 | below noise | stays ULTRA |
| Cars, balcony things, boats, unit ground contact | +1.3 / 1.5 / 1.7 / 0.5 | ≤ 64 | below noise | stays ULTRA |
| Lake and bank plants | 0 / 0 / 0 / +0.3 | 0 | below noise | stays ULTRA |
| Wet surfaces (rain mood) | +1.05 / 1.0 / 0.9 / 0.9 | 0 | below noise; one-time compile 64 s | stays ULTRA |
| Ambient occlusion at door size | +0.3 / 0.3 / 0.4 / 0.2 | not measured | not measured | stays ULTRA |
| Bounced light (SSIL) | +0.1 / 0.1 / 0.2 / 0 | not measured | not measured | stays ULTRA, small gain |
| Sun shafts | +0.7 / 0.6 / 0.7 / 0.6 | not measured | not measured | stays ULTRA |
| Four shadow cascades | -0.7 / -0.2 / +0.7 / +1.0 | not measured | not measured | stays ULTRA |
| SSR, SDFGI, probes, 8192 atlas, ray-marched clouds, TAA / MSAA on top (317b); planar mirror (317e) | – | – | – | dropped |

**The bundle for HIGH**, measured as ULTRA with everything else switched off, against HIGH (mean of two runs), all eight scene views: mood +0.06 on average (-0.11 to +0.25); mood + ground + streets + far land + far forest +0.63 (+0.34 to +0.82); the same with water up to +1.18 at the lakes. So mood and ground fit into +0.8 ms, water does not. `stress`, `in_forest` and the other suite views were not measured with the bundle. HIGH `stress` stands at 15.8 to 16.3 of 16.6 ms, so **TASK-328 comes first**.

### Follow-ups (rows and files written by game-designer)

1. TASK-328, first: HIGH `stress` to 15.8 ms or less, including its first frame of 85 ms. Frees at least 0.5 ms.
2. TASK-332: HIGH takes the mood light, cloud sky and grade: +0.1 ms (up to 0.25).
3. TASK-333: HIGH takes the ground and street materials, far land and the water paint cap, with the old far forest: +0.4 to 0.5 ms (estimate; 0.57 measured with the far forest).
4. TASK-334: cheaper lake and river shader (mirror and shore lookups): -0.4 ms at the lakes on ULTRA.
5. TASK-335: HIGH takes that water: +0.1 ms (estimate), only after 4.
6. TASK-336: ULTRA far forest cheaper in `overview`: -0.4 ms.
7. TASK-337: ULTRA wet tracks and a sun glint on wet roads: +0.1 ms (estimate).
8. TASK-338: ULTRA yard asphalt with kerbs, worn paths with natural ends, more yard cars: +0.2 ms (estimate).
9. TASK-339: ULTRA simple window pattern on buildings beyond 2 km: +0.1 ms (estimate).
10. TASK-340: ULTRA tree models with bent, uneven branches near the camera: 0 to +0.3 ms (estimate).
11. TASK-341: colour of the river mouth on `suwalki_battle`.

### Frame times

The parent is c39fb165, measured in alternation with the final code, Chrome open for both. `Recorded` are the last rows of `docs/perf/history.csv`. HIGH: three runs before the review fixes, on an evening when the machine was 0.2 to 0.6 ms slower, and the last three after them, when it was as fast as at the recording. ULTRA: only runs after the fixes, two each in storm, one each in rain (the parent has no wet surfaces). Tables further down that date from before the fixes say so.

**HIGH**, ms (1920x1061, warm)

| View | Final avg | p95 | Hitch | Draws | k tris | Parent avg | Parent hitch | Recorded avg |
|---|---|---|---|---|---|---|---|---|
| start | 9.95 / 9.93 / 9.95 / 9.62 / 9.68 / 9.62 | 10.21 | 10.3 / 10.3 / 10.4 / 9.8 / 9.9 / 9.8 | 562 | 1187 | 9.96 / 9.91 / 9.93 | 10.4 / 10.3 / 10.3 | 9.68 |
| overview | 8.94 / 8.92 / 8.93 / 8.65 / 8.70 / 8.62 | 9.22 | 10.4 / 9.2 / 9.3 / 8.9 / 8.9 / 8.9 | 538 | 566 | 8.94 / 8.90 / 8.92 | 9.3 / 14.8 / 9.5 | 8.72 |
| mid | 13.20 / 13.20 / 13.21 / 12.81 / 12.87 / 12.82 | 13.49 | 13.8 / 14.0 / 14.0 / 16.9 / 13.4 / 13.3 | 741 | 1955 | 13.19 / 13.09 / 13.20 | 15.0 / 13.7 / 13.8 | 13.02 |
| shore | 11.89 / 11.87 / 11.90 / 11.60 / 11.68 / 11.51 | 12.14 | 12.3 / 12.1 / 12.2 / 12.0 / 12.0 / 11.7 | 714 | 1994 | 11.91 / 11.80 / 11.85 | 12.2 / 12.2 / 12.2 | 11.68 |
| in_forest | 13.50 / 13.38 / 13.52 / 13.42 / 13.05 / 13.25 | 13.98 | 14.1 / 14.0 / 14.1 / 13.8 / 13.7 / 13.7 | 655 | 3473 | 13.76 / 13.41 / 13.36 | 14.4 / 14.1 / 13.9 | 13.20 |
| crop_field | 13.00 / 12.99 / 12.98 / 12.68 / 12.76 / 12.55 | 13.31 | 13.6 / 14.3 / 13.7 / 13.2 / 13.3 / 13.1 | 574 | 1459 | 13.05 / 13.01 / 13.09 | 13.8 / 13.7 / 13.8 | 12.66 |
| village | 11.93 / 12.03 / 12.07 / 11.76 / 11.76 / 11.56 | 12.47 | 13.2 / 13.6 / 13.6 / 12.1 / 12.2 / 11.9 | 542 | 1355 | 12.01 / 12.09 / 12.04 | 14.6 / 12.7 / 19.4 | 11.75 |
| first_fight | 13.94 / 13.85 / 13.64 / 13.17 / 13.25 / 12.91 | 14.34 | 14.8 / 19.3 / 15.1 / 14.5 / 14.4 / 14.7 | 666 | 1658 | 13.97 / 13.76 / 13.76 | 25.7 / 23.0 / 14.8 | 13.16 |
| stress | 16.34 / 16.27 / 16.29 / 15.81 / 15.84 / 15.59 | 16.83 | 83.7 / 84.4 / 85.6 / 83.6 / 84.1 / 85.0 | 867 | 2958 | 16.32 / 16.32 / 16.35 | 85.8 / 85.0 / 83.7 | 15.81 |
| town | 11.10 / 11.10 / 11.13 / 10.80 / 10.83 / 11.79 | 15.29 | 11.6 / 14.7 / 13.9 / 13.1 / 15.6 / 16.1 | 764 | 2252 | 13.70 / 10.95 / 11.15 | 389.8 / 17.7 / 15.8 | 10.83 |
| scene_estate_main | 10.05 / 10.05 / 10.12 / 9.94 / 9.80 / 9.93 | 10.60 | 11.6 / 17.1 / 11.7 / 11.3 / 11.0 / 10.7 | 547 | 1241 | 10.08 / 10.13 / 10.13 | 22.1 / 12.9 / 14.5 | 9.84 |
| scene_estate_200 | 10.20 / 10.28 / 10.34 / 10.05 / 9.97 / 10.07 | 10.62 | 11.4 / 10.9 / 10.7 / 10.2 / 10.2 / 10.2 | 543 | 1242 | 10.29 / 10.29 / 10.31 | 10.7 / 13.2 / 10.7 | 9.96 |
| scene_estate_700 | 10.05 / 10.00 / 10.04 / 9.75 / 9.67 / 9.77 | 10.34 | 10.4 / 10.3 / 12.1 / 9.9 / 10.6 / 10.0 | 575 | 1317 | 10.05 / 10.02 / 10.01 | 10.4 / 10.5 / 10.4 | 9.71 |
| scene_estate_1500 | 10.16 / 10.14 / 10.12 / 9.77 / 9.78 / 9.79 | 10.44 | 10.5 / 10.5 / 10.5 / 10.1 / 10.2 / 10.0 | 575 | 1245 | 10.12 / 10.13 / 10.07 | 10.6 / 10.4 / 10.5 | 9.82 |
| scene_estate_street | 10.18 / 10.20 / 10.08 / 9.93 / 9.98 / 9.97 | 10.47 | 11.7 / 10.5 / 11.7 / 11.9 / 11.7 / 11.7 | 558 | 1288 | 10.12 / 10.27 / 10.22 | 12.5 / 13.7 / 12.1 | 10.01 |
| scene_lake_main | 12.06 / 12.11 / 12.06 / 11.78 / 11.69 / 11.77 | 12.51 | 14.5 / 13.9 / 14.6 / 12.4 / 14.1 / 12.3 | 658 | 2558 | 12.09 / 12.09 / 12.00 | 14.1 / 13.7 / 13.8 | 11.79 |
| scene_lake_200 | 12.93 / 12.93 / 12.84 / 12.57 / 12.55 / 12.54 | 13.17 | 13.5 / 13.5 / 13.5 / 13.1 / 13.3 / 13.1 | 664 | 2528 | 12.92 / 12.89 / 12.79 | 13.4 / 13.5 / 13.4 | 12.64 |
| scene_lake_700 | 11.50 / 11.58 / 11.45 / 11.17 / 11.20 / 11.15 | 11.82 | 15.5 / 12.0 / 11.9 / 11.4 / 11.5 / 11.3 | 684 | 2491 | 11.48 / 11.50 / 11.55 | 11.9 / 11.9 / 11.8 | 11.15 |

**ULTRA storm**, ms (1920x1061, warm)

| View | Final avg | p95 | Hitch | Draws | k tris | Parent avg | Parent hitch | Recorded avg |
|---|---|---|---|---|---|---|---|---|
| start | 14.83 / 14.87 | 14.98 | 15.0 / 15.2 | 733 | 2153 | 14.90 / 14.35 | 16.7 / 14.7 | 14.34 |
| overview | 11.79 / 11.86 | 12.00 | 12.0 / 12.1 | 601 | 605 | 11.31 / 11.25 | 11.5 / 11.6 | 11.34 |
| mid | 17.37 / 17.36 | 17.59 | 20.1 / 19.6 | 997 | 4235 | 16.99 / 17.02 | 19.4 / 19.6 | 16.83 |
| shore | 15.38 / 15.31 | 15.49 | 17.2 / 16.6 | 946 | 4246 | 15.15 / 15.24 | 15.5 / 16.6 | 15.11 |
| in_forest | 22.22 / 21.92 | 22.61 | 25.5 / 24.5 | 899 | 11296 | 22.22 / 22.32 | 25.5 / 25.6 | 22.00 |
| crop_field | 16.03 / 16.25 | 16.52 | 18.6 / 18.9 | 715 | 2951 | 16.00 / 15.78 | 18.6 / 18.5 | 15.97 |
| village | 15.11 / 15.11 | 15.41 | 16.9 / 17.0 | 733 | 3048 | 14.95 / 14.81 | 16.8 / 16.6 | 14.98 |
| first_fight | 16.94 / 16.96 | 17.31 | 19.4 / 19.6 | 825 | 3338 | 16.78 / 16.85 | 17.2 / 28.6 | 16.85 |
| stress | 19.89 / 19.75 | 20.59 | 101.7 / 100.5 | 1111 | 5287 | 19.62 / 19.86 | 101.2 / 101.2 | 19.88 |
| town | 16.59 / 16.59 | 16.93 | 19.5 / 19.5 | 1019 | 4890 | 16.53 / 16.49 | 19.3 / 19.3 | 16.51 |
| scene_estate_main | 14.97 / 15.02 | 15.34 | 17.1 / 17.2 | 759 | 3526 | 14.80 / 14.93 | 17.0 / 17.1 | 14.98 |
| scene_estate_200 | 15.26 / 15.32 | 15.42 | 15.6 / 15.6 | 774 | 4310 | 15.26 / 15.28 | 16.9 / 15.5 | 15.21 |
| scene_estate_700 | 14.88 / 14.79 | 14.99 | 15.1 / 15.6 | 804 | 3562 | 14.84 / 14.86 | 16.4 / 15.4 | 14.91 |
| scene_estate_1500 | 14.86 / 14.90 | 14.99 | 15.2 / 15.0 | 783 | 2543 | 14.76 / 14.81 | 15.0 / 15.0 | 14.84 |
| scene_estate_street | 15.62 / 15.70 | 15.78 | 15.8 / 17.4 | 806 | 5137 | 15.63 / 15.63 | 15.9 / 15.9 | 15.70 |
| scene_lake_main | 20.07 / 20.03 | 20.35 | 20.5 / 23.4 | 1029 | 6178 | 19.94 / 20.04 | 20.5 / 23.0 | 20.12 |
| scene_lake_200 | 20.48 / 20.52 | 20.69 | 21.2 / 21.0 | 1007 | 5904 | 20.47 / 20.39 | 21.1 / 20.9 | 20.34 |
| scene_lake_700 | 18.96 / 19.07 | 19.22 | 19.2 / 19.8 | 1020 | 5550 | 18.95 / 18.89 | 19.9 / 19.7 | 18.99 |

**ULTRA rain**, ms (1920x1061, warm)

| View | Final avg | p95 | Hitch | Draws | k tris | Parent avg | Parent hitch | Recorded avg |
|---|---|---|---|---|---|---|---|---|
| start | 15.82 | 15.95 | 16.1 | 732 | 2153 | 14.30 | 14.5 | 14.34 |
| overview | 12.97 | 13.08 | 13.2 | 606 | 613 | 11.29 | 11.5 | 11.34 |
| mid | 18.32 | 18.54 | 21.0 | 994 | 4213 | 16.95 | 19.6 | 16.83 |
| shore | 16.20 | 16.32 | 16.9 | 936 | 4209 | 15.04 | 16.2 | 15.11 |
| in_forest | 22.74 | 23.28 | 26.1 | 898 | 11116 | 21.76 | 25.2 | 22.00 |
| crop_field | 17.52 | 17.78 | 20.2 | 714 | 2945 | 15.93 | 18.6 | 15.97 |
| village | 16.61 | 16.94 | 18.7 | 733 | 3039 | 14.96 | 16.9 | 14.98 |
| first_fight | 18.27 | 18.58 | 28.9 | 831 | 3325 | 16.77 | 17.3 | 16.85 |
| stress | 21.54 | 22.26 | 100.9 | 1105 | 5253 | 19.64 | 101.1 | 19.88 |
| town | 17.90 | 18.30 | 20.8 | 1018 | 4887 | 16.55 | 19.5 | 16.51 |
| scene_estate_main | 16.01 | 16.31 | 18.0 | 754 | 3499 | 14.88 | 17.1 | 14.98 |
| scene_estate_200 | 16.24 | 16.29 | 16.6 | 773 | 4303 | 15.22 | 15.4 | 15.21 |
| scene_estate_700 | 15.85 | 16.00 | 16.2 | 799 | 3526 | 14.69 | 15.9 | 14.91 |
| scene_estate_1500 | 15.94 | 16.03 | 16.1 | 783 | 2543 | 14.81 | 15.0 | 14.84 |
| scene_estate_street | 16.40 | 16.53 | 16.7 | 801 | 5109 | 15.58 | 15.8 | 15.70 |
| scene_lake_main | 21.15 | 21.53 | 23.4 | 1027 | 6172 | 19.90 | 20.5 | 20.12 |
| scene_lake_200 | 21.43 | 21.67 | 22.9 | 1003 | 5891 | 20.35 | 21.0 | 20.34 |
| scene_lake_700 | 20.20 | 20.35 | 20.5 | 1020 | 5552 | 18.92 | 20.9 | 18.99 |

- **Gate: open, nothing recorded, `history.csv` untouched.** After the review fixes `--compare` on HIGH ran three times: exit 3 for a single hitch in `mid` (16.9 ms, average 0.21 below the record), exit 0, and exit 3 for `town` +0.96 ms in the run that was to be recorded (10.80 and the record 10.83 in the others; its row was taken back). So HIGH passes on a quiet machine, but not each time. Of the parent's three runs two failed on the slower evening.
- HIGH equals its parent, and in the last runs the recorded rows, in every view, that one `town` run aside.
- ULTRA in storm against its parent (means of two): `overview` +0.55, `mid` +0.36, `start` about +0.5 (one of the two parent runs was slow there), all others within -0.2 to +0.25 ms. Before the fixes `overview` was +0.80, `start` +0.64, `mid` +0.47 and `first_fight` +0.43. The far forest now skips its second block of crowns where the view is steep.
- ULTRA also exits 3: `overview` +0.52, `mid` +0.54, `start` +0.53 against the recorded rows are real costs of the far forest, not the machine.
- ULTRA in rain costs 0.8 to 1.9 ms more than the parent (`stress` 21.54, `in_forest` 22.74 ms, p95 23.28).
- Highest ULTRA average 22.7 ms (rain, `in_forest`), 22.99 ms with the near layers on; highest p95 23.3 ms; ULTRA - HIGH at most 9.4 ms (rain, `scene_lake_main`).
- Hitches: `stress` drops one frame of 100 to 102 ms on ULTRA (parent 101) and 84 to 86 ms on HIGH, so "no hitch worse than HIGH" is not met there, as before this task.

Near layers on (`SCREENSHOT_NEAR=1`), ULTRA storm, avg (before the fixes, slower machine): start 15.32, overview 12.35, mid 19.14, shore 16.40, in_forest 22.99, crop_field 17.62, village 16.75, first_fight 18.85, stress 22.06 (p95 22.77), town 18.03, scene_estate_main 16.70, _200 16.44, _700 16.47, _1500 16.67, _street 16.65, scene_lake_main 22.09, _200 22.26, _700 21.06.

ULTRA by mood, avg ms (p95 at most 22.32 in all; before the fixes, slower machine):

| View | storm | clear | haze | rain | dusk |
|---|---|---|---|---|---|
| scene_estate_main | 15.34 | 14.63 | 15.46 | 16.48 | 15.54 |
| scene_estate_200 | 15.71 | 14.59 | 15.91 | 16.72 | 15.89 |
| scene_estate_700 | 15.16 | 14.50 | 15.35 | 16.28 | 15.14 |
| scene_estate_1500 | 15.20 | 14.80 | 15.43 | 16.44 | 15.26 |
| scene_estate_street | 16.06 | 14.75 | 15.99 | 16.66 | 16.23 |
| scene_lake_main | 20.68 | 20.04 | 20.77 | 21.69 | 20.89 |
| scene_lake_200 | 21.06 | 19.98 | 21.03 | 22.04 | 21.24 |
| scene_lake_700 | 19.61 | 18.92 | 19.74 | 20.65 | 19.95 |

Two single frames stood out: haze `scene_lake_main` 34.8 ms, dusk `scene_lake_700` 37.1 ms (suite limit for a hitch: 50 ms).

### HIGH picture

msaa4, clouds and wind frozen, same Windows mirror, mean difference of 255: parent c39fb165 against itself 0.000 to 0.111, parent against new 0.001 to 0.120, over the eight scene views and start, overview, mid, shore, in_forest, crop_field, village, town. No view differs by more than 0.013 beyond the parent's own two renders. Passes the parent + 0.5 test. `first_fight` and `stress` were not compared.

### Load and video memory

| | ULTRA | HIGH |
|---|---|---|
| `contact_battle`, scene built (warm disk) | 25.9 s | 23.6 s |
| `contact_battle`, rain | 26.3 s | – |
| `suwalki_battle` | 21.5 s | 19.4 s |
| Video memory `contact_battle` estate / lake view | 2685 / 2749 MB | 2467 MB |
| Video memory `suwalki_battle` | 2389 MB | 2234 MB |

ULTRA starts and renders on both. Playing a full turn there was not tested (human playtest).

Sampler descriptors at 1024, near layers on, 150 units, 40 wrecks, 500 craters at the lake, two battles in one process: no error in storm and rain; video memory 2749 to 2957 MB in the first, 3041 to 3185 MB in the second battle. The project keeps 2048.

### Motion

`SCREENSHOT_SHOTS=seq:` on ULTRA and HIGH; consecutive frames compared tile by tile after removing the camera's shift. Mean change in grey levels:

| Sequence | ULTRA | HIGH |
|---|---|---|
| Still camera, lake | 0.88 | 0.84 |
| 0.5 m per frame at 200 m, estate / lake | 2.05 / 2.44 | 1.83 / 2.33 |
| 1.5 m per frame at 700 m, estate / lake | 1.95 / 2.18 | 1.79 / 2.14 |
| Zoom 200 to 430 m, tiles that jump | 47 | 140 |

No LOD pop or flicker found. The busiest places are the edge of the tree mirror on the water and the reeds. **Not judged:** smoothness at the real frame rate, long flights, wind over time, chunks that load for the first time, rain and the other moods in motion.

### What still falls short

- Water mirrors no houses, bridges or jetties.
- Branches of some trees are stiff and straight up close.
- Buildings beyond 2 km are plain boxes.
- Few cars in yards, none visible from afar.
- Asphalt patches in yards have no kerb; worn paths end in a round blob.
- The farthest forest melts into a dark mass seen from above.
- In rain the land beyond the drawn world is 1.19 times brighter than the terrain at the seam (dry: 1.03).
- After rain the tracks stay pale and the sun has no glint on wet roads.
- Expressway barriers are still a light line from afar.
- The river mouth at (27.42; 18.99) on `suwalki_battle` is 7 to 12 % darker than the lake.
- `stress` drops its first frame (85 to 100 ms) on both levels.

No new assets were added.

**Closing decision (2026-12-28)** [AUTONOMOUS DECISION]: closed as done and handed over for review 2 with these criteria open: the frame suite gate (HIGH equals its parent; ULTRA is within its hard limits, but `overview`, `mid` and `start` cost 0.52 to 0.54 ms more than the recorded rows because of the far forest, after two optimisation attempts, see TASK-336; nothing recorded), the one-frame hitch in `stress` (TASK-328), and a played turn on `suwalki_battle` (playtest). What goes to HIGH is the human's decision in review 2.
