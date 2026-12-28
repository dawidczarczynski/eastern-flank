# TASK-346f: HUD v4 (6/8): deployment, pause and battle result

- **Status**: blocked
- **Layers**: presentation
- **Depends on**: TASK-346d, TASK-291
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; docs/design/hud_v4/screens.html (Deployment, Pause, Won, Lost, Draw)
- **Model**: sonnet
- **Topic**: HUD v4

## Goal

The battle starts with placing the units and ends with a clear picture of how it went.

## Context

The placement rules come from TASK-210 and TASK-291. The human accepted placing by hand with a "Place for me" button (2026-12-28). The result screen also gives a single battle its way out (TASK-159).

## Acceptance criteria (testable)

- [ ] Deployment: choose a unit in the ribbon, click its place; an invalid place shows its reason at the cursor; "Place for me" fills in the rest with valid places; "Start battle" works only when all are placed.
- [ ] Pause (`Esc`): Resume, Settings, Leave the battle, with a sentence saying what is lost.
- [ ] Result: won, lost or draw with the reason, both sides' units with the lost ones dimmed, strength left, losses per turn; the sums equal `BattleResult` (test).
- [ ] After a campaign battle one button leads back to the map; after a single battle: fight again, change setup, main menu.
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [ ] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Place three units by hand, the rest with "Place for me", start.
2. Finish a single battle and a campaign battle: each offers the right way on.

## Player manual

Deployment, pause, battle result.

## Out of scope

- Skirmish setup (TASK-345d).

## Implementation notes

_Not started._
