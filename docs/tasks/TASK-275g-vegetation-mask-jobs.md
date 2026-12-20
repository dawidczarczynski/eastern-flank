# TASK-275g: Terrain load time (7/n) – the vegetation mask jobs that fill the worker pool during the map build

- **Status**: to playtest
- **Layers**: presentation (`RealScaleVegetation.prepare` jobs: forest mask, shrub / habitat masks, forest shell, lake shores; `VegetationMasks`, `LandCoverForestMaskSource`; optionally `TerrainLattice.warm_blocks_async`)
- **Depends on**: TASK-275a (done), TASK-275e (done: masks already start early, at ~4.2 s at 47:45)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; docs/GPU_SCATTER_PATTERNS.md; Implementation notes of TASK-275a, TASK-275e, TASK-275j (change 3 + stage table)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The background jobs `RealScaleVegetation.prepare` starts at the beginning of the map build stop taking the cores the build's own threaded stages need, so those stages (coarse terrain, bridge sites, road plan / drape) run at full speed. The masks come out byte-identical to today.

## Context

Measured by the TASK-275a load timeline (Windows, RX 580, i5-2500K 4 cores, one run each, worker spans recorded by `WorkerJob` and `TerrainLattice.wait_blocks`). They start at `vegetation_prepare` (~8.7 s into the load at 47:45; since TASK-275e at ~4.2 s) and run during `terrain_coarse`, `buildings`, `backdrop` and `ribbons`:

| worker ms | Suwalki 47:45 | Suwalki town | Vilnius 64:17 |
|---|---|---|---|
| Shrub masks | 12 100 | 5 821 | 23 745 |
| Forest mask | 9 424 | 5 885 | 16 149 |
| Forest shell | 3 398 | 2 540 | 4 742 |
| Lake shores | 2 150 | 2 534 | 2 947 |
| lattice blocks (low priority, one thread) | 2 988 | 2 311 | 4 141 |
| sum | 30 060 | 19 091 | 51 724 |

The map build is CPU-bound on the 4-core target: 275a's quick wins removed 13–15 s of main-thread waiting (ground material), but the totals dropped only by 1–4 s, because the next threaded stages then ran against these jobs (`terrain_coarse` 0.5 → 2.6 s, `sites` 1.5 → 3.2 s at 47:45). A WorkerThreadPool group task (`-1` = all threads) finishes only when every thread it asked for has run its share, so one long single job delays it until that job ends.

## Expected saving

Halving the jobs' CPU (GPU masks, coarser rasters, or computing them per chunk later) is worth about a quarter of their sum in wall time: −7 s / −5 s / −13 s. Can move behind the first frame: partly (masks beyond the near rings).

## Approach (decided 2026-12-19)

GPU compute / viewport raster of the masks, one STUDY PER JOB first, because GPU raster rules (line / polygon coverage) differ from the GDScript painters (`VegetationMasks._paint_base`, `_cover_codes`, `_finish`, `blur_forest`, `_paint_line`; `LandCoverForestMaskSource`, ~4.5 m texel, 32 texels/unit). The compute shader ports each job's exact integer rule, not a rasteriser. A job that cannot be made byte-identical stays on the CPU with cheaper loops (native ops, bulk `PackedArray` ops, skipping empty rows) and is reported per job as GPU / CPU with the reason. No silent fallback.

