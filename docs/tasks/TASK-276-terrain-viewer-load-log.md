# TASK-276: Terrain viewer: live load log on the loading screen (stages, per-thread jobs, chunk layer progress)

- **Status**: to playtest
- **Layers**: presentation (`LoadTimeline`, `WorkerJob`, `WorkerBlocks`, `ChunkManager`, `LoadingScreen`, `TerrainViewController`), devtools
- **Depends on**: –
- **Sections**: ARCHITECTURE "Chunked world"; TASK-275a Implementation notes (LoadTimeline); docs/TOOLS.md (terrain viewer)
- **Model**: opus
- **Topic**: Devtools
- **Tags**: perf-scale

## Goal

While the devtools terrain viewer loads, the loading screen shows live what the load is doing, so the human can see where the time goes without reading the log afterwards: the stage log, what every thread is running right now, and how far each chunk layer is.

## Decisions (human, 2026-12-19)

- Terrain viewer only; the game's loading screen stays as it is (no panel, no cost).
- Content: stage log, per-thread jobs, chunk layer progress. Resource usage (RAM, VRAM) is not asked for.

## Assumptions

- **Look:** a dev panel, not a game HUD element: reuse the FpsOverlay / HUD mono font and `UiPalette` colours (HUD_TEXT, HUD_MUTED, AMBER for the running stage), dark translucent backing, beside or below the existing centred loading notice; no new mockup needed (devtools, similar component: `FpsOverlay`).
- **Per-thread view** comes from our own instrumentation: Godot's WorkerThreadPool does not report what its threads run. A thread-safe job registry (mutex) that `WorkerJob`, `WorkerBlocks` and `ChunkManager` jobs report into (begin / end with `OS.get_thread_caller_id()`, a short description e.g. "plan buildings 12,7", start tick); the panel reads a snapshot. Off (a no-op costing ~nothing) unless the viewer turns it on, so the game and the load-time measurements are not affected.
- The panel refreshes a few times a second; it can only update on frames the main thread gets, so a long blocking main-thread stage shows as that stage running with its elapsed time frozen until it ends – the panel then says which stage blocked.

## Acceptance criteria (testable)

- [x] Stage log: the LoadTimeline stages as they open and close (indented by depth, start s, duration ms; the open one marked as running with its elapsed time), newest at the bottom, scrolls when long.
- [x] Per-thread jobs: one row per thread that ran a job (main + each worker id), showing the running job and how long it has run, or "idle"; plus the count of queued / running jobs. Test: a registry fed from two fake threads returns both rows with their jobs; ending a job makes the row idle.
- [x] Chunk layer progress: per chunk layer (terrain, terrain_near, buildings, buildings_far, roads, trees, …) start-set chunks planned / built of total and plan / build ms so far (from `ChunkManager.stats()` or a snapshot of it).
- [x] Shown only in the terrain viewer (`TerrainViewController` / `TerrainViewSetup` path); the battle's loading screen has no panel (test).
- [x] With the registry off, the job wrappers do no locking (test or code check); `tools/load_time.sh` "scene built" at 47:45 within noise of the last recorded value (not slower than +2 %).
- [x] After the load the panel goes away with the loading screen; optionally the final timeline `block()` stays printed in the log as today.
- [x] Unit tests need no GPU; `tools/check.sh` passes.

## Playtest (for the human)

1. Devtools → terrain viewer → pick 47:45, then Vilnius 64:17 (with the log on the load is ~3-5 s slower; `LOAD_LOG=0` turns it off).
2. Watch the loading screen: stages appear and close, threads show their running jobs, chunk layers count up.
3. Start a normal battle: its loading screen has no panel.

## Player manual

None (devtools only).

## Out of scope

- RAM / VRAM / CPU % readouts; the game's loading screen; a post-load profiler view.

## Implementation notes

