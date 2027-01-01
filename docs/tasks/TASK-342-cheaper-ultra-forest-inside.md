# TASK-342: Cheaper ULTRA forest seen from inside

- **Status**: done
- **Layers**: presentation
- **Depends on**: – (soft: TASK-317g, TASK-328)
- **Sections**: ARCHITECTURE "Graphics quality"; docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

A battle inside a forest runs clearly above 45 FPS with the full look, in every mood.

## Context

First step of ADR 0056. TASK-317g on the RX 580, ULTRA `in_forest`: 21.9 to 22.2 ms in storm, 22.7 ms in rain (the new minimum allows 22.2), 11.3 million triangles; HIGH draws the same view with 3.5 million in 13.2 ms. The fuller trees of TASK-317c are the first suspect, not yet measured. Near trees cost only 0.2 to 0.7 ms in the four scene views, which are not inside a forest.

TASK-317g recorded no ULTRA rows, and `overview`, `mid` and `start` were 0.52 to 0.54 ms above the recorded ones, so the first ULTRA `--compare` may exit 3 without any new change: measure the parent commit first.

## Decisions so far

- Hard limit: average 22.2 ms or less in every mood; target 16.6 ms (ADR 0056).
- The trees keep their look close up.

## Decisions (2027-01-01, made in the autonomous run)

1. The time goes to shadows: in `in_forest` (22.3 ms) all sun shadows cost 7.8 ms, 4.4 ms of it the full trees' and about 2 ms the impostors'. The full trees in colour cost only about 1.3 ms, so the visible trees stay as they are.
2. Limit for this task: 20.5 ms or less in storm, 21 ms or less in rain.
3. The distances of the tree models stay. Lighter meshes cast the shadows instead.

## Acceptance criteria (testable)

1. ULTRA `in_forest` is at 20.5 ms or less on average in storm and 21 ms or less in rain.
2. A forest seen from above keeps its mean brightness within 1 %; from inside the picture is the same.
3. `tools/perf.sh --suite --quality=ultra --compare` exits 0.
4. Dead leaves on the ground cast no shadow; a tree's shadow mesh is as tall as the tree.

## Player manual

none

## Out of scope

- Far forest crowns from above (TASK-336), new tree models (TASK-340).

## Implementation notes

**Done 2027-01-01.**

- `CompactedScatterLayer` models may name a `shadow_mesh`: a second node draws the same GPU list with it in the shadow passes only, and the model itself casts no shadow.
- `TreeMeshes.shade`, used by `ForestFullTrees` with ULTRA's trees only: near trees (to 50 m) cast with every second leaf card and no dead leaves, trees beyond with every fourth card of the middle-distance mesh. This covers tree lines, town and orchard trees too, which share the lists.
- Card sizes 1.2 and 1.5: at the full leaf area (1.41 and 2.0) the crowns shaded themselves and the forest from above turned 13 % darker. With these factors the mean brightness is 0.1134 before and after from 90 m, 0.1295 and 0.1289 from 170 m. From inside the forest 12 pixels differ.
- Triangles in `in_forest`: 11.4 to 7.1 million.
- Tried and dropped: own rules for the third and fourth shadow cascade (0.1 ms).
- `tools/perf_profile.gd`: "forest full tree shadows" hides the shadow meshes.

ULTRA `in_forest`, average ms:

| Mood | Before | After |
|---|---|---|
| storm (suite) | 22.75 | 20.05 |
| rain (profile) | 22.99 | 20.69 |

Suite: exit 0, no view slower by more than 0.03 ms, `stress` 21.09 to 20.55.
