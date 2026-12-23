# TASK-308: Two Russian battalions with BMP-3 companies in Suwalki Gap

- **Status**: ready
- **Layers**: data (`data/operations/suwalki_gap.tres`)
- **Depends on**: TASK-285
- **Sections**: TASK-285 Implementation notes ("How to assign it")
- **Model**: opus
- **Topic**: Vehicle-level units
- **Tags**: vehicle-units

## Goal

Decided by the human on 2026-12-23: two Russian motor rifle battalions of the operation Suwalki Gap, the 4th and the 5th (`ru_mr_4`, `ru_mr_5`), get BMP-3 companies; the other three stay on the BTR-82A.

## Acceptance criteria (testable)

- [ ] `ru_mr_4` and `ru_mr_5` carry `toe = &"ru_motor_rifle_bmp_3"`, every other formation keeps its default. Test on the shipped operation.
- [ ] With the vehicle-level flag on, a contact battle of `ru_mr_4` or `ru_mr_5` fields BMP-3; with the flag off nothing changes.

## Playtest (for the human)

Flag on: attack the 4th or the 5th Motor Rifle Battalion. Its companies ride BMP-3; those of the 1st, 2nd and 3rd ride BTR-82A.

## Player manual

None while behind the flag (TASK-296).

## Out of scope

- Balance (TASK-295). Campaigns saved with the flag on in which one of the two battalions already fought no longer replay (accepted by the human).

## Implementation notes

_Filled in by the agent when done._
