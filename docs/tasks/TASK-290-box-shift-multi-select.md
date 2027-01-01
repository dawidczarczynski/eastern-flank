# TASK-290: Drag-box and shift-click multi-select in the battle view

- **Status**: ready
- **Layers**: presentation
- **Depends on**: TASK-289, TASK-210
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Control), "Unit orders" → "Command points per platoon"
- **Model**: sonnet
- **Topic**: Tactical rules
- **Tags**: units, continuous-space

> **Human, 2027-01-01**: choosing by platoon, Shift + click on vehicles and the symbol per platoon (the "decide later" of the markers) move to [TASK-361](TASK-361-battle-ribbon-by-platoon.md). Left here: only the drag box, if it is still wanted after that.

## Goal

The player selects several units at once and gives them one order.

## Acceptance criteria (testable)

- [ ] Drag with the left button (> 6 px) draws a box; on release every own living unit whose ground point projects inside it is selected; shift-click adds / removes one unit; a plain click selects one.
- [ ] Right-click on ground with a selection issues `move_group`, on an enemy `attack_group` (TASK-289); rejections show the existing toast.
- [ ] The selection shows the units' rings and a count; the C2 cost of the next order ("costs 2 C2") when points are limited.
- [ ] View-only: the selection lives in the view, never in the state; tests on the selection helper (box → ids, shift toggle).
- [ ] Look follows the HUD mockups (`docs/design/`); no mockup for the box → `/design-ui` first.
- [ ] This task owns the zoomed-out marker decision (human 2026-12-22: "decide later"): offer the human one marker per platoon vs every unit's marker (`/design-ui` variants), record the answer in GDD "Open questions" → Realistic scale point 7, build only the chosen variant.

## Playtest (for the human)

1. Flag on, Suwałki battle: drag a box over three tanks – all three highlighted; shift-click a fourth – added.
2. Right-click on open ground: they drive there keeping their spacing; right-click an enemy: every one in range fires.

## Player manual

TASK-296 writes: drag-box / shift-click selection, group move and attack.

## Out of scope

- Ctrl groups, platoon hotkeys.

## Implementation notes

_Filled in by the agent when done._
