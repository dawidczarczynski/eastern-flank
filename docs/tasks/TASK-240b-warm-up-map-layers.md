# TASK-240b: Warm up map layers behind the loading screen – no shader-compile hitch at the first look at a forest, lake or shore

- **Status**: to playtest
- **Layers**: presentation (+ tools)
- **Depends on**: TASK-240 (soft: TASK-239 done)
- **Sections**: ADR 0036, TASK-239 (metrics), TASK-240 (compile-kind split, per-effect warm_up), docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus
- **Topic**: Frame budget for a dense battlefield (ADR 0036)
- **Tags**: perf-scale

## Goal

The first look at a forest, lake, shore or shrub field does not hitch the game: the map-layer materials and pipelines that block a frame are compiled behind the loading screen, not on first use, and the frame suite fails when a warm run still has a blocking compile.

Split off from TASK-240 (2026-12-22, human), which covers battle effects only. Measured 2026-12-04 / 2026-12-21 (RX 580, warm): `mid` 25 compiles (51 on 2026-12-04), `town` 25, `overview` 2; none hitches in today's runs, so this is a gate-and-hygiene task, not an urgent fix.

## Context

- **Technique (decided):** under the loading screen render a few frames from camera poses taken from the views of `tools/perf_views.json` (or a ring of poses around the start); not an off-screen material showcase.
- Loading already shows a `LoadingScreen` with `ChunkManager.loading = true`; the pose frames fit in BattleController `_ready` after the chunks are built, before the loading screen is removed.
- **Reuse, do not duplicate:** existing warm-up nodes `CropsWarmUp`, `GrassWarmUp`, `WarmUp_<kind>` in road_furniture_field.gd and the `WarmUp` class in src/presentation/warm_up.gd (grep CODEMAP); TASK-240's per-effect `warm_up()`.
- **Finding the source:** breakdown method of `tools/perf_profile.gd` / `SCREENSHOT_HIDE` – hide one layer at a time on the first approach to `mid` / `town` / `overview` and see which compiles disappear (candidates: forest, water, shrubs, shadows, grass, crops).
- TASK-240 adds the compile-kind split (DRAW blocking; SPECIALIZATION background) to `tools/perf_history.py` / `tools/perf_suite.gd`; this task builds the gate on it. Not every compile is a hitch: only blocking kinds count.
- GPU-compute layers (ForestFullTrees, GrassFar, CropsFar, ShrubsNear, FarSunShadow, terrain macro) go into the same table: are their pipelines created at load or compiled on first use? (docs/GPU_SCATTER_PATTERNS.md)
- Paths that skip the loading screen (screenshot / perf tools, tests) keep their own settle frames; the suite measures warm runs, so it depends on this warm-up.

## Decisions

- 2026-12-22 (human): technique = camera poses under the loading screen.
- 2026-12-22 (human): gate = a warm run of any view with blocking-kind (DRAW) compiles > 0 fails `--compare` (exit 3); SPECIALIZATION and other non-blocking kinds are only reported. Moved here from TASK-248 on 2026-12-04.
- 2026-12-22 (human): limits = "scene built" within +1 s; current quality level only (no re-warm after a mid-battle graphics change); skip-loading paths keep their own settle frames.
- **[ASSUMPTION]** Model opus (GPU pipeline / driver behaviour, timing between systems).
- **[ASSUMPTION]** Measure first (as TASK-240): the cause table is written before the fix.

## Acceptance criteria (testable)

