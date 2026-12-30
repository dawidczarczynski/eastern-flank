# TASK-346d: HUD v4 (4/8): battle time line, unit ribbon, minimap and enemy turn

- **Status**: in progress
- **Layers**: presentation
- **Depends on**: TASK-346a, TASK-346b, TASK-210
- **Sections**: ADR 0057; docs/design/hud_v4/README.md ("Time line", "Ribbon", "Enemy turn", "Minimap"); docs/design/hud_v4/hud_and_map.html
- **Model**: opus
- **Topic**: HUD v4

## Goal

The battle is commanded from one ribbon and one time line, and the picture stays free of panels.

## Context

Released together with 346e: the battle switches to the new look in one step, so both are built behind a developer switch. Replaces the turn bar, unit card, terrain card, READY bar and `BattleMinimap` with its zoom strip. TASK-327 asked for a lighter battle HUD: this task covers its panels, markers by distance stay there.

## Acceptance criteria (testable)

- [ ] Ribbon: own units with drawing, name and strength dots; the selected one grows and shows weapons, move and range; units that have acted are dimmed; a click selects and centres the unit. With 60 units they are grouped by platoon and the ribbon still fits 1280 px.
- [ ] End turn is always at the right end; it says how many units can still act.
- [ ] NATO is blue and Russia red also when the player leads Russia; own rectangle, enemy diamond (screenshot from the Russian side).
- [ ] Time line: turn and turn limit, the goals as dots with owner, coming events in amber.
- [ ] Minimap 272 x 184 px from the real land cover, water, roads and buildings of the map, framed on units and goals; `M` or the corner button shows the whole map 528 px wide; a click on a unit selects it, a click on the ground moves the camera; no zoom strip.
- [ ] Enemy turn: red tone at the edges, events written on the map and in at most two lines at the bottom left; hidden enemy units are never revealed by the ribbon, the log or the minimap (test).
- [ ] The ribbon and minimap are redrawn only when their data changes.
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [ ] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Switch the new HUD on, play three turns on `suwalki_battle`.
2. Find a chosen unit from the ribbon and from the minimap.
3. Watch an enemy turn: you can say afterwards what was hit.

## Player manual

Battle screen, minimap, keys (`M`).

## Out of scope

- Orders and fire on the map (346e). Tactical fog rules (TASK-007).

## Implementation notes

_Not started._
