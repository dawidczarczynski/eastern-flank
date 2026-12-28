# TASK-346g: HUD v4 (7/8): operational map, forces and the turn

- **Status**: blocked
- **Layers**: presentation
- **Depends on**: TASK-346a, TASK-346b
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; docs/design/hud_v4/hud_and_map.html (Forces); GDD "Operational turns"
- **Model**: opus
- **Topic**: HUD v4

## Goal

The operational map uses the same ribbon and time line as the battle.

## Context

Released together with 346h, behind a developer switch. Replaces the turn bar, the formation panel, the bottom strip and the counters of `src/presentation/operational/`. The map's terrain drawing (TASK-126) stays, recoloured. Rules and view models (`StaffMap*Model`) stay.

## Acceptance criteria (testable)

- [ ] Time line: day and hours of the turn, coming events, weather, level of the war.
- [ ] Ribbon tab Forces: own formations with drawing and strength dots, the selected one with its companies and March / Attack / Defend; how many can act; End turn at the right end.
- [ ] Map: own symbols are rectangles, enemy ones diamonds, NATO blue and Russia red whichever side is played (`StaffMapFormations.side_colour`), with strength dots; reach of this turn as a smooth outline, route with arrival times, likely attack with odds; the front line stays readable.
- [ ] Names of places never cover a unit symbol; two formations close together stay separately clickable.
- [ ] Every function of the replaced windows is still reachable; the list of old windows and their new places is in the notes.
- [ ] Panning and zooming the map is not slower than before (measured on the target GPU).
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [ ] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Switch the new look on, give orders to all formations and end three turns.
2. Compare with the old look: nothing you needed is missing.

## Player manual

Operational map chapter.

## Out of scope

- Strikes, politics, contact, journal, goals (346h). Player-built brigades (TASK-345e).

## Implementation notes

_Not started._
