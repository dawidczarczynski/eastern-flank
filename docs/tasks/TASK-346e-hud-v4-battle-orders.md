# TASK-346e: HUD v4 (5/8): move and fire orders drawn on the map

- **Status**: blocked
- **Layers**: presentation
- **Depends on**: TASK-346d, TASK-211
- **Sections**: ADR 0057; docs/design/hud_v4/README.md ("Battle, move", "Battle, fire"); docs/design/hud_v4/hud_and_map.html (Orders, Fire)
- **Model**: opus
- **Topic**: HUD v4

## Goal

The player sees the result of an order at the target before giving it.

## Context

TASK-210 and TASK-211 build the function (free positions, smooth reach, ranges); this task gives them the accepted look. The frame of the battle HUD (ribbon, time line, minimap, enemy turn) is the only one since TASK-346d, which removed the old bars without a developer switch (decided by the human 2026-12-30); what is left of the old look here are the orders ring, the target ring and tag, the targeting bar and the tag of the planned move.

## Acceptance criteria (testable)

- [ ] Orders stand in an arc beside the selected unit, keys 1 to 5; an order that is not possible is dimmed and says why.
- [ ] Move: reach area, track to the pointed place, parts seen by a known enemy in red; at the cursor the cost in metres, the ground and "seen by"; an unreachable place shows its reason.
- [ ] Fire: area the unit sees, range rings every 1 km, hit chance as a ring around the target with the forecast beside it, the place where a forest blocks the line.
- [ ] All numbers come from the same core functions the commands use (test: forecast shown = forecast of the core for the same state).
- [ ] Nothing on the map covers the selected unit or the target; labels do not overlap each other.
- [ ] The old widgets for orders and fire (orders ring, target ring and tag, targeting bar, tag of the planned move) and their tests are removed.
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [ ] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Order a move around a lake and past an enemy: the red part of the track is where the enemy sees you.
2. Fire at a unit behind a forest: the blocked place is shown.
3. Play one battle to the end without the manual.

## Player manual

Orders, move and fire display, keys.

## Out of scope

- Rules of orders and fire.

## Implementation notes

_Not started._
