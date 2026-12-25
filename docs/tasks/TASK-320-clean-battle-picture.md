# TASK-320: Clean battle picture – grid hidden by default, no screen lines over the world, calmer wall and roof colours

- **Status**: idea
- **Layers**: presentation (hex grid, `ScreenDecor`, `data/visuals/building_palette.tres`, building style data)
- **Depends on**: – (soft: TASK-317a)
- **Sections**: GDD "Visual direction"; docs/MANUAL.md "Hex grid"
- **Model**: sonnet
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The battle looks like a landscape instead of a board: quick wins that should cost next to no frame time.

## Context

- Part of our proposal the human accepted on 2026-12-25. Thick light grid lines over the whole landscape, scanlines over the picture and strong orange walls and roofs spoil it the most for the least work.
- Today the grid is on at the start and **G** toggles it; the scanlines and corner darkening are drawn by `src/presentation/ui/screen_decor.gd` over everything.
- The continuous-space series (TASK-208 to 213) removes the hexes later; until then orders are still given on hexes.

## Decisions so far (human, 2026-12-25)

- The grid is hidden by default and appears, faintly, only while an order is being given; G still works.
- Scanlines and corner darkening stay on the HUD panels only (deviation from the HUD mock-up).
- Wall and roof colours get calmer (less orange). Ground and field colours come from the look picked after TASK-317a.

## Open questions (for /refine-task)

1. When exactly does the grid show: a unit is selected, a move is being chosen, or only the hexes in reach? How far from the unit?
2. Does G switch between "automatic" and "always on", or between "automatic" and "never"?
3. The coloured hex outlines of units and objectives: thinner, or ground markers instead?
4. Wall and roof colours: before TASK-317a's result, or together with the picked look, to avoid tuning twice?

## Acceptance criteria (testable)

To be written in /refine-task (incl. the frame suite gate and before / after pairs).

## Player manual

"Hex grid" and the G key.

## Out of scope

- Building shapes and textures, forest, water, units, effects, new HUD layout (TASK-317b).

## Implementation notes

_Idea only._
