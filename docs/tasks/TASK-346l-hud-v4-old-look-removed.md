# TASK-346l: HUD v4 (10/10): the old look removed

- **Status**: in progress
- **Layers**: presentation
- **Depends on**: TASK-346k
- **Sections**: ADR 0057; docs/design/hud_v4/README.md
- **Model**: opus
- **Topic**: HUD v4

## Goal

The new look is the only one in the code too.

## Context

Split on 2026-12-31 (autonomous run) so that each part can be playtested alone: **346h** strikes and politics → **346k** battle begins, journal, goals and the end → **346l** the old look removed. The developer switch is gone; the branches `if hud_v4`, the hidden old bars and the tests that set `hud_v4 = false` still have to go.

## Acceptance criteria (testable)

- [ ] Old staff-map branches and hidden bars, `HudShapes`, old palettes, the three old font families and unused widgets are removed.
- [ ] `docs/design/hud_v3/` and `docs/design/operational_map/` are marked superseded; ADR 0057 status is implemented.
- [ ] No window is left in the old amber style, debug panels included.
- [ ] The battle briefing ("BRIEFING / TAKE COMMAND", also shown before a Skirmish) and the black "OBJECTIVE" and unit labels over the battlefield follow HUD v4 (seen in the TASK-345d screenshots).
- [ ] docs/MANUAL.md chapter 12b no longer describes the old operational HUD: Formations ("Formation panel", "Unit info", posture row), "Playing the battle", Orders ("ORDERS LEFT n / N", "ORDERS n / m") and Turns (old turn bar) are checked against the code.
- [ ] Screenshots of the battle, the operational map and its windows before and after are the same, except where an old piece was still visible (named in the notes).

## Playtest (for the human)

1. Click through a campaign and a battle: nothing is missing and no window is in the old amber style.

## Player manual

None.

## Out of scope

- New design.

## Implementation notes

_Not started._
