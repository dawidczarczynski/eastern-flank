# TASK-275n: Terrain load time (4c/n) – terrain and buildings fade in and go near-first

- **Status**: to playtest
- **Layers**: presentation (terrain / terrain_near / buildings / buildings_far chunk layers, `ChunkRings`, fade)
- **Depends on**: TASK-275m
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; TASK-275b (fade); TASK-275j Implementation notes §1, §3
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Fine terrain and buildings are built only in the start view behind the loading screen; beyond it coarse terrain shows until the fine chunk fades in, and far buildings fade in. With 275k/275l/275m (and later 275g) "scene built" reaches <= 30 s.

## Context

- 275j bounds ("scene built"): terrain + terrain_near layers off −3.4 s (47:45) / −4.6 s (Vilnius), buildings* −2.3 / −10.7 s. Terrain plan 12.4 / 15.3 s worker time (~115 µs per vertex, 84 fine chunks = the whole cut); buildings 9.2 / ~43 s.
- Terrain and buildings do not fade in yet; reuse 275b's fade (instance uniform / transparency 0 → 1 over 0.6 s) so no new pipeline compiles.
- Start rules (frustum ∩ reach + 300 m, no 1.5 factor while loading) come from TASK-275m (mechanism folded in from TASK-275d), which leaves these layers as "full".
- Siblings: TASK-275m (4b, roads + the near-first mechanism folded in from TASK-275d).

## Decisions so far (2026-12-18, human)

- Terrain layers go near-first too; far ground stays coarse until the fine chunk fades in.
- Load gate: >= 70 % of the terrain + buildings layers-off bound, re-measured at task start.
- The stretch goal lives only here.

## Acceptance criteria (testable)

- [ ] Before any change: with a throwaway switch (not committed) that skips far terrain and building chunks, time the three hexes with `tools/load_time.sh` (median of 3); record the re-measured bound. If it is < half of the 275j figures, stop and ask the human.
- [ ] Chunks of `terrain`, `terrain_near`, `buildings`, `buildings_far` built after the first frame start at fade 0, rise monotonically and reach 1 within 1 s; chunks built behind the loading screen start at 1; frame suite +0 pipeline compiles.
- [ ] The `terrain` / `terrain_near` / `buildings` / `buildings_far` rows in `chunk_rings.tres` use the 275m start rule; the set built before the first frame = chunks touching (start frustum ∩ reach + 300 m) (test per layer).
- [ ] No hole: every ground point of the cut has coarse or fine terrain at the first frame and during the fade (test: sample a grid over the cut); fine and coarse do not z-fight while fading (fine fades over coarse, then coarse hidden).
- [ ] Terrain seams between a fine chunk and the coarse terrain stay within the existing skirt / seam tolerance (existing seam test still passes).
- [ ] The view ring completes <= 10 s after the first frame at 60 FPS; an early pan builds the nearest unbuilt chunk first.
- [ ] `LOAD_FULL=1` (275m) waits for these layers too.
- [ ] Load gate: "scene built" drops by >= 70 % of the re-measured terrain + buildings bound at 47:45, town and Vilnius (median of 3, RX 580 / i5-2500K).
- [ ] Stretch, not a gate: 47:45 <= 35 s, town <= 22 s, Vilnius <= 45 s; with 275k/275l/275m (275g later) "scene built" <= 30 s.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (views start, overview, mid, in_forest, village, town), recorded (`--record`, `docs/perf/history.csv` committed), rows in Implementation notes; first-second hitch after the loading screen not worse than the last recorded row.

## Playtest (for the human)

1. Load 47:45, the town and Vilnius; read `Load timeline:`.
2. In the first 10 s zoom out, tilt and pan: coarse ground at worst, never holes; fine terrain and far buildings fade in without popping or flicker where coarse meets fine.
3. After ~15 s (Vilnius ~30 s) with the camera standing still the picture equals the old fully built scene; while panning the rest streams more slowly, without stutter.
4. Rare edge case to look for: zoom in below ~1.7 km right onto ground that is just fading in: a thin step may show for under a second at the border of the near (fine-detail) terrain.

## Player manual

None (load time only).

## Out of scope

- Cheaper terrain / building plans (TASK-275e); road chunks (TASK-275m); vegetation masks (TASK-275g).

## Implementation notes

