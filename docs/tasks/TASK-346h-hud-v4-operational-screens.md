# TASK-346h: HUD v4 (8/10): strikes and politics on the operational map

- **Status**: in progress
- **Layers**: presentation
- **Depends on**: TASK-346g, TASK-346c, TASK-346e
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; docs/design/hud_v4/hud_and_map.html (Strikes, Politics)
- **Model**: opus
- **Topic**: HUD v4

## Goal

Strikes and political decisions are made in the ribbon and on the map, in the new look.

## Context

Split on 2026-12-31 (autonomous run) so that each part can be playtested alone: **346h** strikes and politics → **346k** battle begins, journal, goals and the end → **346l** the old look removed. The new look is always on (human, 2026-12-30).

## Acceptance criteria (testable)

- [ ] Strikes: weapons in the ribbon with number left; range, target, chance and price at the target; a weapon that can not be used says why.
- [ ] The report of a strike is in the new look too.
- [ ] Politics: decisions in the ribbon with price and effect, state of the countries on the map.
- [ ] Every function of the replaced panels is still reachable (list in the notes).
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [ ] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Play a few turns: one strike at an installation, one at a brigade, one political decision.
2. Look at a weapon and a decision you can not use: the reason is clear.

## Player manual

Strikes, politics.

## Out of scope

- New rules. Battle begins, journal, goals, end (TASK-346k). Removing old code that other windows still use (TASK-346l).

## Implementation notes

_Not started._
