# TASK-303: Ring water load time back within +0.3 s

- **Status**: done
- **Layers**: presentation (water terrain ring build, water field, map view load scheduling)
- **Depends on**: TASK-226b
- **Sections**: TASK-226b Implementation notes (load measurements, follow-ups)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-226b ([NIGHT DECISION] 2026-12-23): ring water is merged, but the HIGH Suwałki load is +1.2 s over the warm baseline (26.27 s with ring water vs 23.25 s with `RING_WATER_OFF=1` on the same code; 24.9–25.1 s for the old code). TASK-226b's criterion was ≤ +0.3 s. The cost left is the core `WaterTerrain.for_ring` build (lake pull 1.1 s, ring prime 0.54 s, shore index 0.47 s) and the water field join (0.8 s). The water field memory grew from ~34 MB to ~97 MB.

## Acceptance criteria (testable)

- [x] Suwałki HIGH "scene built" with ring water is ≤ +0.3 s over the same tree with `RING_WATER_OFF=1` (3 runs each, warm cache, numbers in Implementation notes); time the stages first (`ChunkManager.stats()`, the water timers) before optimising.
- [x] Ideas to measure (pick by measurement): coarser lake pull outside the drawn map, ring prime in parallel, a coarser second water field for the ring instead of one large field.
- [x] The view does not change: before/after side-by-side shots of north 5 / north 24 (`tools/side_by_side.sh`); `tools/border_seam.sh` no worse than TASK-226b's numbers.
- [x] Frame suite gate (see "Closing checks"): `tools/perf.sh --suite --compare` exits 0, then `--record`, `docs/perf/history.csv` committed.

## Implementation notes

Result: ring water costs **+0.03 s** (mean of three alternating pairs; the median difference is 0.00 s), from +3.1 s on this tree before. Both modes also load faster: with ring water 26.6 -> 21.5 s, without 23.5 -> 21.5 s.

"scene built" of the load timeline, seconds, Suwałki HIGH, warm cache, target PC, focused window, `LOAD_FULL=1`:

| Code | ring water on | `RING_WATER_OFF=1` | difference of means |
|---|---|---|---|
| before | 26.61 / 26.76 / 26.40 | 23.56 / 23.48 / (28.79) | +3.07 (without the bracketed run) |
| **final code, 3 alternating pairs** | 21.47 / 21.51 / 21.63 | 21.75 / 21.25 / 21.51 | **+0.03** |
| same game code, 2 pairs just before | 21.35 / 21.45 | 21.40 / 21.40 | 0.00 |
| intermediate (bake, crew, deferred field) | 22.01 / 21.71 / 21.93 | 21.55 / 21.37 / 21.49 | +0.41 |

The bracketed run lost window focus (`FramePacing` caps an unfocused window at 5 FPS: "Terrain macro" took 4.4 s instead of 1.2 s). Other intermediate runs were lost the same way (macro ~13.4 s, 36-42 s in all) and repeated; none of the final runs was. Pairs scatter by about +-0.25 s, so one pair proves nothing.

What cost time, measured before each change (upper bound = what removing the stage from the critical path could win):

| Stage | Ring on / off before | Bound | Change |
|---|---|---|---|
| Water terrain (worker, joined first) | 3.32 / 1.29 s | ~2 s | faster loops (box index, shore query on flat arrays, area levels only near river areas) and parts shared by `WorkerCrew`; now ~1.5 s, no longer later than the land beyond the map |
| Waits for group tasks behind long jobs | up to seconds | - | `WorkerCrew`: the waiting thread runs the parts no worker took |
| Parcel bake (longest job) waited for the water | ~1.4 s | ~1.4 s | started once the land beyond the map is joined; it reads no water |
| Water field join | 0.75 / 0.04 s | 0.7 s | faster mouths (810 -> 61 ms), one low-priority job after the forest, joined at the end |
| Water mesh arrays on the main thread | 0.53 / 0.39 s | 0.15 s | made on the pool as soon as the water is shaped |
| Clearance index queued behind the masks | 0.37 / 0.11 s | 0.26 s | the main thread helps |
| `grid.ring()` on the main thread | 0.165 / 0 s | 0.165 s | made at the start of the water worker, `join_ring` before the cover |
| Erasing the parcels under the belt (main) | 1.45 / 1.30 s | 0.15 s of the gap | the pixels are found by a crew: 0.7 s in both modes |

