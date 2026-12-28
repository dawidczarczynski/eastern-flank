# TASK-346b: HUD v4 (2/8): unit drawings made from the game models by a tool

- **Status**: ready
- **Layers**: presentation, tooling
- **Depends on**: –
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; docs/TOOLS.md
- **Model**: sonnet
- **Topic**: HUD v4

## Goal

Every unit has its see-through blue technical drawing, and a new unit gets one with a single command.

## Context

The mock-up's drawings (`docs/design/hud_v4/assets/s_*.webp` side view, `p_*.webp` three-quarter view) were made by hand-run scripts that are not in the repository: render of the model, edge detection, transparent blue fill.

## Acceptance criteria (testable)

- [ ] `tools/unit_drawings.sh [unit id …]` renders both views of each unit from the game's own model into `assets/ui/unit_drawings/`; without arguments all units of Poland, Russia, Lithuania and Belarus.
- [ ] Transparent background; scale is the same for all side views (pixels per metre stored once), so an Abrams next to a Rosomak has its true size.
- [ ] Same model, same picture: a second run changes no file.
- [ ] The red of Russia is made at run time from the same picture (no second set of files); infantry squads get a drawing too.
- [ ] A test fails when a unit in `data/units` has no drawing.
- [ ] The 8 units of the mock-up are read next to the mock-up's drawings; the tool is described in docs/TOOLS.md.

## Playtest (for the human)

1. Look at the contact sheet the tool writes to `.screenshots/`: every unit recognisable, lines not blurred at ribbon size.

## Player manual

None.

## Out of scope

- New or changed 3D models. Units without a model (TASK-347a to 347c).

## Implementation notes

_Not started._
