# TASK-228: Measure the map border seam – luminance strip test across the border in screenshots

- **Status**: done
- **Layers**: tools (`tools/screenshot.gd`, a projection of the border into screen space), presentation (read only)
- **Depends on**: TASK-204
- **Sections**: TASK-204 acceptance criteria (luminance strip); docs/TOOLS.md (screenshot)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

The "no visible map end" criterion of TASK-204 is checked by a number, not only by eye, so later look changes cannot bring the seam back unnoticed.

## Acceptance criteria (testable)

- [ ] **Verify first (2026-12-22, human):** this task was written before the TASK-275 load series (275a–275q, 275f) and TASK-278 rebuilt the ring, chunk and ground-height paths. Before any change, re-check the problem and its numbers against today's code (re-measure / re-shoot as the criteria below describe) and update this task's Context and numbers; if the problem is gone or changed, stop and report to the human instead of implementing.
- [ ] The screenshot tool can write the border's screen-space polyline (project the playable-rect / hex-border edge with the render camera) next to the PNG.
- [ ] A script compares mean luminance (and mean hue) in 32 px strips on each side of the border over its visible length; reports the worst segment. TASK-204 criterion: mean luminance differs ≤ 10 % at east, south and SE corner views at 5, 12 and 24.
- [ ] Run on the current build; results in the notes; any failing view gets screenshots and a follow-up task (no look fixes in this task).

## Playtest (for the human)

none (tooling)

## Player manual

none

## Out of scope

- Fixing a seam the measurement finds.

## Implementation notes

### Tool
- `SCREENSHOT_BORDER=1` (tools/screenshot.gd `_write_border`, tools/border_seam.gd `boundary_loops` + `project_loops`): next to each PNG a `<name>.border.json` with the outer hex edges of the map (edges of border hexes without a neighbour, chained into closed loops), projected with the render camera onto the drawn ground (`visible_ground_height`), image pixels, `o` = unit pixel direction of the outside.
- `tools/border_seam.sh [--out=DIR] [--views=east_5,...]` renders Suwalki east (52,17,-90) / south (26,35.5,180) / SE corner (52,35.5,-135) at 5 / 12 / 24 in one screenshot run (clouds + wind frozen, ~2.5 min) and measures; `tools/border_seam.sh --measure <png>...` measures existing shots and writes `<png>.overlay.png` (red border, yellow outer strip limit; Read one to check the projection). Logic and tests: `tools/border_seam.gd`, `tests/unit/test_border_seam.gd` (10 tests). Documented in docs/TOOLS.md.
- Measure: 32 px strips each side, per ~160 px window and per view; skipped: strips leaving the picture / reaching HUD bars / minimap, rows above `LookStats.horizon_row`. Luma = Rec. 709 of stored values; diff = |in-out| / max(in,out). PASS = whole-view diff <= 10 %.

### Verify first
The problem was re-checked on today's code: the border exists, the projection matches (overlay of east_12 and east_24 read: the red polyline follows the hex edge of the playable mesh). Nothing had to be re-scoped.

### Results (2026-12-22, Suwalki, HIGH on RX 580, 1280x720, `.screenshots/border_seam/`)
| view | luma in | luma out | diff | hue diff | worst 160 px window | result |
|---|---|---|---|---|---|---|
| east 5 | 0.426 | 0.378 | 11.3 % | 2.5 | 37.2 % | FAIL |
| east 12 | 0.405 | 0.401 | 0.8 % | 7.5 | 26.0 % (57 px) | pass |
| east 24 | 0.529 | 0.533 | 0.8 % | 46.1 | 7.7 % | pass |
| south 5 | 0.441 | 0.486 | 9.3 % | 4.5 | 30.8 % | pass (marginal) |
| south 12 | 0.434 | 0.459 | 5.4 % | 1.1 | 17.8 % | pass |
| south 24 | 0.582 | 0.587 | 0.8 % | 44.7 | 5.9 % | pass |
| corner 5 | 0.600 | 0.567 | 5.5 % | 0.6 | 25.7 % | pass |
| corner 12 | 0.477 | 0.430 | 9.7 % | 8.9 | 24.7 % | pass (marginal) |
| corner 24 | 0.541 | 0.517 | 4.3 % | 3.9 | 17.9 % | pass |

TASK-204 criterion (whole-view strip luminance <= 10 %): **east 5 fails (11.3 %)**; south 5 (9.3 %) and corner 12 (9.7 %) are within 1 point of the limit. Local windows reach 25-37 % at distance 5 / 12 (hex-grid lines, field and forest patches, cloud-free but real contrast differences), so a window is a diagnosis aid, not a gate. The 24 views pass; their hue diff of 45 deg is hazy, near-grey colour where the hue is unstable (saturation weighted, tiny saturation).
Follow-up for the human / coordinator: a task to look at east 5 (the worst window at (189, 327), left part of the east border) – no look fix made here.

### Decisions
- [NIGHT DECISION] The border is the outer edges of the hex grid (`grid.coords()` boundary), not the bounding rectangle: it is what the playable mesh ends at (TASK-204 notes), checked on the overlay.
- [NIGHT DECISION] Pass criterion is the whole-visible-border mean (relative to the brighter side); the per-window worst is reported but not gated, because single 160 px windows have natural contrast (fields, shadows) that would fail any look.
- [NIGHT DECISION] Sky is excluded by rows above `LookStats.horizon_row`, not by per-pixel `sky_like`: the first version skipped the haze beyond the border at distance 24 (view n/a); hazy ground below the horizon row is measured.
- [NIGHT DECISION] The minimap panel rectangle (950,325,330,300 at 1280 wide) and the HUD bars are excluded; hex grid lines are not hidden (they appear on both sides).
- [NIGHT DECISION] Camera distance for the shots uses `SCREENSHOT_MIN_DISTANCE=0.05`-style at: shots with TASK-204's three focus points; no perf suite (tools only, the battle draws nothing new).

[NIGHT DECISION] 2026-12-22 (orchestrator): closed as done (the tool exists and works); the failing east 5 view is TASK-300.
