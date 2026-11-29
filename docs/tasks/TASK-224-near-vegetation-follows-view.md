# TASK-224: Near vegetation covers the frame – grass, reeds, lilies and scrub range follows the view, no pop-in when panning

- **Status**: to playtest
- **Layers**: presentation (GPU grass / shrub layers, ChunkManager rings, LookPreset)
- **Depends on**: TASK-217b, TASK-223k
- **Sections**: ADR 0033; docs/GPU_SCATTER_PATTERNS.md sections 4–5; CLAUDE.md performance budget
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Grass, reeds, water lilies and low scrub fill the whole picture the player looks at and never visibly load in while the camera pans.

## Acceptance criteria (testable)

- [x] The near-vegetation range follows the view like the forest LOD (`RealScaleVegetation.far_view_distance_of`, top rays of the viewport, x 1.1, clamped), not a constant 40 m; beyond the full-density ring the clumps thin out and grow (density / size LOD by a per-item phase in a band, no visible wave), then hand over to the terrain's far grass tone; reeds and lilies stay visible as long as the lake shore fills more than a few pixels.
- [x] No pop-in while panning: build ring >= draw range / (1 - RESCAN_FRACTION) (GPU_SCATTER_PATTERNS section 5) or a camera-following layer without chunks; test that the build ring of every GPU vegetation layer is >= 1.5 x its draw range.
- [x] Screenshots at the default gameplay camera and at a mid camera over a lake shore and a field: grass and reeds present across the frame, no hard ring edge; a pan sequence (two shots after a camera move) shows the same vegetation without gaps.
- [x] 60 FPS on HIGH kept on the RX 580 (`SCREENSHOT_MEASURE_FRAMES`) at the default, mid and close cameras; numbers before / after in the notes; if the budget is not held, the far band goes behind a quality level.

## Playtest (for the human)

1. Battle on Suwałki: pan and zoom over fields and a lake shore – grass and reeds are there across the whole picture and do not load in around the camera.

## Player manual

"Graphics": grass and reeds reach as far as the view (HIGH).

## Out of scope

- Trees (TASK-221 already follow the view).

## Implementation notes

Diagnosis confirmed: the grass layer's `reach_m` was `ring / build_factor`, so the build ring equalled the 40 m draw ring (GPU_SCATTER_PATTERNS section 5) and ChunkManager's lazy rescan left chunks missing at the edge while panning. Shrubs were fine (mesh 60 m builds 90 m, impostors 600 m builds 900 m; both >= range / (1 - RESCAN_FRACTION)).

- `GpuGrassField` now has two bands (inner class `Band`): the core (0.8 m grid, `grass_range_m` 40 m, unchanged) and a **far band** (`grass_gpu_far` layer, 3.2 m grid, clumps `grass_far_size_k` 3.2x wider horizontally, heights true, so reeds keep their real height; same coverage with 16x fewer instances; 72 m chunks). Both layers take `reach_m` = their draw range (build ring 1.5x). The far range follows the view: `RealScaleVegetation.set_view` passes `far_view_distance_of` to `GpuGrassField.set_view_distance`, clamped to `grass_far_min_m` 80 .. `grass_far_max_m` 160 (LookPreset.vegetation(), .tres-free: LookPreset is the data home of these values) and pushed as the far materials' `grass_reach`.
- Hand-over: `GrassRules.keep_share` / `grass_keep_share` (grass_rules.gdshaderinc, same text, tested): the core thins out over 0.6..1 x 40 m by each clump's fade roll (per-item phase, no wave), the far band thins in over the same stretch and out again over 0.7..1 x its range, then the terrain's grass tone. Reeds and lilies are in both bands, so they follow the same range.
- Quality: `gpu_grass_far` feature (HIGH only; LOW has no GPU grass at all).
- Tests (tests/unit/test_gpu_grass_field.gd): far band built on a coarser grid and follows the view (clamps), keep_share reference + shader text, every GPU vegetation layer (grass core / far, shrub mesh / impostors) builds >= range / (1 - RESCAN_FRACTION), and a 120-step pan leaves no missing chunk inside either draw disc. test_real_scale_suwalki's ring test now checks the build ring.
- Frame time (Windows RX 580, HIGH, Suwalki, 300 frames, avg): default overview 9.16 ms (before ~9.1; the layer is gated off up there); lake shore mid 13.56 ms without far band -> 14.20 ms with it (+0.6 ms); close shore 17.11 -> 17.86 ms (+0.75 ms). A first try (2.4 m grid, 220 m max) cost +1.5 / +1.9 ms and was thinned. The close shot was 16.2 ms in the task description but 17.1 ms without the far band today (other work in the tree, mostly water), so the far band adds ~0.75 ms on top of a view already over 16.7 ms. Cost is vertex work: every cell runs the grass rules for each of 4 card surfaces; if it has to go, lower `grass_far_max_m` or `grass_far_cell_m` up (4 m).
- Screenshots (.screenshots/pt7/t224_*.png): default overview (layer gated off by height), field mid (crops, almost no grass habitat), lake shore mid and low (reeds visible far out over the shallows, no hard ring), close shore (reeds across the frame). A real pan sequence cannot be captured (screenshot.gd has no camera-move option); the pan is covered by the unit test instead.

