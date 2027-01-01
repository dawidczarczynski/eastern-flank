# TASK-328: Frame suite measures what the player sees close up (near layers on)

- **Status**: done
- **Layers**: presentation + tools
- **Depends on**: – (soft: TASK-317g)
- **Sections**: ARCHITECTURE "Graphics quality", "Chunked world"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The frame gate covers the near terrain and the full-detail buildings that play switches on, HIGH holds 60 FPS with them, and HIGH `stress` is at 15.8 ms or less, including its first frame.

**Changed 2026-12-28 (ADR 0056):** ULTRA's look becomes HIGH (TASK-344), so the work that counts is on ULTRA's picture: `stress` there (19.8 ms in storm, 21.5 ms in rain, first frame about 100 ms) and the near layers. The 15.8 ms target was set to make room for TASK-332, 333 and 335, which are withdrawn; /refine-task sets a new one within ADR 0056's limits.

## Context

Found in TASK-317d (2026-12-26). `BattleController.debug_focus_point` never called `MapView.set_camera_distance`, so the `at:` / `view:` stills and every recorded suite row ran with the near layers of the start camera, that is off. Play switches them on below 12 units. Measured with them on: HIGH `stress` 17.73 ms on average (budget 16.6), other HIGH views up to +1.9 ms, and 13 pipelines compiled at the first close view, 3 of them blocking. `SCREENSHOT_NEAR=1` switches them on, default off so that old rows stay comparable.

TASK-317e (2026-12-26) saw the same with the near layers on: 3 blocking compiles each at `in_forest`, `town` and `scene_estate_main` on ULTRA; HIGH has them at `scene_estate_main` too.

TASK-317g (near layers off): HIGH `stress` 16.27 to 16.34 ms of 16.6 ms, and it drops its first frame at 84 to 86 ms. The mood and ground parts proposed for HIGH need at least 0.5 ms freed here.

## Decisions (2027-01-01, made in the autonomous run)

1. The suite has the near layers on for good: a new baseline, recorded for ULTRA and HIGH. `SCREENSHOT_NEAR=0` still measures without them, but `tools/perf.sh` then refuses `--record` and `--compare`.
2. The time at ULTRA `stress` goes to the units (4.8 ms), all shadows (5.2), wrecks and smoke (3.3), HUD (1.3) and unit labels (0.9). The near layers' part was mostly the near terrain: its 4.5 m grid stayed full size far away, and small triangles cost the ground shader extra work per pixel.
3. The late pipelines were those of the full-detail buildings; they are warmed up behind the loading screen.
4. The 15.8 ms target for HIGH is dropped with TASK-332, 333 and 335, and HIGH itself goes with TASK-344. What counts is ULTRA within ADR 0056 (22.2 ms).
5. The first frame of `stress` (88 to 110 ms) comes from the suite building 150 unit models at once, which no battle does. It gets no limit.

## Acceptance criteria (testable)

1. Every suite view is measured with the near layers the player gets at that camera distance, and the view hash says so.
2. No ULTRA view compiles a pipeline after the loading screen.
3. ULTRA `stress` is faster than the 23.26 ms first measured with the near layers on. Reaching 22.2 ms is left to TASK-351.
4. Near ground looks the same: craters and building floors keep their shape, borders between chunks stay closed.

## Player manual

none

## Out of scope

- The forest (TASK-342), water (TASK-334), the field structure (TASK-351) and the PERFORMANCE level (TASK-343).

## Implementation notes

**Done 2027-01-01.**

- Suite: `near_layers` in `tools/perf_views.json`, part of the view hash; `tools/perf_suite.gd` sets it on the battle. `tools/perf_profile.gd` has two new cases, "near terrain" and "near terrain shadows".
- `TerrainNearLods`: every near chunk carries coarser index levels (every 2nd, 4th, 8th vertex), each with its real height error, and Godot picks one by its size on screen. The chunk's border stays full, so neighbours always meet. Chunks with craters or building floors keep the full mesh twice as far (`TerrainNear.DETAIL_LOD_BIAS`): at 4 times `stress` cost 0.2 ms more, at 1 time 0.3 ms less.
- `BuildingField` draws one full-detail building of every material behind the loading screen, so its pipelines exist before the first close view.

ULTRA, average ms, near layers on:

| View | Before | After (recorded) |
|---|---|---|
| mid | 19.41 | 19.22 |
| in_forest | 22.61 | 22.60 |
| crop_field | 18.46 | 17.79 |
| village | 17.34 | 16.79 |
| first_fight | 19.79 | 18.14 |
| stress | 23.26 | 22.44 |
| town | 18.06 | 16.92 |
| scene_lake_main | 22.16 | 21.65 |
| rural_200 | 16.03 | 14.64 |

- Late pipeline compiles on ULTRA: 13 (3 blocking) before, 0 after.
- Over the 22.2 ms limit: `stress` (TASK-351) and `in_forest` (TASK-342).
- HIGH recorded too: `stress` 16.62 ms, all other views under 14 ms. HIGH still compiles 6 to 13 pipelines late in `mid`, `in_forest`, `town`, `scene_estate_main` and `rural_200`; left as it is, because TASK-344 removes that level.
- Before / after pictures differ in 0.15 to 1 % of the pixels, all along shadow edges.