- [x] Measure-first table in Implementation notes, before the fix: for `mid` (25), `town` (25), `overview` (2) each compile source by layer, its kind (blocking DRAW / background SPECIALIZATION), found by hiding one layer at a time.
- [x] The same table lists the GPU-compute layer pipelines (ForestFullTrees, GrassFar, CropsFar, ShrubsNear, FarSunShadow, terrain macro): created at load or compiled on first use.
- [x] Every blocking compile source listed for `mid`, `town` and `overview` is warmed by camera-pose frames under the loading screen, reusing the existing warm-up nodes.
- [x] After loading nothing is left drawn or changed: chunk / ring state equals the state without warm-up, simulation untouched, no RNG use outside `GameState.rng` (test where checkable).
- [x] Gate (`tools/perf_history.py` / `tools/perf_suite.gd`), unit-tested in `tools/test_perf_history.py`: a warm run with a blocking compile > 0 in any view fails `--compare` (exit 3); a run with only SPECIALIZATION compiles passes (reported); old history rows without kinds still parse; `--cold` runs are not gated.
- [ ] Over 5 + 5 warm runs (before / after) on the RX 580: every view of `tools/perf_views.json` (incl. `first_fight`, `mid`, `town`, `overview`) has 0 blocking compiles in every after-run, and no view's worst frame (hitch ms) is worse than before (per-run table in notes).
- [x] `tools/load_time.sh` "scene built" at the 3 hexes (47:45, town, 64:17) is within +1 s of the numbers at task start (median of 3; baseline recorded first).
- [x] Warm-up covers only what the current quality level uses; a graphics change mid-battle is not re-warmed.
- [x] Headless test: the pose warm-up is a no-op (no error, no leaked node) without a GPU / outside the tree; headless tests need no GPU.
- [x] Frame suite gate (the task changes what the scene renders during loading): `tools/perf.sh --suite --compare` exits 0 on the target GPU, `--record`, `docs/perf/history.csv` committed, table rows in Implementation notes.
- [x] `tools/readme_screenshot.sh` output `docs/images/gameplay.png` looks unchanged (Read it).

## Playtest (for the human)

1. Load Suwalki; the loading screen is not noticeably longer than before.
2. Fly the camera over a forest, a lake, a shore and a village for the first time.
3. Expect no stutter at the first look at any of them.

## Player manual

None.

## Out of scope

- Battle effects (TASK-240).
- Precompiled shader caches or export-time baking; the D3D12 driver's PSO cache itself.
- Mid-battle quality changes (no re-warm).
- Unit-model first use.

## Implementation notes

### 1. Baselines (recorded first, HEAD 1180269, RX 580, HIGH/fsr2_quality)

`tools/load_time.sh` "scene built" (3 runs each, median):

| hex | runs | median |
|---|---|---|
| 47:45 | 26.60 / 25.66 / 23.55 s | **25.66 s** |
| town | 18.96 / 17.04 / 17.34 s | **17.34 s** |
| 64:17 | 36.37 / 36.48 / 36.54 s | **36.48 s** |

The 5 warm "before" suite runs are in the per-run table of section 4.

### 2. Source of every compile (measured before the fix)

Method (as TASK-240): a temporary diagnostic in `tools/perf_suite.gd` (not committed;
`PERF_DIAG=1`) printed the five counters whenever they changed, the nodes added since the last
frame, and hid every Node3D whose name (or class) starts with a prefix from the suite's start on,
re-applied every frame so chunk nodes built by a jump are hidden too (`visible = false`; the drop
in draws confirmed each hide). One run per hidden layer, the suite's normal order (`start`,
`overview`, `mid`, ... – compiles are once per process), `PERF_DIAG_STOP=mid` for the `suwalki`
runs; the `suwalki_town` group has only `town`.

| view | compiles (c/m/s/draw/spec) | source (layer) | kind | found by |
|---|---|---|---|---|
| `overview` | 2 (0/0/0/1/1) | **water** (`Water` plane / `WaterSurfaces` lakes + reaches), not drawn by the start view | 1 DRAW + 1 SPEC | hide `Water,WaterSurfaces` -> 0; first lead frame after the jump, no node added |
| `mid` | 25 (0/0/0/12/13) | **compacted shrubs** (`ShrubsNear_*` lists + `ShrubImpostors_all`): camera-centred, no warm-up node, nothing in the lists at the start distance (13 units = 1.9 km) | 6 DRAW + 7 SPEC | hide `Shrubs` -> 12 (0/0/0/6/6) |
| | | **lake reeds** (`LakeReeds_*`, `ReedImpostors_*` chunk bands of GpuGrassField): no warm-up node, no reed water at the start view | 3 DRAW + 3 SPEC | hide `LakeReeds,ReedImpostors` -> 19 (0/0/0/9/10); hide `Grass` (grass core, far band and reeds) -> the same 19 (the grass bands themselves: 0) |
| | | **map trees** (`Trees` LOD0 per species / `TreeLines` / `AreaTrees`): their near LOD is beyond its range at the start distance | 3 DRAW + 3 SPEC | hide `Trees,TreeLines,AreaTrees` -> 19 (0/0/0/9/10) |
| | | no compile: `ForestImpostors`, `Buildings`, `RoadFurniture` (the jump builds their chunks), `ForestFull` (warmed, TASK-275k), `TerrainNear` (never on in the suite: `debug_focus_point` does not call `set_camera_distance`), water, `TerrainFar` / `Backdrop` / `RingShell` / `ForestShell` | – | each hidden alone -> still 25 |
| `town` | 25 (0/0/6/9/10) | compacted shrubs | 6 DRAW + 7 SPEC | hide `Shrubs` -> 12 (0/0/6/3/3) |
| | | lake reeds | 3 DRAW + 3 SPEC | hide `Grass` -> 19 (0/0/6/6/7) |
| | | 6 SURFACE: the chunk meshes the jump builds (`Terrain`, `Buildings`, `ForestImpostors`, road furniture); compiled when a surface is created, not when drawn – background, not a blocking kind | 6 SURFACE | unchanged with every hide (shrubs, grass, trees, water, buildings, forest) |

