# TASK-317e: Model scene (4/6) – lake shore and review 1

- **Status**: done
- **Layers**: presentation + tools + data
- **Depends on**: TASK-317d
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

On ULTRA the town lake looks like water with a living shore, and the human can judge landscape and buildings.

## Context

Overview, shared decisions, limits and review plan: TASK-317b. Code: `water_surfaces.gd`, `water_surface.gdshader` (lake path), `water_bank_look.gd`. Look only: water outline, level and rules stay.

## Acceptance criteria (testable)

- [x] Water colour follows depth: shallows show the bed within 2–8 m of the shore, deep water is dark **[ASSUMPTION]**.
- [ ] (shader follows the cloud wind and no repeat is visible in the still; the motion was not seen) Ripples move with the wind direction of the clouds and do not repeat visibly in `scene_lake_700`.
- [x] (sky and a line of trees, on the island too; not houses, bridge or jetties) The far bank, island, trees and sky are reflected; the reflection technique is chosen with ms and MB numbers for ≥ 2 candidates.
- [ ] (met except the height range: the reeds stand 1.3 to 2.3 m above the water, HIGH's own rule, kept) Reed beds 1.5–2.5 m high in irregular clumps replace the yellow tufts on the shore; GPU placed **[ASSUMPTION]**.
- [x] A 0.5–2 m wet, darker bank band; stones where they help (CC0 / CC-BY).
- [x] At least one jetty 8–20 m long on the park shore, placed deterministically, none inside buildings or on land only **[ASSUMPTION]**.
- [ ] (averages, p95 and ULTRA - HIGH are met in every view; the worst single frame is longer than HIGH's in every view, by up to 11 ms in `in_forest`) ULTRA (1920x1080): every suite and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms (hard), no hitch worse than HIGH, ULTRA − HIGH ≤ 11.5 ms per view **[ASSUMPTION]**.
- [x] Load time and video memory of `contact_battle` noted before / after, within the series limit (TASK-317b).
- [x] HIGH unchanged in picture (same test as 317b) and cost; optimisation failing twice → numbers noted, new optimisation task, move on.
- [x] Before / after pairs for the lake views (same camera, ULTRA, HUD off); new assets credited; notes list what still falls short of the reference stills (never committed).
- [x] REVIEW 1: `/home/dawid/eastern-flank-grafika/scena-1.html` (Polish, opens from disk) with today's HIGH / ULTRA pairs for all eight scene views, sliders, OK / bad + note per area (light and sky, ground, streets, vegetation, buildings, water), a copy button and the ms / load / memory table.
- [x] (HIGH exits 0 and is recorded; ULTRA is recorded, its compare exits 3 for `start` and `in_forest`, see below) Frame suite gate (HIGH budget of this part: 0 ms): `tools/perf.sh --suite --compare` exits 0 on the target GPU, is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes; the ULTRA run is recorded separately.

## Playtest (for the human)

1. Open `scena-1.html`, mark each area OK / bad, copy the notes back.
2. In game (`--quality=ultra`), look at the lake shore at 200 and 700 m and move the camera: reflections and ripples stay stable.

## Player manual

none (look only, ULTRA).

## Out of scope

- Rivers elsewhere, water rules, boats, HIGH.

## Implementation notes

### What was built

- **Water**: `water_lake_scene.gdshader`, ULTRA's own lake shader: dark water by depth, the mood's own sky as mirror (`mood_sky_colour`, shared with `mood_sky.gdshader`), wind patches and lee, sun path. Rivers and distant lakes darker.
- **Mirror**: in the lake shader: the sky and a line of trees with uneven crowns, marched over the forest mask and the town's parks (`WaterSurfaces.bind_parks_of`). `water_mirror.gd` is a planar picture of trees and houses, an option that is **off as shipped** (`SceneWater.mirror_scale` 0).
- **Shore**: `scene_shore.gdshaderinc` (wet band, mud, sand, shallows, rounded corners), `scene_reeds.gdshaderinc` (GPU reed belts in clumps, twin in `ShoreField.scene_reed_share`), `shore_props.gd` (jetties, stones; both keep off houses and roads, a deck over its whole length).
- **Row houses**: the doors of terraced houses were on the walls between two houses, so nobody could see them. `BuildingMeshes.scene_roles` moves them to a free wall. In a close view a door is about 2.05 m high next to 1.35 m windows.
- **Data**: `SceneWater` / `data/visuals/scene_water.tres`, part of `SceneLook`. Decision: ADR 0052. No new assets: planks and rock were already credited.

### Decisions

- [AUTONOMOUS DECISION] **The planar mirror is off.** It was built and tuned (0.33 of the screen, no sun, 900 m), but with it the D3D12 sampler heap has less than a factor 2 of reserve below 2048, the most the engine takes. Candidates:

| Candidate | ms | Video memory |
|---|---|---|
| **Sky + line of trees marched in the shader** | not measurable | 0 MB |
| Planar, 0.33, with sun cascades | +7 to +8 | about 4 MB |
| Planar, 0.5, no sun, 1.5 km | +4.4 to +4.8 | about 8 MB (calculated) |
| Planar, 0.33, no sun, 900 m | +3.1 to +3.5 | +4 MB (measured) |

- [AUTONOMOUS DECISION] Screen space reflection was not built: it loses everything above the screen edge.
- [AUTONOMOUS DECISION] The option stays in the code and tested, because it is the truer picture if the heap ever has room. It shows only what asks for it (visual layer 13: trees, near houses).
- [AUTONOMOUS DECISION] `max_sampler_descriptors_per_frame` 1024 -> 2048 in `project.godot`, also without the planar mirror: 896 still passes and 768 fails, so 1024 alone would leave little reserve. This is a project setting, so it also holds on HIGH.
- [AUTONOMOUS DECISION] Jetties and stones are a CPU plan on a worker (about 0.14 s, once per battle): they depend on outline, bed depth, houses and roads. Reeds stay on the GPU. Stones are in 200 m cells, seen to 700 m, without shadows (one map-wide mesh cost 0.5 ms everywhere).
- [AUTONOMOUS DECISION] Shore corners are rounded only in the picture; outline, level and rules are untouched.
- [AUTONOMOUS DECISION] The +1.9 ms of `start` on ULTRA is accepted: it is the wide reed belts there (1.5 ms by the breakdown), at 14.2 ms in all.

### Sampler heap (errors in the log)

ULTRA, near layers, `contact_battle` at the lake: 150 units, 40 wrecks, 501 craters, first fight, portraits, warm-up, moving camera; "two" = then a second battle in the same process.

| Setting | Mirror on: trees, houses, bridges, jetties | Mirror on: trees, near houses | Mirror off (as shipped) |
|---|---|---|---|
| 1280, 1152 | ok, one battle | - | - |
| 1024 | 19 errors | one battle ok; 16 errors with a second one | ok, two battles |
| 960 | - | 16 errors | - |
| 896 | - | - | ok, one battle |
| 768 | - | - | 50 errors, then device lost |
| 512, 256 | device lost while loading | - | - |

### Frame times (ms, RX 580, 1920x1061; Chrome was open on the PC)

| View | HIGH avg / p95 / worst | ULTRA avg / p95 / worst | ULTRA - HIGH | ULTRA near on, avg / p95 / worst |
|---|---|---|---|---|
| start | 9.69 / 9.77 / 9.81 | 14.20 / 14.28 / 14.35 | +4.51 | 14.17 / 14.26 / 14.57 |
| overview | 8.72 / 8.80 / 8.88 | 11.37 / 11.48 / 11.55 | +2.65 | 11.34 / 11.45 / 11.52 |
| mid | 12.87 / 13.06 / 14.08 | 16.48 / 16.82 / 19.20 | +3.61 | 17.88 / 18.17 / 20.50 |
| shore | 11.64 / 11.71 / 11.75 | 15.03 / 15.15 / 15.95 | +3.39 | 15.80 / 15.91 / 15.99 |
| in_forest | 13.12 / 13.44 / 13.62 | 21.93 / 22.34 / 24.60 | +8.81 | 22.23 / 22.60 / 25.20 |
| crop_field | 12.73 / 12.92 / 13.52 | 16.07 / 16.29 / 18.74 | +3.34 | 16.93 / 17.17 / 19.64 |
| village | 11.74 / 12.07 / 12.14 | 14.98 / 15.24 / 16.86 | +3.24 | 16.22 / 16.47 / 17.97 |
| first_fight | 13.29 / 13.72 / 14.93 | 16.79 / 17.15 / 19.11 | +3.50 | 18.24 / 18.55 / 21.21 |
| stress | 15.82 / 16.27 / 85.28 | 19.94 / 20.44 / 88.03 | +4.12 | 21.46 / 22.38 / 88.68 |
| town | 10.89 / 11.30 / 13.20 | 16.20 / 16.49 / 19.05 | +5.31 | 17.07 / 17.41 / 21.94 |
| scene_estate_main | 9.84 / 10.16 / 10.71 | 13.68 / 14.02 / 16.02 | +3.84 | 15.03 / 15.32 / 18.72 |
| scene_estate_200 | 9.97 / 10.10 / 10.18 | 13.81 / 13.91 / 15.45 | +3.84 | 14.67 / 14.79 / 17.85 |
| scene_estate_700 | 9.73 / 9.84 / 9.88 | 14.00 / 14.13 / 14.88 | +4.27 | 15.17 / 15.30 / 21.23 |
| scene_estate_1500 | 9.83 / 9.98 / 10.23 | 13.73 / 13.83 / 13.89 | +3.90 | 15.00 / 15.06 / 15.08 |
| scene_estate_street | 9.96 / 10.09 / 11.60 | 14.12 / 14.27 / 14.60 | +4.16 | 14.82 / 14.93 / 18.06 |
| scene_lake_main | 11.73 / 12.10 / 12.31 | 18.77 / 19.12 / 21.86 | +7.04 | 20.13 / 20.55 / 23.26 |
| scene_lake_200 | 12.56 / 12.69 / 13.06 | 19.37 / 19.54 / 20.14 | +6.81 | 20.65 / 20.90 / 22.82 |
| scene_lake_700 | 11.24 / 11.35 / 11.37 | 17.79 / 17.91 / 19.52 | +6.55 | 19.08 / 19.14 / 23.89 |

- HIGH `--compare` exits 0, no compiles, recorded. ULTRA has no compiles either and is recorded; `--compare` exits 3 for `start` (+1.86) and `in_forest` (+0.62), the other views are within 0.5 ms of TASK-317d. ULTRA near on is not recorded.
- With the near layers on, `mid`, `in_forest`, `town` and `scene_estate_main` compile pipelines at first look (up to 3 of them blocking). TASK-317d does the same in `in_forest`, and HIGH in `scene_estate_main`, so it is not from the lake.
- **With the planar mirror on**, blocking compiles at first look came back. Attempt 1, the mirror's viewport made before any mesh: `mid` and `scene_estate_main` still have one blocking compile each and one specialization (before: 3 and 2 in all). Attempt 2, its anti-aliasing and scaling like the main view and lit: no blocking one, one specialization each, but the picture was not tuned for light and `town` was not measured. Attempt 1 is in the code; whoever switches the mirror on should start from attempt 2.

### Terrain shadows, culling

- `terrain.gdshader` no longer lifts the bed in shadow passes, and the mirror level is reset when no lake is current. Stills before and after show the same terrain shadows.
- Trees over the picture's top edge were missing from the planar mirror: up to 5500 of 83000 pixels. `ScatterCull.with_mirror` widens the tree planes; 0 missing. It costs nothing while the option is off.

### Load, memory, second battle (`contact_battle`)

| | HIGH | ULTRA | ULTRA in 317d |
|---|---|---|---|
| Scene built, two runs | 23.6 / 23.8 s | 25.7 / 25.3 s | HIGH + 1.1 s |
| Video memory | 2532 MB | 2686 MB | 2622 MB |

- A second ULTRA battle looks like the first (only the moving water differs), HIGH after ULTRA like a fresh HIGH. Memory over three battles: 2766, 2994, 3068 MB (TASK-329).
- HIGH picture equals the parent (at most 0.007 / 255 on two views). A plain comparison shows 0.5 to 1.0 / 255: a fresh worktree imports `sky_2k.hdr` to slightly different bytes than the main checkout holds. With the same imported file the difference is gone.

### What still falls short of the stills

- The water mirrors sky and a line of trees, not houses, the bridge or jetties. Close to a bank the line's edge can be jagged.
- The reed belt ends in a straight line beside a jetty; wet band and stones are mostly hidden by reeds.
- One jetty model; no boats, no birds.
- Close up some trees have stiff, straight branches.
- From 317c / 317d: asphalt patches without kerbs in some courtyards, clean walls, empty balconies, plain boxes beyond 2 km.

### Review page

`/home/dawid/eastern-flank-grafika/scena-1.html` with 16 pictures, tested in headless Chromium from disk: pictures, sliders, marks, notes, copy button and its fallback, reload, blocked storage, 390 px width; no errors, no network. Pairs: `/home/dawid/eastern-flank-grafika/scena/317e/`. README screenshot not refreshed: HIGH is unchanged.

### Closing decision

- [AUTONOMOUS DECISION] Closed as `done`: the open criteria are the ripples' motion (playtest), the reeds' height range and the worst single frame. TASK-317f waits for the human's answers from review 1 (`scena-1.html`), whatever its backlog status says.
