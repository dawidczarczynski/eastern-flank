# TASK-228: Measure the map border seam – luminance strip test across the border in screenshots

- **Status**: ready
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

_Filled in by the agent when done._