- **[ASSUMPTION]** The GPU pass runs on the main `RenderingDevice` behind the loading screen (`ChunkManager.loading` style) and must not hitch play.
- **[ASSUMPTION]** GPU time of all passes is measured and budgeted: <= 150 ms total per hex on the RX 580.
- **[ASSUMPTION]** Readback is one-time per mask (no per-frame sync).
- **[ASSUMPTION]** Headless / no `RenderingDevice`: the existing GDScript path stays as CPU fallback and as the test reference, so `tools/check.sh` stays headless.
- **[ASSUMPTION]** The GPU result is deterministic: integer math only, no float ordering dependence.
- **[ASSUMPTION]** If the study shows the jobs are independent, the implementation may split into 275g-a/b/c (with the human's OK).

## Acceptance criteria (testable)

- [ ] STUDY first, before any production change: per job (shrub / habitat masks, forest mask, forest shell, lake shores) record in Implementation notes (a) the upper bound = worker ms removed with the job's output stubbed, at the 3 hexes, and (b) GPU-vs-GDScript-reference byte equality or the reason it fails; stop and ask the human if the summed upper bound is < half of today's sum.
- [ ] Per job, the output (array / hash equality) is byte-identical to a frozen copy of today's code kept as the test reference, on the 3 reference hexes and on a small fixture map.
- [ ] The GPU-vs-reference comparison is a non-headless check (not in `tools/check.sh`); its unit test is skipped when there is no `RenderingDevice`; headless tests run the GDScript reference path.
- [ ] Summed worker (CPU) time of the in-scope jobs <= half of today's on each of 47:45, Suwalki town and Vilnius 64:17 (table above, same measurement).
- [ ] Load total drops by >= a quarter of the saved CPU (about -7 s / -5 s / -13 s as estimated), from `Load timeline:` rows (`LOAD_TIMELINE_BLOCK=1`), median of 3 runs per hex, before / after table in Implementation notes.
- [ ] GPU passes total <= 150 ms per hex on the RX 580 and cause no hitch in play (no frame > 50 ms after the loading screen).
- [ ] A job that stays on the CPU is listed in the notes with the reason and its cheaper loop's measured ms; the notes list GPU / CPU for every in-scope job.
- [ ] `TerrainLattice.warm_blocks_async` (same pool pressure): included only if cheap (<= half a session), otherwise recorded as out of scope with its measured ms.
- [ ] No headless / no-GPU regression: with no `RenderingDevice` the masks are identical to today and the load path does not error.
- [ ] Frame suite gate (layer budget: no view in `tools/perf_views.json` gets > 0.5 ms avg slower and 0 extra draw calls – masks are built at load, draw-time cost unchanged): `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Open the terrain viewer at the three reference hexes; read the `Load timeline:` line (`LOAD_TIMELINE_BLOCK=1` for the worker rows).
2. Expect shorter `terrain_coarse` / `ribbons` stages.
3. Forest, bushes, hedges and lake shores unchanged: before / after side-by-side screenshots via `tools/side_by_side.sh`, one per hex.

## Player manual

None (load time only).

## Out of scope

- The chunk plans of scatter / trees (TASK-275k/275l).
- Changing `TEXEL_M` or the mask rules (output stays byte-identical).
- `tree_lines`, and the other load stages (TASK-275o).
- docs/GDD.md (internal perf task, no rules change).

## Decisions

- 2026-12-19: approach = GPU compute / viewport raster of the masks (largest gain; accepted risk: readback + GDScript reference for tests).
- 2026-12-19: output must stay byte-identical to today; tests compare against a copy of today's code.
- 2026-12-19: success bar = summed worker time of the listed jobs <= half of today per hex, and load total down by >= a quarter of the saved CPU.
- 2026-12-19: study per job first (port the integer rule, compare on GPU); a job that cannot be made identical stays on the CPU with cheaper loops, reported in the notes.
- 2026-12-19: in scope = shrub / habitat masks, forest mask, forest shell, lake shores; lattice blocks only if cheap.

## Implementation notes

### Result 2026-12-19: worker CPU of the four jobs −56 % / −52 % / −66 %, load −4.5 s / −2.9 s / −15.9 s, output byte-identical

Measured like TASK-275e: `tools/load_time.sh` settings (Windows Godot, RX 580, i5-2500K 4 cores,
`LOAD_FULL=0`, `LOAD_TIMELINE_BLOCK=1`) but with `SCREENSHOT_ROAD_RING` empty, 3 runs per hex,
medians. Logs: `.screenshots/load_time/275g_{base,write,all,shrub,forest,shell,shore,v1..v5,final}`.

| "scene built" (s) | 47:45 | town | Vilnius 64:17 |
|---|---|---|---|
| base (before any change) | 35.41 / 35.09 / 35.67 → **35.41** | 23.01 / 22.26 / 22.79 → **22.79** | 67.65 / 72.85 / 80.85 → **72.85** |
| bound: all four job outputs free (cached) | 29.25 / 28.96 / 28.79 → **28.96** (−6.45) | 18.44 / 18.49 / 18.44 → **18.44** (−4.35) | 51.98 / 53.12 / 53.55 → **53.12** (−19.7) |
| final | 30.93 / 30.87 / 31.16 → **30.93** | 19.98 / 19.93 / 19.92 → **19.93** | 56.44 / 56.93 / 57.10 → **56.93** |
| final Δ | **−4.48** | **−2.86** | **−15.9** (−10.7 against the fastest base run) |
| gate: ≥ a quarter of the saved CPU | 3.9 ✓ | 2.3 ✓ | 8.8 ✓ |

Worker ms (median of 3; the "Shrub masks" row is the base job, the ~170 ms `complete` job with the
hedges is unchanged and not counted):

| worker ms | 47:45 before | after | town before | after | 64:17 before | after |
|---|---|---|---|---|---|---|
| Shrub masks (base) | 13 078 | 4 300 | 6 383 | 1 775 | 27 042 | 6 916 |
| Forest mask | 9 559 | 2 985 | 6 375 | 2 213 | 17 894 | 4 329 |
| Forest shell | 3 194 | 3 047 | 2 592 | 2 308 | 5 221 | 4 318 |
| Lake shores | 2 089 | 1 905 | 2 636 | 2 412 | 2 866 | 2 420 |
| **sum** | **27 920** | **12 237 (44 %)** | **17 986** | **8 708 (48 %)** | **53 023** | **17 983 (34 %)** |
| lattice blocks (out of scope) | 2 991 | 2 905 | 2 346 | 2 345 | 4 835 | 4 308 |

(Shell and shores did not change; their lower "after" numbers are less contention on the pool.)

### Study (first acceptance criterion)

**Where the time went** (throwaway `PROF275g` timers inside the jobs, base runs, ms 47:45 / town /
64:17): shrub base = cover 0.2 / 0.2 / 0.2 s, **road ribbons 9.0 / 5.0 / 21.1 s**, real water and
riparian belt 3.8 / 1.2 / 5.7 s (reaches 1.9 / 0.6 / 2.6, lake shore edges 1.8 / 0.6 / 3.2, marsh
≈ 0); forest mask = forest-cover lattice 2.3 / 2.0 / 3.3 s, **ribbons 6.5 / 3.8 / 13.7 s** (of
which the `_near_forest_cover` filter was 5.1 s at 47:45 – measured once the painting moved),
real water 0.3 / 0.05 / 0.3 s, blur 0.15 s.

**Upper bounds** (throwaway `MASKS_CACHE=write|read:<jobs>` switch: the job returns its output
cached from a previous run of today's code, so downstream work is unchanged). Worker ms removed =
the job's whole worker time (table above, 100 %). Load total ("scene built"):

| stubbed | 47:45 | town | 64:17 |
|---|---|---|---|
| all four (median of 3) | −6.45 | −4.35 | −19.7 |
| shrub masks only (1 run) | +0.7 | −2.6 | −15.3 |
| forest mask only (1 run) | −0.3 | −2.4 | −6.8 |
| forest shell only (1 run) | +0.7 | −1.2 | −7.5 |
| lake shores only (1 run) | +0.6 | −1.3 | −6.8 |

Single-job runs are single runs against a noisy Vilnius base (67.7–80.9 s): only the all-jobs row
is significant; at 47:45 one job alone saves nothing because the others keep the pool full.
Decision: the summed worker-ms bound (100 %) is above half of today's sum, and both big jobs'
dominant part (the ribbon segment rule) ported byte-identically (below), so phase 2 went ahead.
(Read as load total, the bound −6.45 s at 47:45 is below half of the 27.9 s worker sum – the
task's own estimate is a quarter, which the bound exceeds.)

**Per job: GPU or CPU, and why**

| job / part | outcome | reason |
|---|---|---|
| shrub masks: road (and hex-river) ribbons | **GPU** (`MaskSegmentPainter`) | the rule is float32 add/mul + one double division of two float32 values + double limits: portable exactly (ADR 0045) |
| shrub masks: real water / riparian belt | CPU, unchanged (3.6–5.7 s) | double math per texel (edge, margin code, zone) on a per-segment noise; portable with hardware doubles (bit-exact on the RX 580) but not needed for the bar; next candidate |
| shrub masks: cover codes, marsh, bridges, hedges | CPU, unchanged | native Image ops / tiny |
| forest mask: ribbon keep-off **and** its forest filter | **GPU** (same pass, `FILTER` specialisation) | the filter became `CoverLook.has_forest_weight` (the exact "weight > 0" of `kind_weight`: cell (i,j) always weighs, the others when fu / fv > 0) – doubles for `(x - origin) * inverse_cell` |
| forest mask: forest-cover lattice | CPU, cheaper loop: 2.3 → 1.85 s / 2.0 → 1.4 s / 3.3 → 2.8 s | `forest_value` has edge noise in doubles; now evaluated only where a forest cell is near (8×8-cell block table; elsewhere the value is exactly 0) |
| forest mask: tile clearings, real water, blur | CPU, unchanged | 0.02–0.3 s |
| forest shell | CPU, unchanged | builds mesh arrays from `forest_k` (noise) and the mesh heights – not a mask; its own task if needed |
| lake shores | CPU, unchanged | `ShoreField` distance fields over the water terrain heights – no exact GPU port in scope |
| lattice blocks | out of scope (2.9 / 2.3 / 4.3 s) | more than half a session; unchanged |

**Byte equality on the GPU**: the spike (synthetic roads, discs, hedges with texel-centre / border
ties, 3 seeds, ~8 000 segments each) and then the production pass with `MASK_GPU_VERIFY=1` on the
three hexes: `Mask GPU verify: 147 304 segments, 6 270 628 texels, 800 189 painted, 0 differ`
(47:45 shrub), 149 567 / 0 differ (forest), 324 648 / 0 and 330 288 / 0 (Vilnius), 75 678 / 0 and
78 514 / 0 (town). The whole job outputs (habitat, margin, belt blocks; stand, band, blurred) were
compared with today's outputs cached by the study's write run: identical at all three hexes. fp64
probe on the RX 580 / D3D12: 1 M random add, mul, div, mul-add – 0 mismatches.

### What was done

- `MaskSegmentPainter` (src/presentation/mask_segment_painter.gd) + `assets/shaders/mask_segments.glsl`
  / `mask_resolve.glsl`: one workgroup per segment (box computed on the GPU in the reference's float32
  ops), integer division rounded to nearest even, exact double limits (`f64_up`), `atomicMax` codes,
  a resolve pass applying `VegetationMasks.paint`; optional forest filter. One local RenderingDevice
  for the session on one GPU thread (a local device is bound to its thread; see GPU time); the SPIR-V
  is loaded on the main thread by `available()` – loading it on the worker waited 10 s for the busy
  main thread. CPU fallback `paint_cpu` (same rule): silent when `available()` never started the GPU
  thread (headless, Compatibility), with a warning naming the cause when a pass fails (device error –
  which retires the device for the session –, a buffer that could not be allocated with its size, a
  stopped thread); the thread answers every request (shutdown sets `_stopping` before the quit and
  answers what is still queued), so a job never waits for a gone thread; `MASK_GPU_VERIFY=1` (passed through tools/screenshot.sh) compares every pass with it,
  `MASK_GPU_OFF=1` takes the CPU path (A/B runs).
- `VegetationMasks.make_base(..., gpu)`, `LandCoverForestMaskSource.gpu`; `RealScaleVegetation.prepare`
  sets both from `MaskSegmentPainter.available()`. `CoverLook.has_forest_weight` / `raster()`.
  Forest-cover lattice and CPU ribbon filter skip blocks without forest exactly.
- Tests: `tests/unit/test_mask_segment_painter.gd` against frozen copies of today's code
  (`tests/reference/*_275g.gd`): CPU painter, GPU painter (skipped with a note without a
  RenderingDevice), base masks with roads, rivers (hex rivers batched when there is no water), real
  water and cover and the forest source each with `gpu` false and true (true = the batched painter
  path: its CPU rule headless, the compute pass in a GPU run), the CPU rule with the forest filter,
  a stopped GPU thread (a request queued behind the quit is answered, a pass after the stop is
  refused at once), the block check, `has_forest_weight`. **The GPU-vs-reference tests last ran
  green on the RX 580 on 2026-12-20** (Windows Godot, `run_tests.gd`, the session-device version,
  all 6 tests of the file at that time PASS); the review fixes after that (failure reasons, stop
  handling, batched-path tests) were checked headless only.
- ADR 0045.

### GPU time (one device for the session)

The passes run on one local RenderingDevice owned by a GPU thread for the session (started by
`MaskSegmentPainter.available()` in `prepare`, which also queues the device, shader and pipeline
creation at once; nothing is made or freed per pass). `MASK_GPU_VERIFY=1` run, ms per pass
(wall on the job = request to readback; busy = submit to sync), forest pass / shrub pass:

| | 47:45 | town | Vilnius 64:17 |
|---|---|---|---|
| wall, before (a device per pass) | 206 / 194 | 182 / 262 | 207 / 243 |
| **wall, now** | **49.7 / 49.2** (99 per hex) | **31.1 / 120.1** (151) | **65.4 / 54.8** (120) |
| GPU busy, now | 24.4 / 12.6 | 20.7 / 6.9 | 33.1 / 10.2 |
| differ (MASK_GPU_VERIFY) | 0 / 0 | 0 / 0 | 0 / 0 |

The town shrub pass's 120 ms is its wait for the device the warm-up was still making. GPU busy
time is 17–43 ms per hex, inside the 150 ms budget; wall time is 99–151 ms per hex, on worker
threads behind the loading screen.

### Known limitations

- A GPU without fp64 cannot create the shader: both passes fall back to the CPU (correct bytes,
  old cost; a warning is printed).
- The GPU thread and its device live for the session (stopped when the scene tree's root leaves).
- A job's wait for its readback has no timeout (ADR 0045: every request is answered; only a driver
  hang inside submit / sync could block it, which a timeout could not recover).
- The riparian belt (3.6–5.7 s), shell and shores remain the largest CPU parts of these jobs.

### Screenshots

Before / after (the terrain viewer shots of the base and final load runs, frozen clouds):
`.screenshots/275g/{47_45,town,64_17}.png` (tools/side_by_side.sh). `tools/tile_compare.sh`: ok on
all three (max tile difference 1.6 / 1.0 / 1.2 %, 0 of 240 tiles ≥ 2 %; the residue is wind and
tree LOD, the masks are byte-identical).

### Frame suite (hitch gate waived by the human 2026-12-20; follow-up TASK-275p)

**Waiver:** the CLAUDE.md rule "`--compare` must exit 0" was waived by the human on 2026-12-20:
the hitch flakiness also shows with the pass off (`MASK_GPU_OFF=1`, run b off2 below), averages,
draws and compiles are flat; the remaining first_fight ~30 ms frame pattern is followed up in
TASK-275p. The orchestrator records the suite.

Recorded suite rows (2026-12-20, after the review fixes, RX 580, 1920x1061, HIGH/fsr2_quality, warm; `--suite --compare --record` exit 0, first attempt):

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| suwalki | start | 9.56 | 9.94 | 9.04 | 1.38 | 486 | 1172 | 9.94 | 0 | 0 |
| suwalki | overview | 8.41 | 8.79 | 7.85 | 1.35 | 460 | 552 | 8.81 | 0 | 2 |
| suwalki | mid | 12.65 | 13.20 | 12.11 | 1.65 | 670 | 1935 | 14.15 | 0 | 25 |
| suwalki | shore | 11.65 | 12.06 | 11.21 | 1.66 | 650 | 1980 | 12.14 | 0 | 0 |
| suwalki | in_forest | 12.95 | 14.13 | 12.27 | 1.44 | 556 | 3412 | 14.13 | 0 | 0 |
| suwalki | crop_field | 12.47 | 12.93 | 11.86 | 1.37 | 487 | 1420 | 13.11 | 0 | 0 |
| suwalki | village | 11.46 | 12.85 | 10.75 | 1.28 | 455 | 1319 | 12.85 | 0 | 0 |
| suwalki | first_fight | 12.85 | 16.21 | 12.08 | 1.51 | 593 | 1645 | 22.35 | 0 | 8 |
| suwalki | stress | 15.03 | 15.45 | 14.29 | 2.03 | 784 | 2944 | 83.86 | 2 | 2 |
| suwalki_town | town | 9.78 | 10.33 | 9.14 | 1.63 | 605 | 2335 | 10.36 | 0 | 25 |

An earlier recording run the same day (before the review fixes) exited 3 (first_fight hitch 30.6 ms, start 12.5 ms) and was discarded, not recorded. GPU-vs-reference tests re-run on the RX 580 after the review fixes: 8 / 8 PASS (2026-12-20).

`tools/perf.sh --suite --compare` (RX 580, 1920x1061, HIGH/fsr2_quality, warm). avg / GPU / draws /
compiles never move with the pass (within ±0.3 ms avg, draws +0, compiles +0 – the masks are the
same textures). The **hitch** gate (worst single frame > 10 ms and > 20 % worse than the recorded
row) flags some runs. Two rounds, `MASK_GPU_OFF=1` = the CPU path on the same tree:

| run | GPU pass | exit | flagged views (hitch ms; recorded) |
|---|---|---|---|
| a1 | on, a device per pass | 0 | – (village 12.8, first_fight 20.7) |
| a2 | on, a device per pass | 3 | village 15.4 (12.2) |
| a3 | on, a device per pass | 3 | start 13.1 (9.9), village 19.7 (12.2), first_fight 29.6 (18.8) |
| a4 | on, a device per pass | 3 | overview 10.6 (8.7), first_fight 30.0 (18.8) |
| a5 | on, a device per pass | 3 | first_fight 30.2 (18.8) |
| a6 | on, devices kept alive | 3 | in_forest 17.1 (13.6) |
| aA | off | 0 | – |
| aB | off | 0 | – |
| **b on1** | on, one session device | 3 | village 19.3 (12.2) |
| **b off1** | off | 0 | – |
| **b on2** | on, one session device | 0 | – |
| **b off2** | off | 3 | village 18.9 (12.2), first_fight 23.1 (18.8), stress 94.6 (83.5); avg +1.2–1.6 ms in those views |
| **b on3** | on, one session device | 3 | start 11.9 (9.9), first_fight 29.9 (18.8) |
| **b off3** | off | 0 | – |

Round b (the session device, after the coordinator's hitch-fix request): 2 of 3 "on" runs flag,
1 of 3 "off" runs flags too, so the hitch metric is noisy on both paths. The one pattern left:
first_fight's ~30 ms worst frame came in 4 of 8 "on" runs and in none of 8 "off" runs (worst off:
23.1 ms). Per the rule, not every on-run exits 0, so `--record` was **not** run and
`docs/perf/history.csv` was left unchanged by this run. The human accepted (2026-12-20, see the
waiver above) and the first_fight pattern moved to TASK-275p.

Rows of run a1 (exit 0):

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| suwalki | start | 9.45 | 9.81 | 9.02 | 1.39 | 486 | 1172 | 9.81 | 0 | 0 |
| suwalki | overview | 8.26 | 8.67 | 7.83 | 1.40 | 460 | 552 | 8.67 | 0 | 2 |
| suwalki | mid | 12.53 | 13.14 | 12.01 | 1.67 | 670 | 1935 | 13.14 | 0 | 25 |
| suwalki | shore | 11.72 | 12.09 | 11.23 | 1.63 | 650 | 1980 | 12.09 | 0 | 0 |
| suwalki | in_forest | 13.09 | 14.46 | 12.47 | 1.44 | 556 | 3412 | 14.46 | 0 | 0 |
| suwalki | crop_field | 12.34 | 12.95 | 11.80 | 1.39 | 487 | 1420 | 13.06 | 0 | 0 |
| suwalki | village | 11.65 | 12.81 | 10.82 | 1.29 | 455 | 1319 | 12.81 | 0 | 0 |
| suwalki | first_fight | 13.26 | 20.68 | 12.48 | 1.51 | 593 | 1645 | 20.68 | 0 | 8 |
| suwalki | stress | 15.03 | 17.85 | 14.29 | 2.04 | 784 | 2944 | 84.81 | 2 | 2 |
| suwalki_town | town | 9.73 | 10.25 | 9.15 | 1.62 | 605 | 2335 | 12.80 | 0 | 25 |

Rows of run b on2 (session device, exit 0):

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| suwalki | start | 9.59 | 10.04 | 9.03 | 1.35 | 486 | 1172 | 10.04 | 0 | 0 |
| suwalki | overview | 8.38 | 8.74 | 7.85 | 1.31 | 460 | 552 | 8.74 | 0 | 2 |
| suwalki | mid | 12.61 | 13.08 | 12.05 | 1.64 | 670 | 1935 | 13.39 | 0 | 25 |
| suwalki | shore | 11.76 | 12.08 | 11.26 | 1.63 | 650 | 1980 | 12.11 | 0 | 0 |
| suwalki | in_forest | 13.09 | 13.61 | 12.45 | 1.41 | 556 | 3412 | 13.78 | 0 | 0 |
| suwalki | crop_field | 12.43 | 12.96 | 11.81 | 1.37 | 487 | 1420 | 13.12 | 0 | 0 |
| suwalki | village | 11.63 | 12.23 | 10.81 | 1.25 | 455 | 1319 | 13.53 | 0 | 0 |
| suwalki | first_fight | 12.76 | 16.08 | 12.02 | 1.48 | 593 | 1645 | 17.12 | 0 | 8 |
| suwalki | stress | 15.03 | 15.46 | 14.28 | 2.03 | 786 | 2944 | 83.83 | 2 | 2 |
| suwalki_town | town | 9.69 | 10.24 | 9.15 | 1.64 | 605 | 2335 | 10.24 | 0 | 25 |
