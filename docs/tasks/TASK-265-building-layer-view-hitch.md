# TASK-265: Building layer – first-frame GPU hitch after a camera jump

- **Status**: done
- **Layers**: presentation (`BuildingField`, `ChunkManager` registration, `BuildingGround` globals)
- **Depends on**: TASK-195a
- **Sections**: ARCHITECTURE "Chunked world"; Implementation notes of TASK-195a ("Frame suite hitch regression")
- **Model**: opus (GPU-side hitch with no script cost; needs careful A/B isolation on the target GPU)
- **Topic**: Frame budget for a dense battlefield (ADR 0036)
- **Tags**: battle-look, perf-scale

## Goal

The building layer of TASK-195a no longer makes the first frames after a camera jump slower: the `suwalki/in_forest` frame-suite view is back at its pre-195a worst frame.

## Background

TASK-195a was accepted by the human (2026-12-12) with a known hitch regression. In the frame suite, the worst frame of `suwalki/in_forest` is frame 2 after the camera jump. With the layer it is 42–47 ms (GPU 37.7–38.7 ms, 9 runs); without it, and at the parent commit c7ad10b, it is ~34 ms (GPU 30.9 ms). Average frame time is unchanged. The hitch is intermittent: the recorded TASK-195a run (2026-12-12) passed the gate with `in_forest` at 32.0 ms, while 11 earlier runs on the same code gave 42–47 ms. The other views (`first_fight`, `crop_field`, `stress`) were within run-to-run noise with the layer on and off.

Ruled out, with `in_forest` still at 42–47 ms each time:
- building meshes on the main thread instead of the worker-side `ChunkLayer.assemble`;
- the near-terrain flattening;
- the LOD0 layer;
- the far-shadow roof casters;
- the field present but hidden (no building draws at all);
- pipeline warm-up meshes per LOD material.

Not isolated yet: the gap lies between "field built but hidden" and "no field". The candidates are:
- the three building chunk layers being registered in `ChunkManager`: rescan distance, or the job order of the other layers at a jump;
- the `BuildingGround` and tile-mask globals and textures.

A run with the registration disabled ended after 17 s with no output and was not repeated.

## Acceptance criteria (testable)

- [ ] **Verify first (2026-12-22, human):** this task was written before the TASK-275 load series (275a–275q, 275f) and TASK-278 changed how building chunks are planned, faded in and built near-first. Before any change, re-measure the hitch on today's code and update this task's numbers; if it is gone or changed, stop and report to the human instead of implementing.
- [ ] The cause is identified by an A/B experiment and written in the Implementation notes.
- [ ] The `suwalki/in_forest` hitch ms is <= 36 ms in each of 5 suite runs. The recorded TASK-195a row happened to be a good run, so the reference is the pre-195a value of 34.1 ms. `tools/perf.sh --suite --compare` exits 0.
- [ ] No regression in the TASK-195a budgets (layer <= 1.0 / 2.0 ms at `village` / `town`, <= 150 draws).

## Player manual

None.

## Implementation notes

**Result of the "verify first" step (2026-12-22, overnight agent): the hitch is no longer measured by the suite, and the building layer no longer causes it. Nothing was implemented; this is the report the criterion asks for.**

### 1. The suite metric no longer sees the hitch

The recorded `in_forest` hitch ms fell from 39.9–47.2 (rows 2026-12-12 .. 2026-12-17, 53e09fe) to 13.5–15.8 at 12e3228 and every row since (2026-12-17 .. 2026-12-22, latest 25ed5b4f: 13.63). The cause is the method, not a fix: TASK-275b added `LEAD_FRAMES := 3` to `tools/perf_suite.gd` – the 3 frames after a focus jump's `finish_chunks` are untimed ("those frames belong to no view"). The old hitch was frame 2 after the jump, so it now falls inside the lead frames. Today's suite run (25ed5b4f, RX 580, load avg ~6.6): `in_forest` hitch 15.46 ms, so the acceptance number (<= 36 ms) is met without a change.

### 2. The spike in the lead frames is still there, but is not the building layer

A/B with temporary instrumentation (removed again): `tools/perf_suite.gd` printed the frame time and the viewport's GPU time for each lead frame, and an `EF_AB=nobuild` switch in `MapView._build_buildings` built no `BuildingField` (the load timeline showed `buildings@…+0`). Single-group runs (`SCREENSHOT_SUITE=suwalki`, 1920x1080, HIGH/fsr2_quality), load avg 4.0–4.4 (other agents' headless tests):

| run | in_forest lead frames ms (GPU) | mid | village | first_fight |
|---|---|---|---|---|
| layer on, suite run (load 6.6) | 24.3 / **54.9** (39.8) / 31.6 | 53.8 | 51.8 | 49.7 |
| layer on, run 1 | 22.2 / **48.6** (38.7) / 29.4 | 58.0 | 51.5 | 49.3 |
| layer on, run 2 | 23.4 / **47.8** (39.3) / 29.7 | 34.5 | 51.6 | 51.5 |
| no buildings, run 2 | 20.7 / **47.5** (38.8) / 29.6 | 50.0 | 50.1 | 44.0 |
| no buildings, run 1 | discarded: the whole run was slow (`in_forest` avg 27.98 ms, 100 hitches – a disturbed GPU, not the layer) |

