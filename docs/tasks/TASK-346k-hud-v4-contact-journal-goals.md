# TASK-346k: HUD v4 (9/10): battle begins, journal, goals and the end of the campaign

- **Status**: blocked
- **Layers**: presentation
- **Depends on**: TASK-346h
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; docs/design/hud_v4/hud_and_map.html (Battle begins), docs/design/hud_v4/screens.html (Journal, Goals, End)
- **Model**: opus
- **Topic**: HUD v4

## Goal

The last windows of the campaign have the new look.

## Context

Split on 2026-12-31 (autonomous run) so that each part can be playtested alone: **346h** strikes and politics → **346k** battle begins, journal, goals and the end → **346l** the old look removed.

## Acceptance criteria (testable)

- [ ] Battle begins: both forces and odds; play it or let it be resolved; several battles wait in a visible queue.
- [ ] The result of a resolved battle is in the new look.
- [ ] Journal (`J`) with filter and jump to the place.
- [ ] Goals (`O`) with points; end of the campaign with the score.
- [ ] Every function of the replaced windows is still reachable (list in the notes).
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [ ] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Play a campaign for five turns with a played and a resolved battle.
2. Open the journal, filter it and jump to a place; open the goals.

## Player manual

Contact, journal, goals, end of the campaign.

## Out of scope

- New rules. Removing the old look (TASK-346l).

## Implementation notes

_Not started._
