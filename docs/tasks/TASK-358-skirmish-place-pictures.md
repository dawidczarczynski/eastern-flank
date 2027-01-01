# TASK-358: Skirmish: ready pictures in the list of places

- **Status**: to playtest
- **Layers**: presentation (menu), tools
- **Depends on**: TASK-356
- **Sections**: docs/design/hud_v4/skirmish-setup.html
- **Model**: opus
- **Topic**: HUD
- **Tags**: hud, menu, loading

## Goal

Human, 2027-01-01: the small pictures in the list of places appear very slowly; make them static images.

## Acceptance criteria

- [x] The pictures are there as soon as the page opens; nothing is read from the tactical layer for them.
- [x] They look like before (the land in the minimap's colours, roads and rivers).
- [x] A tool draws them again; a test fails when a place has none.

## Playtest (for the human)

1. Main menu, Skirmish: the three pictures are there at once.
2. Choose each place: its picture matches the large map.

## Player manual

None.

## Out of scope

- The large map of the chosen place is still read on a worker thread the first time.

## Implementation notes

- Before: each card read its place from the tactical layer, one after the other (1.0 + 0.6 + 1.0 s headless on the development PC), and the large map waited in the same queue.
- Now `tools/skirmish_places.sh` writes `assets/ui/skirmish_places/<id>.webp` (224 x 146). Run it again after a new import of the map.
- No frame suite: menu only.
- `tools/check.sh`: 2 of 5475 tests failed, both wall-clock budgets of `test_building_field.gd`, which this task does not touch. Run alone, the 10 km jump passed and `test_plan_jobs_of_the_densest_tile_stay_within_50_ms` still failed (59.8 ms). Not compared with the parent commit.