### Result 2026-12-19: terrain and buildings near-first with a vertex-shader fade; 47:45 44.8 -> 41.1 s, town 28.9 -> 25.2 s, Vilnius 86.0 -> 75.1 s (96-109 % of the bound); ring fill after loading 13 / 8 / 26 s with a still camera (criterion <= 10 s met in town only)

**1. Upper bound (before any change).** Base re-measured the same day (`tools/load_time.sh`, `LOAD_FULL=0`, RX 580 / i5-2500K, logs `.screenshots/load_time/275n_base`): 47:45 45.57 / 44.67 / 44.81 -> **44.81 s**; town 38.12 (slow outlier) / 28.85 / 28.12 -> **28.85 s**; Vilnius 86.03 / 86.56 / 85.42 -> **86.03 s**. Throwaway switch: the `terrain`, `terrain_near`, `buildings_near`, `buildings`, `buildings_far` rows of `chunk_rings.tres` set to `&"view"` (= the 275m start rule, no fade; logs `275n_bound`): 47:45 41.24 / 41.43 / 41.72 -> **41.43 s (-3.38)**; town 25.02 / 25.19 / 24.86 -> **25.02 s (-3.83)**; Vilnius 74.62 / 74.86 / 74.71 -> **74.71 s (-11.32)**. Against the 275j figures (terrain + buildings: -5.7 s at 47:45, -15.3 s at Vilnius; half = 2.85 / 7.65): above half, go on. Gate (70 %): 47:45 <= 42.44 s, town <= 26.17 s, Vilnius <= 78.11 s. (The switch became the shipped rows, so nothing to remove.)

**2. What changed**

- `data/visuals/chunk_rings.tres`: `terrain`, `terrain_near`, `buildings_near`, `buildings`, `buildings_far` start rules `&"full"` -> `&"view"` (start frustum, nearest point within draw reach + 300 m; no 1.5 factor). No battle layer is "full" any more. `LOAD_FULL=1` (`limit_start = false`) still builds every whole ring, these layers included (test).
- **Fade without a discard** (`ChunkFade`, `src/presentation/chunk_fade.gd`; `assets/shaders/chunk_fade.gdshaderinc`, its text = `ChunkFade.SHADER_FUNCTIONS`, test). A chunk built in play (`ChunkManager.building_at_once()` false) gets `chunk_fade` 0 -> 1 over 0.6 s; built behind the loading screen / by `finish_chunks` it never fades.
  - Known edge case (rare, <= 0.6 s): a near chunk built while the fine chunk under it is still morphing takes the fine chunk's *final* heights for its "fine" edges and morph source, so along that near chunk's border to the still-morphing fine mesh there can be a small step for the rest of that fine chunk's fade (the 0.02 near skirt hides only small ones). It needs the camera to zoom in below 12 units within 0.6 s of a fine chunk streaming in at the same spot.
  - Terrain (`TerrainChunks`, `TerrainNear`, `terrain.gdshader` vertex()): the coarser stand-in leaves at once (the chunk's coarse triangles leave the group's index buffer / the near chunk's fine block is holed, as before) and the new mesh **morphs** from exactly that surface to its own: the UV (the terrain shader reads none) carries the coarser height and packed normal under each vertex (`TerrainChunks.morph_uv`: the coarse cell's triangle on the same b-c diagonal, barycentric; near chunks: their `fine_y` / `fine_n`; skirt vertices morph `SKIRT_DEPTH` below their edge vertex). At fade 0 the fine chunk is the coarse one triangle for triangle (test: every surface vertex within 1e-4 of the coarse mesh) -> no hole, no overlap, so no z-fight; the coarse/fine seam keeps the skirt (existing seam tests pass).
  - Buildings (`BuildingField`, `building_body.gdshaderinc`): the tile mask is RGBA8 – R the bits (new `BuildingLod.MASK_FAR` = a built silhouette tile), G / B / A what is left of the LOD0 / LOD1 / silhouette tile's fade. A building whose tile fades in **rises from its base** (vertical scale about its anchor) where no coarser LOD drew it before (far silhouettes coming in from nothing; LOD1 where no silhouette tile is built); where a coarser LOD drew it the hand-over is at once, as at any LOD change.
  - Criterion "fine fades over coarse, then coarse hidden; no z-fight": **met by the vertex morph** – the coarse ground is hidden at once, but the fine chunk starts exactly on it and morphs to its own shape, so nothing pops and the two never overlap. Why not a dissolve: the first implementation was a screen-space dither (`discard` in the opaque terrain / building fragment shaders, the stand-in drawing the exact complement). It passed every test but cost the frame suite **+0.5 to +1.1 ms GPU on every view** (exit 3: start +0.59, overview +0.89, village +1.10, stress +1.10 ...); the same tree with the two `discard`s removed measured within +-0.3 ms (A/B, logs in the scratch run). A `discard` anywhere in these shaders loses the early depth test for all pixels, fading or not. So the fade moved into the vertex shader (morph / rise): +0 pipeline compiles, no new draw, cost within noise.
