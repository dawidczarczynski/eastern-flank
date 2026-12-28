# TASK-328: Frame suite measures what the player sees close up (near layers on), HIGH `stress` to 15.8 ms or less

- **Status**: idea
- **Layers**: presentation + tools
- **Depends on**: – (soft: TASK-317g)
- **Sections**: ARCHITECTURE "Graphics quality", "Chunked world"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The frame gate covers the near terrain and the full-detail buildings that play switches on, HIGH holds 60 FPS with them, and HIGH `stress` is at 15.8 ms or less, including its first frame. This comes before anything from ULTRA goes to HIGH (TASK-332, 333, 335).

## Context

Found in TASK-317d (2026-12-26). `BattleController.debug_focus_point` never called `MapView.set_camera_distance`, so the `at:` / `view:` stills and every recorded suite row ran with the near layers of the start camera, that is off. Play switches them on below 12 units. Measured with them on: HIGH `stress` 17.73 ms on average (budget 16.6), other HIGH views up to +1.9 ms, and 13 pipelines compiled at the first close view, 3 of them blocking. `SCREENSHOT_NEAR=1` switches them on, default off so that old rows stay comparable.

TASK-317e (2026-12-26) saw the same with the near layers on: 3 blocking compiles each at `in_forest`, `town` and `scene_estate_main` on ULTRA; HIGH has them at `scene_estate_main` too.

TASK-317g (near layers off): HIGH `stress` 16.27 to 16.34 ms of 16.6 ms, and it drops its first frame at 84 to 86 ms. The mood and ground parts proposed for HIGH need at least 0.5 ms freed here.

## Decisions so far

- Target: HIGH `stress` 15.8 ms or less on average, including its first frame (about 85 ms today).

## Open questions (for /refine-task)

1. Switch the suite to near layers on for good (new baseline), or record both variants?
2. Where does the time go at `stress`: near terrain, full-detail buildings or the crowd?
3. Which pipelines compile late, and can they be warmed up behind the loading screen?
4. Does the 15.8 ms target hold with the near layers on (17.73 ms measured in TASK-317d) or off (16.3 ms in TASK-317g)?
5. What limit does the first frame get, and what causes it?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- ULTRA (its limits hold with the near layers on, see TASK-317d).

## Implementation notes

_Idea only._