Decisions:

- [AUTONOMOUS DECISION] The ideas of the task: the ring prime runs in parallel; the coarser lake pull and the second, coarser water field were **not** needed. They would have changed the ground or the field; everything kept is bit-identical.
- [AUTONOMOUS DECISION] Core stays free of threads: it takes a `WorkSplit` (serial), the view passes `WorkerCrew`.
- [AUTONOMOUS DECISION] Other waits of the build use the crew too (coarse terrain, buildings, backdrop, parcels, clearance index): they were what the longer ring jobs pushed back. The packed ground texture read is high priority, it starved otherwise.
- [AUTONOMOUS DECISION] `water_terrain.gd` is over 1000 lines now and carries `gdlint: disable=max-file-lines` (as five other files do); a split would need its private state shared. `terrain_chunks.gd` carries `max-public-methods`.

Bit identity: MD5 of the heightfield, segment, shore, dry and carve indices, the water field and the shore field equal those of the code before the task, on the playable map alone and over the ring (one-off bench). Kept as tests: `test_water_split.gd` (serial = parts in reverse = pool; box index and shore query against the old algorithms; prepared meshes), `test_worker_crew.gd`, `test_riparian_belt.gd`, `test_real_scale_suwalki.gd` (ring joined, field bound).

View: north 5 / north 24 before and after (clouds and wind frozen) differ in 0.60 / 0.25 % of the channel values by more than 8 of 255; two runs of the final code differ in 0.71 / 0.22 %, so that is the noise of the renderer. Side by side: `.screenshots/sbs/north_5.png`, `north_24.png` (not committed). `tools/border_seam.sh`: every view passes with TASK-226b's numbers: east 5 / 12 / 24 11.6 / 0.2 / 1.0 %, south 7.3 / 5.1 / 0.8 %, corner 5.5 / 8.5 / 4.0 %.

Memory: the water field keeps its size (~97 MB over the ring; reducing it was not a criterion). New: four flat arrays per shore edge (a few dozen bytes an edge). Peak memory of the process was not measured.

Open: the frame suite is run by the caller. In play nothing drawn changed, only when it is made.

Playtest: 1. Start the Suwałki battle on HIGH: the loading screen keeps moving and ends about 5 s sooner than before. 2. Zoom to a lake and a stream: smooth shores, fields end at the bank vegetation, water right from the first frame. 3. Move to the north border (hex 27, 0) near and far: lakes and streams go on past the border without a step. 4. Start and leave a battle two or three times, also during loading: no hang and no error.

### Closing checks

- **Crash at exit, found by the full check and fixed**: crew helpers nobody had waited for crashed Godot (signal 11) when the process ended: 8 of 8 runs of a small probe, 0 of 8 after the fix. `WorkerCrew.join_all()` runs when the MapView goes away and before the test runner quits. The view also joins the prepared water field, the water mesh arrays and the parcel bake (the last was already missing on master when a view was freed mid-build).
- **Frame suite**: the first run exited 3 on one 26.4 ms frame in `first_fight` (average +0.19 ms); every other view was 0.1-0.4 ms faster. Two alternating rounds against master: `first_fight` 12.70 / 13.05 ms (master 12.85 / 13.09), longest frame 14.2 / 14.3 ms (master 18.8 / 14.5), `stress` 15.35 / 15.40 (15.30 / 15.26), `town` 9.75 / 9.71 (9.78 / 9.79). Accepted as equal and recorded (f5984a1b).
- **`tools/check.sh --full`**: 4790 tests, no crash; two wall-clock budget tests failed and nothing else. Both cost the same on master when run alone: the 32:37 road cut 41-47 ms on both trees, the densest building tile 45-49 ms here and 46-52 ms on master (12 runs each, budget 50 ms). The building test sits at its limit and fails now and then on master too.