- Docs: ARCHITECTURE "Chunked world" (start rules, chunk fade, RGBA8 tile mask) and "Terrain rendering".

**3. Load** (`tools/load_time.sh`, median of 3, final tree, logs `.screenshots/load_time/275n_final`):

| "scene built" (s) | base (today) | bound | runs | **median** | change | share of the bound (gate 70 %) |
|---|---|---|---|---|---|---|
| 47:45 | 44.81 | 41.43 | 41.32 / 41.12 / 40.98 | **41.12** | -3.69 | 109 % |
| town | 28.85 | 25.02 | 25.17 / 25.03 / 25.95 | **25.17** | -3.68 | 96 % |
| Vilnius 64:17 | 86.03 | 74.71 | 75.13 / 76.06 / 74.85 | **75.13** | -10.90 | 96 % |

Stretch (not a gate) missed: 47:45 41.1 (<= 35), town 25.2 (<= 22), Vilnius 75.1 (<= 45). What remains at Vilnius is mostly the 9 start road chunks (TASK-275i) and the map build.

**4. After the first frame: ring fill with a still camera (human decision 2026-12-19: "high priority while still").** The moved work is ~12 s (47:45) / ~41 s (Vilnius) of worker plan time (terrain 8 / 14 s, buildings 4 / 27 s). At low pool priority the shared lane plans on **one** thread (Godot caps low-priority tasks at ~30 % of the pool: one thread on 4 cores, TASK-275m) -> 17.4 / 14.2 / 42-43 s.
- `MapView.note_camera(transform, now)` (every frame, from `_process`): when the camera transform (pan, zoom, tilt) has not changed for `CAMERA_SETTLE_USEC` (0.5 s), `ChunkManager.camera_still` is on. Then in play the shared lane plans at **high** pool priority on its play workers (cores - 2) and the road (own_batch) lane starts no batch while the shared lane has work. A moving camera drops back to low priority at once; the road lane also waits for a high-priority shared batch that is still running when the camera starts to move (without that a 239 ms frame in the pan probe: three busy workers kept the renderer's own pool tasks waiting). Tests: `test_chunk_manager` (moving: low priority, both lanes; still: high, the road lane waits, also beside a running high batch after the camera moved; loading: both lanes), `test_map_view_chunks` (still only after the settle time; a pan or a tilt resets it).
- Ring fill (`Chunk rings:` line, `tools/load_time.sh --runs=1`, camera standing still, logs `275n_still2`): **47:45 13.4 s, town 8.4 s, Vilnius 25.9 s** (low priority: 17.4 / 14.2 / 42.2 s). "<= 10 s" met in town only; the rest is the plan cost (TASK-275e / 275f). Road view ring afterwards: 76 / 46 / 171 s (it waits for the shared lane).
- **Pan probe** (Suwalki battle, `LOAD_FULL=0`, `SCREENSHOT_STREAM=1`, `SCREENSHOT_PAN=30;3`, 3000 frames, 1920x1061; still for ~0.85 s after loading, then panning): runs with the final code: worst 48.1 / 49.1 / 47.9 / **107.7** ms, frames > 25 ms 26 / 24 / 22 / **56**; low priority only (same tool): 48.5 ms, 22. The 108 ms run was the noisy one of the series (its rings also finished 8 s earlier than the others, so the machine state differed); no run came near the 1.9 s freeze. What bounds a pan that starts during a high-priority batch: that batch runs to its end (a batch stops growing at ~150 ms of estimated plan time per worker, `BATCH_USEC_PER_WORKER`, at least one job per worker, so its tail is about one batch, one long terrain plan at most ~0.5 s) and the road lane does not start beside it. A one-job-per-worker cap for high batches (tail = one job) was tried: pan 48 ms / 26, but the fill was slower (14.3 / 11.2 / 29.3 s), so it is not in.
- **Tool fix** (`tools/screenshot.gd`): with `SCREENSHOT_STREAM` the screenshot tool no longer calls `debug_build_grass` (= `finish_chunks`) before the frame probe. It did before, so the TASK-275m and earlier stream numbers measured an already built scene after a hidden block (~80 s at Vilnius); the pan probe numbers above use the fixed tool (both variants).
- **Vilnius streaming probe** (`SCREENSHOT_SCENE=terrain_view SCREENSHOT_TERRAIN=64:17`, `LOAD_FULL=0`, `SCREENSHOT_STREAM=1`, 4000 frames, standing, fixed tool): rings complete 26.0 s, **avg 10.07 ms, worst 14.3 ms, 0 frames > 25 ms** while the building tiles of the ring fade in. The tile mask re-upload during building fades (`_set_mask_fade` + `ImageTexture.update` once a frame while a tile fades) costs nothing measurable: the mask is one RGBA8 texel per 3-unit tile plus margins (a few KB at Vilnius), so it is left as is (no dirty-rect upload).

**5. Frame suite** (`tools/perf.sh --suite --compare --record`, RX 580, 1920x1061, HIGH/fsr2_quality, warm; exit 0, recorded 10 rows `e6e8370+dirty`):

| view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles | vs last recorded |
|---|---|---|---|---|---|---|---|---|---|---|
| start | 9.57 | 9.88 | 9.03 | 1.35 | 486 | 1172 | 9.88 | 0 | 0 | +0.03 ms, draws +2 |
| overview | 8.34 | 8.71 | 7.81 | 1.33 | 460 | 552 | 8.71 | 0 | 2 | +0.09 ms |
| mid | 12.61 | 13.12 | 12.05 | 1.63 | 670 | 1935 | 13.43 | 0 | 25 | +0.03 ms |
| shore | 11.82 | 13.09 | 11.28 | 1.61 | 650 | 1980 | 13.09 | 0 | 0 | -0.05 ms |
| in_forest | 12.96 | 13.56 | 12.26 | 1.41 | 556 | 3412 | 13.56 | 0 | 0 | -0.25 ms |
| crop_field | 12.38 | 12.93 | 11.80 | 1.38 | 487 | 1420 | 13.14 | 0 | 0 | +0.06 ms |
| village | 11.36 | 11.97 | 10.70 | 1.27 | 455 | 1319 | 12.21 | 0 | 0 | +0.05 ms |
| first_fight | 13.35 | 18.82 | 12.56 | 1.51 | 593 | 1645 | 18.82 | 0 | 8 | +0.18 ms |
| stress | 14.97 | 15.39 | 14.23 | 2.04 | 784 | 2944 | 83.53 | 2 | 2 | +0.10 ms, draws -2 |
| town | 9.77 | 13.06 | 9.12 | 1.68 | 605 | 2335 | 13.06 | 0 | 25 | +0.15 ms |

Pipeline compiles unchanged against the last recorded row on every view (0 / 2 / 25 / 0 / 0 / 0 / 0 / 8 / 2 / 25, as in TASK-275m's rows). (The suite loads with `LOAD_FULL=1`, so it measures the fade code's always-on cost, not the streaming.)

Re-run after the still-camera high priority (§4), `--compare` against the rows above: **exit 3 on one hitch only** – overview hitch 10.5 ms (was 8.7), avg +0.01 ms, draws +0, compiles +0; every other view within -0.23 / +0.17 ms, draws +0, compiles +0. Not recorded (hitch-only, left to the human, like TASK-275m's overview hitch noise); the frame suite loads with `LOAD_FULL=1`, so the priority switch has no ring left to plan in it.

**6. Tests.** `test_chunk_fade` (include = reference text, no `discard` in the terrain / building shaders, packed normals, ease, fade 0 -> 1 monotonic within 1 s, cancel), `test_terrain_near` (fine chunk built in play: fades, coarse leaves at once, morph start on the coarse mesh within 1e-4, every half unit of the cut has ground at the first frame and during the fade, freed mid-fade; near chunk morphs from the fine surface), `test_building_field` (tile built in play: mask fade 1 -> 0 monotonic within 1 s, MID / FAR bits; per layer the set built behind the loading screen = chunks touching start frustum within reach + 300 m, part of the ring left for later; `LOAD_FULL` radius 0 for all five layers), `test_chunk_start_rules` / `test_road_ribbon_field` (rows now "view"), `test_map_view_detail` (fine UVs hold the morph source). `docs/images/gameplay.png` refreshed (`LOAD_FULL=1`, unchanged look).