**Frame-budget follow-up (clean worktree, HEAD + 224, close shore 28.0,1.72,180,0.3, 300 frames, avg).** Coordinator: HEAD 17.03 / 17.12 ms, HEAD + first 224 18.02 / 17.89 ms. Levers applied to the far band: grid 3.2 -> 4.0 m (size 4.0x), range 80..160 -> 70..120 m, no flower surface (a far flower is a grass clump of its colour: 3 surfaces instead of 4), one card per far clump (`GrassMesh.clump(.., cards)`, `FAR_CARDS`; a third of the vertices). Result, same session, alternating order: far band off 17.49 / 17.36 ms, on 17.56-17.76 / 17.45 ms, i.e. the far band now costs ~0.1-0.25 ms (within noise; the single card changed nothing measurable, so vertex count is no longer the cost). The 17.4 ms of the view itself is the pre-existing 223g/223k close-shore cost (HEAD 17.07 in the coordinator's run): 224 does not push it further than ~0.2 ms, but it does not bring it below 16.6 either. Profiling at this view is unreliable: with ALL GPU grass switched off the frame got slower (20.5 ms), as the coordinator saw with perf.sh (GPU clock / pacing, not load). Not done: LOD0 range of alder / willow in the belt, reed card cost, shore_sample cost (not 224's files). Default / mid were not re-measured after these changes (default 9.16, mid 14.20 ms with the first far band, which cost more).

**Close-shore budget fix (ef-verify, GPU ms from the `Render:` line, 2 runs each).** The close shore view was 17.4 ms / GPU 17.06 ms with 9.25 M triangles, independent of the far band (off: 17.4; on: 17.5) and of shrub shadows. The cost was the shrub mesh LOD: `shrub_mesh_range_m` 60 -> 40 m (impostors from 40 m; LookPreset.vegetation()) gives 16.27 / 16.48 ms (GPU 15.9-16.1 ms, 8.07 M tris); 30 m would give 15.5 ms (7.05 M tris) if more margin is wanted. With 40 m: default 9.11 / 9.13 ms (GPU 8.7), mid 28.6,1.6,200,1.5 13.14 / 13.18 ms (GPU 12.8; earlier 13.56 without and 14.20 with the first far band), close shore 16.40 ms. test_shrub_field mirrors the new value. Env-variable A/B switches do not reach the Windows Godot (GODOT_WIN_ENV is not enough through screenshot.sh), so the A/B runs were code edits. Reeds and lilies are still visible in the close shot; the alders / willows of the belt are meshes only within 40 m, impostors beyond.