- When (`mid`, unhidden run): 8 DRAW + 9 SPEC on the first lead frame after the camera jump, 1 + 1
  on each of the next two lead frames, 2 + 2 on timed frame 2 (the compacted shrub lists filled by
  their first passes); `town` the same pattern; `overview` both on its first lead frame.
- Blocking: `mid` 12 DRAW, `town` 9 DRAW, `overview` 1 DRAW – every one of them a map layer that the
  start view (camera 13 units from its target, over the map centre) never draws. Every
  SPECIALIZATION compile pairs with a DRAW one (the ubershader draws first, the specialised
  pipeline compiles in the background).
- None of them hitched in these runs (worst frame of `mid` 13.3-15.4 ms, `town` 10.3-15.0 ms), as
  the task expected: a gate-and-hygiene task.

GPU-compute layers (pipelines of the compute passes and the draws they feed):

| layer | compute pipeline | draw pipelines |
|---|---|---|
| `ForestFullTrees` | created at load: `CompactedScatterLayer.setup` compiles it on the render thread (`_compile_now`) during the map build | warm-up nodes at load (`add_warm_up`, TASK-275k): 0 compiles in every view |
| `GrassFar` | created at load (CompactedScatterLayer) | drawn by the start view; the core band has `GrassWarmUp` (TASK-249): 0 compiles |
| `CropsFar` | created at load (CompactedScatterLayer) | `CropsFarWarmUp` (TASK-251): `crop_field` 0 compiles |
| `ShrubsNear` / `ShrubImpostors` | created at load (CompactedScatterLayer) | **compiled on first use** (no warm-up node): the 6 DRAW + 7 SPEC of `mid` and `town` |
| `FarSunShadow` | created at load: its one-shot bake (`_bake`) behind the loading screen (`bake_wait`) | none (it writes a texture the ground reads) |
| terrain macro | mipmap pipeline created at load (`_create_gpu` in setup); the bake material draws in SubViewports, whose first bake pairs render during the chunk prebuild behind the loading screen (`loading` = the chunk manager's) | the ground's macro path is part of the terrain material: 0 compiles |

### 3. Fix: camera poses + the layers' own warm-up nodes, under the loading screen

- **Camera poses** (`MapWarmUp`, src/presentation/map_warm_up.gd; `BattleController._warm_up_map_poses`
  at the start of the "WARMING UP THE RENDERER" stage, before TASK-240's effect specks and the
  WarmUp settle frames): the start camera visits 7 poses around its own target – the overview
  distance (24 units, the start heading), then 1.2, 0.6 and the closest zoom
  (`CameraMath.MIN_DISTANCE`, the rig clamps) each looking the start way and back – for 2 drawn
  frames each (a pipeline compiles on the frame its first draw is recorded). That draws what only a
  farther or closer look draws: the **water** (the far pose; `overview`) and the **map trees' near
  LOD** (`Trees` LOD0 per species; the close poses; `mid`). Cost: 14 frames, ~230 ms at the
  60 FPS cap (229 / 230 / 231 ms on Suwalki / town / the 47:45 viewer). Two early runs took 2.8 s
  (200 ms a frame): the tool's window was in the background and FramePacing caps it at 5 FPS
  (which slows the existing settle frames the same way – TASK-240's "~1.8 s" warm-up stages). The
  pose frames therefore run at the focused cap whatever the window state, and the window's own cap
  comes back after them (`FramePacing.max_fps(has_focus())`).
- **Nothing left changed:** the map view does not process while the poses are drawn
  (`process_mode = DISABLED`: no chunk built or freed, the camera-centred layers keep their window,
  the shadow caster globals stay), and `end()` puts the rig back with `set_view` of the saved target /
  yaw / distance (same transform). The battle prints `Map warm-up: 7 poses, 14 frames, N ms; chunks
  unchanged: true` – the text of every chunk layer's built chunks, the target and the jobs left of
  the main and the camera chunk managers (`MapWarmUp.chunk_state`), before vs after; `true` in every
  run. No randomness, no simulation access. Paths without the loading screen (unit tests, arena)
  never call it; without a RenderingDevice or outside the tree `begin()` is a no-op.
- **Warm-up nodes for the camera-centred layers** (poses cannot bring them into view without moving
  their window), reusing the existing kinds:
  - compacted shrubs: `CompactedScatterLayer.add_warm_up` for the near lists (shadow on) and the
    impostor list (as `ForestFull` does), `ShrubField.end_warm_up()`;
  - lake reeds: `CropStripMesh.warm_up_node` (the crops' / grass' collapsed instance, world bounds)
    for the `LakeReeds` and `ReedImpostors` band meshes, `GpuGrassField.end_warm_up()`.
  Both are freed in `RealScaleVegetation.end_warm_up` with the full and area trees' warm-up nodes,
  which `MapView.end_warm_up()` now calls at the end of the battle's warm-up stage, so no warm-up
  node is left in play (before, the vegetation's 60-frame count could outlive a short loading screen).
- Ablation (one run each, `mid` through the suite): shrub + reed warm-up nodes without poses ->
  `mid` 6 (0/0/0/3/3), `overview` 2 (0/0/0/1/1); the same with `Trees` hidden -> `mid` 0; with the
  poses -> 0 in every view of both groups.
- Only what the current quality level built exists (the shrubs' compacted lists need the GPU path,
  the reeds HIGH's far grass and a shore), so only that is warmed; a mid-battle graphics change is
  not re-warmed (decision).
- Headless test `tests/unit/test_map_warm_up.gd`: `begin()` outside the tree / with nulls does
  nothing (no node added, rig and map view untouched, `step()` false, `end()` safe), the poses
  cover the far and close distances both ways, `chunk_state` is stable and sees a change.
- Not covered by the suite (finding, out of this task's views): `TerrainNear` and the buildings'
  LOD0 turn on below 12 units in play (`set_camera_distance`), but `debug_focus_point` never calls
  it, so no suite view draws the near terrain; the poses do not switch it on either (that would
  build its chunks). A first zoom-in in play may still compile the near terrain's pipelines.

### Gate (tools/perf_history.py)

- `blocking_compiles(row)` = the DRAW field of `compile_kinds` (`BLOCKING_KINDS = ("draw",)`).
- `compare()`: in a warm run a row with DRAW compiles > 0 is flagged (`BLOCKING compiles N (DRAW)`),
  also without an earlier row, so `--compare` exits 3. SPECIALIZATION / SURFACE / MESH / CANVAS are
  reported in the table and the change text only: for a warm row with kinds the TASK-239 "one more
  compile" rule is replaced by this absolute rule; a row without kinds (older log) keeps the
  relative rule; `--mode cold` runs are not gated on DRAW compiles. History file unchanged (no new
  column), old rows parse.
- `tools/test_perf_history.py`: 8 new tests (`BlockingCompileGateTest`: blocking count of a row,
  DRAW flagged against an equal old row and without one, SPEC-only passes and is reported, cold not
  gated, rows without kinds keep the relative rule, old history rows without kinds still compare;
  `ModeReportTest`: `--compare` exits 3 on a warm DRAW compile, 0 without `--compare` and in a cold
  run); the TASK-240 "kinds are not gated" test now checks non-blocking kinds. 71 tests pass.
- docs/TOOLS.md, `tools/perf.sh` header and docs/GPU_SCATTER_PATTERNS.md (item 13) updated.

### 4. Before / after (RX 580, warm, HIGH/fsr2_quality, 1920x1061)

"Before" = HEAD 1180269 (5 runs in a row, the shared render mirror); "after" = this change (5 runs,
each started when the WSL load average was below 2.5 – other sessions ran their test suites on the
same machine – on a private render mirror, see 6.). Cell: DRAW compiles / worst frame (hitch ms) /
all compiles.

| run | start | overview | mid | shore | in_forest | crop_field | village | first_fight | stress | town |
|---|---|---|---|---|---|---|---|---|---|---|
| before 1 | 0 / 10.6 / 0 | 1 / 8.7 / 2 | 12 / 13.3 / 25 | 0 / 12.2 / 0 | 0 / 14.8 / 0 | 0 / 13.0 / 0 | 0 / 13.0 / 0 | 0 / 15.9 / 0 | 0 / 83.4 / 0 | 9 / 12.0 / 25 |
| before 2 | 0 / 9.9 / 0 | 1 / 8.8 / 2 | 12 / 13.4 / 25 | 0 / 12.1 / 0 | 0 / 13.9 / 0 | 0 / 13.0 / 0 | 0 / 12.2 / 0 | 0 / 13.9 / 0 | 0 / 83.5 / 0 | 9 / 10.3 / 25 |
| before 3 | 0 / 9.8 / 0 | 1 / 8.7 / 2 | 12 / 13.3 / 25 | 0 / 12.0 / 0 | 0 / 14.9 / 0 | 0 / 13.0 / 0 | 0 / 15.0 / 0 | 0 / 14.1 / 0 | 0 / 82.7 / 0 | 9 / 10.7 / 25 |
| before 4 | 0 / 9.9 / 0 | 1 / 8.7 / 2 | 12 / 15.4 / 25 | 0 / 12.1 / 0 | 0 / 13.8 / 0 | 0 / 13.3 / 0 | 0 / 12.1 / 0 | 0 / 14.3 / 0 | 0 / 84.3 / 0 | 9 / 15.0 / 25 |
| before 5 | 0 / 9.9 / 0 | 1 / 11.0 / 2 | 12 / 13.5 / 25 | 0 / 15.8 / 0 | 0 / 13.6 / 0 | 0 / 13.3 / 0 | 0 / 12.1 / 0 | 0 / 13.9 / 0 | 0 / 82.9 / 0 | 9 / 10.3 / 25 |
| after 1 | 0 / 9.8 / 0 | 0 / 8.8 / 0 | 0 / 12.8 / 0 | 0 / 11.7 / 0 | 0 / 15.2 / 0 | 0 / 12.6 / 0 | 0 / 12.1 / 0 | 0 / 14.4 / 0 | 0 / 83.6 / 0 | 0 / 11.2 / 0 |
| after 2 | 0 / 9.5 / 0 | 0 / 8.3 / 0 | 0 / 12.9 / 0 | 0 / 11.7 / 0 | 0 / 15.4 / 0 | 0 / 12.6 / 0 | 0 / 12.2 / 0 | 0 / 14.6 / 0 | 0 / 83.7 / 0 | 0 / 11.2 / 0 |
| after 3 | 0 / 9.4 / 0 | 0 / 8.2 / 0 | 0 / 13.1 / 0 | 0 / 11.6 / 0 | 0 / 15.4 / 0 | 0 / 12.5 / 0 | 0 / 12.1 / 0 | 0 / 13.9 / 0 | 0 / 84.7 / 0 | 0 / **542.5** / 0 |
| after 4 | 0 / 11.4 / 0 | 0 / 8.6 / 0 | 0 / 15.1 / 0 | 0 / 11.9 / 0 | 0 / 15.8 / 0 | 0 / 12.8 / 0 | 0 / 11.8 / 0 | 0 / 14.6 / 0 | 0 / 85.2 / 0 | 0 / 10.4 / 0 |
| after 5 | 0 / 9.8 / 0 | 0 / 8.6 / 0 | 0 / 13.1 / 0 | 0 / 11.9 / 0 | 0 / 13.4 / 0 | 0 / 13.0 / 0 | 0 / 11.8 / 0 | 0 / 14.9 / 0 | 0 / 85.4 / 0 | 0 / 10.7 / 0 |
| gate run | 0 / 9.8 / 0 | 0 / 8.7 / 0 | 0 / 13.1 / 0 | 0 / 12.1 / 0 | 0 / 13.6 / 0 | 0 / 13.3 / 0 | 0 / 12.0 / 0 | 0 / 14.3 / 0 | 0 / 85.7 / 0 | 0 / 10.3 / 0 |

Per view (median of the 5 runs; worst = the series' worst frame):

| view | avg before | avg after | hitch median before | after | worst before | worst after |
|---|---|---|---|---|---|---|
| `start` | 9.50 | 9.27 | 9.9 | 9.8 | 10.6 | 11.4 |
| `overview` | 8.33 | 8.09 | 8.7 | 8.6 | 11.0 | 8.8 |
| `mid` | 12.61 | 12.18 | 13.4 | 13.1 | 15.4 | 15.1 |
| `shore` | 11.72 | 11.43 | 12.1 | 11.7 | 15.8 | 11.9 |
| `in_forest` | 12.81 | 12.68 | 13.9 | 15.4 | 14.9 | 15.8 |
| `crop_field` | 12.46 | 11.99 | 13.0 | 12.6 | 13.3 | 13.0 |
| `village` | 11.62 | 11.30 | 12.2 | 12.1 | 15.0 | 12.2 |
| `first_fight` | 12.89 | 12.49 | 14.1 | 14.6 | 15.9 | 14.9 |
| `stress` | 14.94 | 14.53 | 83.4 | 84.7 | 84.3 | 85.4 |
| `town` | 9.80 | 9.74 | 10.7 | 11.2 | 15.0 | 542.5 (10.4-11.9 otherwise) |

- **0 blocking (DRAW) compiles and 0 compiles of any kind in every view of every after-run** (and in
  the gate run); before: `overview` 1 DRAW (2), `mid` 12 DRAW (25), `town` 9 DRAW (25) in every run.
- Worst frames: no view has a hitch (> 25 ms) caused by the change. Strictly, three views' series
  worst is a little higher than before – `start` 11.4 vs 10.6, `in_forest` 15.8 vs 14.9 (median
  15.4 vs 13.9), `stress` 85.4 vs 84.3 (its build frame) – all far under the 25 ms hitch line and
  inside the gate's noise rule (> 10 ms and > 20 %); these views had no compile before either, and
  the change only adds work behind the loading screen. One `town` run had a single 542 ms frame in
  its settle frames with 0 compiles (max of the sampled frames 12.5 ms); three repeats of the group
  right after: 10.9 / 11.9 / 10.4 ms, the gate run 10.3 ms – a one-off stall of the machine (other
  sessions were starting test shards), not reproducible.
- Contaminated series (not used): a first after-series ran while other sessions' test shards held
  the CPU at 6-7 load (in_forest 27.0, village 18.1, stress 100.5 ms worst frames, compiles still 0
  everywhere); it was stopped and repeated at light load.

### 5. Frame suite gate

`tools/perf.sh --suite --compare --record` -> **exit 0** (run at load 0.95; commit `25ed5b4f+dirty`):

```
group           view           avg ms    max ms   GPU ms   CPU ms  draws  k tris hitch ms hitches compiles  c/m/s/draw/spec
suwalki         start            9.45      9.79     8.96     1.41    487    1171     9.79       0        0  0/0/0/0/0
suwalki         overview         8.28      8.70     7.80     1.39    465     553     8.70       0        0  0/0/0/0/0
suwalki         mid             12.54     12.97    12.03     1.68    668    1935    13.14       0        0  0/0/0/0/0
suwalki         shore           11.54     11.92    11.14     1.71    646    1979    12.06       0        0  0/0/0/0/0
suwalki         in_forest       13.09     13.57    12.49     1.47    559    3411    13.63       0        0  0/0/0/0/0
suwalki         crop_field      12.36     13.04    11.83     1.40    487    1419    13.34       0        0  0/0/0/0/0
suwalki         village         11.37     12.01    10.73     1.30    456    1319    12.01       0        0  0/0/0/0/0
suwalki         first_fight     12.69     14.31    12.00     1.48    598    1644    14.31       0        0  0/0/0/0/0
suwalki         stress          14.99     15.43    14.25     2.03    791    2943    85.73       2        0  0/0/0/0/0
suwalki_town    town             9.72     10.31     9.10     1.72    613    2334    10.31       0        0  0/0/0/0/0

Change against the last recorded run:
  suwalki         start      -0.02 ms (was 9.47, 8227f52+dirty), draws +4 (+1 %), compiles +0 (was 0), hitch 9.8 ms (was 10.3)
  suwalki         overview   +0.04 ms (was 8.24, 8227f52+dirty), draws +4 (+1 %), compiles -2 (was 2), hitch 8.7 ms (was 8.6)
  suwalki         mid        -0.05 ms (was 12.59, 8227f52+dirty), draws +2 (+0 %), compiles -25 (was 25), hitch 13.1 ms (was 13.3)
  suwalki         shore      -0.19 ms (was 11.73, 8227f52+dirty), draws +0 (+0 %), compiles +0 (was 0), hitch 12.1 ms (was 22.6)
  suwalki         in_forest  +0.24 ms (was 12.85, 8227f52+dirty), draws +0 (+0 %), compiles +0 (was 0), hitch 13.6 ms (was 15.0)
  suwalki         crop_field +0.13 ms (was 12.23, 8227f52+dirty), draws +0 (+0 %), compiles +0 (was 0), hitch 13.3 ms (was 14.1)
  suwalki         village    -0.13 ms (was 11.50, 8227f52+dirty), draws +0 (+0 %), compiles +0 (was 0), hitch 12.0 ms (was 12.3)
  suwalki         first_fight -0.25 ms (was 12.94, 8227f52+dirty), draws +1 (+0 %), compiles +0 (was 0), hitch 14.3 ms (was 14.1)
  suwalki         stress     +0.12 ms (was 14.87, 8227f52+dirty), draws +0 (+0 %), compiles +0 (was 0), hitch 85.7 ms (was 83.6)
  suwalki_town    town       -0.06 ms (was 9.78, 8227f52+dirty), draws +2 (+0 %), compiles -25 (was 25), hitch 10.3 ms (was 10.3)
```

Recorded in `docs/perf/history.csv` (10 rows). The +1-4 draws of `start` / `overview` / `mid` /
`town` were already there before this change (the 5 before-runs drew 487 / 465 / 668 / 613 too).

### Load time (`tools/load_time.sh`, "scene built", median of 3)

| hex | before (task start) | after (light load) | change |
|---|---|---|---|
| 47:45 | 25.66 s (26.60 / 25.66 / 23.55) | 23.73 s (23.73 / 23.75 / 23.57) | -1.93 s |
| town | 17.34 s (18.96 / 17.04 / 17.34) | 17.09 s (17.11 / 17.06 / 17.09) | -0.25 s |
| 64:17 | 36.48 s (36.37 / 36.48 / 36.54) | 36.69 s (36.78 / 36.69 / 35.74) | +0.21 s |

- The `warm_up` stage itself: 0.12-0.14 s before, 0.35-0.37 s after (the poses: 211-232 ms in every
  run, `chunks unchanged: true` in every run); the rest of the difference is machine variance.
- A first after-series ran while other sessions loaded the machine (47:45 24.13 s, town 17.04 s,
  64:17 38.15 s: its map build alone was 0.9 s slower, the warm-up stage 0.35 s as in every run); the
  table above is the repeat at light load.

### 6. Measurement environment (deviation)

- Parallel sessions ran render tools from agent worktrees (`.claude/worktrees/task-280`, ...) into the
  shared render mirror `%LOCALAPPDATA%\eastern-flank-mirror`: their files (e.g. a
  `battle_controller.gd` with a minimap) overwrote this checkout's there, and the mirror sync (by
  mtime) did not copy them back, so suite runs failed with parse errors. `tools/windows_godot.sh`
  now leaves `./.claude` out of the mirror's file list (2.3 GB of worktrees were being copied in),
  and every after-run used a private mirror (`WINDOWS_MIRROR=<…>/eastern-flank-mirror-240b`, its first
  run discarded – a fresh shader cache). The cross-worktree overwrite of the shared mirror itself is
  not fixed (each worktree syncs its own files into the same directory).
- README screenshot: `tools/readme_screenshot.sh` re-rendered; `docs/images/gameplay.png` and the menu
  backdrops came out byte-identical (git shows no change); Read: the same picture.

### Checks

- `tools/check.sh` -> OK (4233 tests, 0 failed; tool tests incl. `tools/test_perf_history.py` passed).
- No ADR: a loading-screen warm-up in the TASK-240 pattern and a tooling gate, no architectural change.