- **Registry** `LoadJobs` (src/presentation/load_jobs.gd): static `active` (null by default, the game never sets it). Job sites read `active` once; when null they do nothing (no mutex, no string formatting) – `LoadJobs.wrap(work, desc)` / `wrap_group(work, count, desc)` return `work` itself. When on: `submit(n)` at queue time, `begin(desc)` / `end()` on the running thread (`OS.get_thread_caller_id()`, a per-thread stack for nested jobs), one mutex; `rows()` gives main first, then "worker N" in first-seen order with the running job, its elapsed ms, jobs done and busy time; `queued()` / `running()`.
- **Instrumented**: `WorkerJob`, `WorkerBlocks`, `ChunkManager.Batch` (chunk plans: "plan <layer> x,z [part i/n]"), and the direct pool sites backdrop ring heights, building mask, building boxes, forest ground, farmland parcels, drape, parcel spans / edges, coarse terrain, terrain lattice blocks, tree lines, water field. Not wrapped: `BackdropMesh` "Backdrop" (one group element per vertex – a lock per vertex would cost real time when on) and `TerrainTextures` (cache read / pack, tiny).
- **Chunk layer progress**: `ChunkManager.progress()` – per layer built / planned (built + plans waiting for their build) / total (built + every job queued, planning or planned) and summed plan / build ms. `LoadTimeline.stages()` now also gives `open`.
- **Panel** `LoadLogPanel` (src/presentation/ui/load_log_panel.gd) + text `LoadLogText` (pure, tested): left the stage log (indented, start s, ms, `/w` for worker stages, open ones amber with "running", RichTextLabel following the end), right THREADS (queued / running header, main row shows the open main stage when it runs no job, one row per worker) and CHUNK LAYERS. Dark `UiPalette.PANEL` boxes, HUD mono 11 px, the centred notice untouched. Refresh every 250 ms; a main-thread gap > 0.5 s adds an amber "main thread blocked X s in <stage>" note (last 4).
- **Hook**: `BattleController._loading_screen_shown(loading)` (no-op) right after the loading screen is added; `TerrainViewController` overrides it: `LoadJobs.start()` + the panel as a child of the loading screen, so it goes with `loading.finish()`; its `_exit_tree` stops the registry. The battle's loading screen gets nothing (test). `LOAD_LOG=0` turns the viewer's panel off; `tools/load_time.sh` sets it (timings stay comparable with the earlier rows; `LOAD_LOG=1 tools/load_time.sh` measures with the log on).
- **Tooling**: `tools/screenshot.gd` `SCREENSHOT_LOADING_STAGE=<stage>[:<ms>]` saves the loading screen <ms> after that timeline stage began (passed through WSLENV by screenshot.sh). Shot: `SCREENSHOT_RESOLUTION=1600x900 SCREENSHOT_SCENE=terrain_view SCREENSHOT_TERRAIN=47:45 LOAD_FULL=0 SCREENSHOT_LOADING_STAGE=chunk_prebuild:2500 tools/screenshot.sh .screenshots/load_log.png` (in a screenshot run the scene does not process, so the tool refreshes the panel once before the grab).
- **Seen in the first shot** (47:45, 2.5 s into the chunk prebuild): `unit_views` runs 4.4 s although the viewer has no units (it waits drawn frames while the 4 workers plan road ribbon chunks at 0.4–0.5 s each); road_ribbons 0/9 planned while everything else is planned.
- Tests: tests/unit/test_load_jobs.gd (8), tests/unit/test_load_log_panel.gd (8), 2 new in test_chunk_manager.gd. HUD / devtools only: no frame suite.
- **Load time** (`tools/load_time.sh --hexes=47:45`, 3 runs, RX 580 / i5-2500K): log off (`LOAD_LOG=0`, the tool's default now) 41.95 / 41.01 / 41.14 s, **median 41.14 s** (TASK-275n: 41.1 s – within noise, the job sites cost nothing when off). With the log on (the first round, before the switch existed) 45.94 / 47.01 / 42.59 s, median 45.94 s: viewing the log costs a few seconds of load (map_build 36.2 s vs ~32.8 s; the lock per group element in the many-element groups and the panel's refreshes) – which is why load_time runs with it off.
