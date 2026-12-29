# TASK-346b: HUD v4 (2/8): unit drawings made from the game models by a tool

- **Status**: done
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

- [x] `tools/unit_drawings.sh [unit id …]` renders both views of each unit from the game's own model into `assets/ui/unit_drawings/`; without arguments all units of Poland, Russia, Lithuania and Belarus.
- [x] Transparent background; scale is the same for all side views (pixels per metre stored once), so an Abrams next to a Rosomak has its true size.
- [x] Same model, same picture: a second run changes no file.
- [x] The red of Russia is made at run time from the same picture (no second set of files); infantry squads get a drawing too.
- [x] A test fails when a unit in `data/units` has no drawing.
- [x] The 8 units of the mock-up are read next to the mock-up's drawings; the tool is described in docs/TOOLS.md.

## Playtest (for the human)

1. Look at the contact sheet the tool writes to `.screenshots/`: every unit recognisable, lines not blurred at ribbon size.

## Player manual

None.

## Out of scope

- New or changed 3D models. Units without a model (TASK-347a to 347c).

## Implementation notes

Done 2026-12-29.

- **Tool**: `tools/unit_drawings.sh` with `tools/unit_drawings.gd`. Three GPU passes per view at 4x size: normal and depth of the visible surface, number of surfaces behind each other (the see-through fill), and a 2D pass that makes lines and fill. All 11 units take about 80 s, 1.7 MB in total. A second run on the same machine gave byte-identical files; another graphics card may round differently.
- **Runtime**: `UnitDrawings` (texture with mipmaps, size in metres at 100 px per metre, red material for Russia); `HudRibbonSlot.for_unit` uses it. The three-quarter views are framed one by one and have no common scale.
- Launchers are drawn raised by at most 40 degrees, as in the mock-up; at its full angle the Uragan would be much taller than the ribbon.
- Playtest 2026-12-29: accepted; infantry was too small at true scale, so in the ribbon it is drawn twice as large and in the middle of its slot (`HudRibbonSlot.SQUAD_ENLARGED`). Vehicles keep their common scale.
- Tests: `tests/unit/test_unit_drawings.gd`.
