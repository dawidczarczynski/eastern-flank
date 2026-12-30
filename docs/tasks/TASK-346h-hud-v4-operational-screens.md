# TASK-346h: HUD v4 (8/8): strikes, politics, battle begins, journal, goals and the end of the campaign

- **Status**: blocked
- **Layers**: presentation
- **Depends on**: TASK-346g, TASK-346c, TASK-346e
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; docs/design/hud_v4/hud_and_map.html (Strikes, Politics, Battle begins), screens.html (Journal, Goals, End)
- **Model**: opus
- **Topic**: HUD v4

## Goal

The rest of the campaign has the new look and the old styles are gone.

## Context

Last task of the series, so it also removes HUD v3 and what is left of the old staff-map look. The developer switch "HUD v4 map" is already gone and the new look is always on (decided by the human 2026-12-30); the branches `if hud_v4`, the hidden old bars and the tests that set `hud_v4 = false` still have to go.

## Acceptance criteria (testable)

- [ ] Strikes: weapons in the ribbon with number left; range, target, chance and price at the target; a weapon that can not be used says why.
- [ ] Politics: decisions in the ribbon with price and effect, state of the countries on the map.
- [ ] Battle begins: both forces and odds; play it or let it be resolved; several battles wait in a visible queue.
- [ ] Journal (`J`) with filter and jump to the place, goals (`O`) with points, end of the campaign with the score.
- [ ] The new look is the only one: old staff-map branches and hidden bars, `HudShapes`, old palettes, the three old font families and unused widgets removed; `docs/design/hud_v3/` and `operational_map/` marked superseded; ADR 0057 status set to implemented.
- [ ] Every function of the replaced windows is still reachable (list in the notes).
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [ ] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Play a campaign for five turns with a strike, a political decision, a played and a resolved battle.
2. Look for any window left in the old amber style.

## Player manual

Strikes, politics, contact, journal, goals.

## Out of scope

- New rules.

## Implementation notes

_Not started._