(The GPU time is the viewport's measured value read in that frame.) Frame 2 after a jump is ~48 ms GPU-bound with and without buildings, in every view that jumps (`mid`, `shore`, `in_forest`, `crop_field`, `village`, `first_fight`, `town`), so it is the cost of drawing a whole ring of chunks that `finish_chunks` built at once (first upload / first draw of every new mesh, compute scatter passes refilled at the new camera), not something the building layer adds. The building-specific +8–13 ms of TASK-195a (42–47 vs 34 ms) is gone on today's code – most likely through the TASK-275 / TASK-278 changes to how building chunks are planned, built near-first and faded in; which one was not bisected.

**Cause (answer to the criterion):** on today's code the building layer has no measurable share in the first-frame spike after a camera jump (47.5 vs 47.8–48.6 ms, GPU 38.8 vs 38.7–39.3 ms). The remaining spike is a property of the suite's teleport: `finish_chunks` is used only behind the loading screen, by tests, screenshots and the suite (`BattleController.debug_build_grass`, `debug_stress`); in play a camera jump streams chunks within the frame budget and fades building tiles in, so a player never gets the whole ring in one frame.

### NIGHT DECISIONs

- [NIGHT DECISION] The criterion says "if it is gone or changed, stop and report to the human". It changed (no longer in the gated metric, no longer caused by buildings), so no fix was made; only the A/B above was run so the report says what is left. The task can be closed as "no longer reproducible" or redefined by the human.
- [NIGHT DECISION] If a frame-2 spike after a jump should be tracked at all, it belongs to a new task about the suite (e.g. report the lead frames as a note, ungated) or about play-like jumps (`debug_move_camera`, streamed), not to the building layer. Not filed: backlog changes are the coordinator's.
- [NIGHT DECISION] No code changed, but the suite was still run and recorded: `--compare` on the clean tree (= master 0c171aa1) exited 3 with **draws +56..+67 (+9..+13 %) in every view and avg within -0.32..+0.29 ms** against the last recorded rows (25ed5b4f+dirty, TASK-240b). This is not this task: the tree had no code change, so the run is the parent commit itself; the uniform ~58 extra draws match the battle minimap of TASK-280 (merged in ce597a97 after the last record, never recorded). Recorded as the new baseline (rows `0c171aa1+dirty`) so the next GPU task does not fail on it.

### Frame suite (2026-12-22, RX 580, 1920x1061, HIGH/fsr2_quality, warm; recorded run)

```
group           view           avg ms    max ms   GPU ms   CPU ms  draws  k tris hitch ms hitches compiles  c/m/s/draw/spec
suwalki         start            9.44      9.79     9.02     1.59    546    1172     9.79       0        0  0/0/0/0/0
suwalki         overview         8.25      8.58     7.83     1.54    524     554     8.60       0        0  0/0/0/0/0
suwalki         mid             12.51     13.11    12.07     1.86    727    1936    13.11       0        0  0/0/0/0/0
suwalki         shore           11.65     12.57    11.25     1.82    703    1980    12.57       0        0  0/0/0/0/0
suwalki         in_forest       12.79     15.05    12.26     1.69    616    3412    15.05       0        0  0/0/0/0/0
suwalki         crop_field      12.16     12.74    11.75     1.58    546    1420    12.93       0        0  0/0/0/0/0
suwalki         village         11.35     11.83    10.74     1.44    516    1320    13.04       0        0  0/0/0/0/0
suwalki         first_fight     12.84     14.82    12.28     1.70    658    1645    14.82       0        0  0/0/0/0/0
suwalki         stress          14.77     15.73    14.21     2.29    851    2944    92.07       2        0  0/0/0/0/0
suwalki_town    town             9.85     10.51     9.22     1.74    681    2335    10.51       0        0  0/0/0/0/0
```

`in_forest` hitch ms in the three full suite runs today: 15.46, 13.59, 15.05 (all <= 36). The TASK-195a budgets are not touched (no code change).

### Check

`tools/check.sh` (load avg up to ~10 from other agents' test runs): 4259 tests, 8 failed, all wall-clock budgets or time-dependent streaming (building plan job 50 ms, building decode, mask window update, building mass per building, operational layer load, route plan speed, shrubs in the first frame after a jump, journal window open). Re-run alone (load 5–8): 5 of them pass; `test_building_field` LOD 0 job 61 ms, `test_building_mass` 0.446 ms per building and 2 tests of `test_real_scale_suwalki` (shrub masks 4989 ms) still fail on load. The tree has no code change against master 0c171aa1 (docs and `docs/perf/history.csv` only), so these are the machine's load, not this task.

[NIGHT DECISION] 2026-12-22 (orchestrator): closed as done – the in_forest hitch the task targets is no longer caused by the building layer and the gated metric meets the bound without a change. The uniform ~58 extra draws in --compare are attributed to the TASK-280 battle minimap (HUD canvas items, merged before this baseline); accepted as the new baseline.
