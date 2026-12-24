# TASK-308: Two Russian battalions with BMP-3 companies in Suwalki Gap

- **Status**: done
- **Layers**: data (`data/operations/suwalki_gap.tres`)
- **Depends on**: TASK-285
- **Sections**: TASK-285 Implementation notes ("How to assign it")
- **Model**: opus
- **Topic**: Vehicle-level units
- **Tags**: vehicle-units

## Goal

Decided by the human on 2026-12-23: two Russian motor rifle battalions of the operation Suwalki Gap, the 4th and the 5th (`ru_mr_4`, `ru_mr_5`), get BMP-3 companies; the other three stay on the BTR-82A.

## Acceptance criteria (testable)

- [x] `ru_mr_4` and `ru_mr_5` carry `toe = &"ru_motor_rifle_bmp_3"`, every other formation keeps its default. Test on the shipped operation.
- [x] With the vehicle-level flag on, a contact battle of `ru_mr_4` or `ru_mr_5` fields BMP-3; with the flag off nothing changes.

## Playtest (for the human)

Flag on: attack the 4th or the 5th Motor Rifle Battalion. Its companies ride BMP-3; those of the 1st, 2nd and 3rd ride BTR-82A.

## Player manual

None while behind the flag (TASK-296).

## Out of scope

- Balance (TASK-295). Campaigns saved with the flag on in which one of the two battalions already fought no longer replay (accepted by the human).

## Implementation notes

`toe = &"ru_motor_rifle_bmp_3"` on the placements of `ru_mr_4` and `ru_mr_5` in `data/operations/suwalki_gap.tres`; no code change.

Two new tests in `tests/unit/test_ifv_bmp_3.gd`, both on the shipped operation: exactly these two formations carry the variant; with the flag on their contact setups expand to `bmp_3` and no `btr_82a` (the 3rd battalion the other way round), with the flag off no setup carries a variant.

`tools/check.sh --full`: 4792 tests; four wall-clock budget tests failed (densest building tile, building mask update, building mass, 32:37 road cut), nothing else. Background load on Windows and a CPU clock at about 76 % slowed the machine at the time; three of the four also failed in a rerun of the timing tests alone. The same tests passed on this tree's parent earlier the same evening, and this task changes no code they run.
