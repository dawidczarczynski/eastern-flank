# TASK-312: Should town scrub, fences and walls affect cover, movement and line of sight?

- **Status**: idea
- **Layers**: core (rules), ai, data
- **Depends on**: – (soft: TASK-274c, TASK-274f)
- **Sections**: GDD "Map", "Combat", "Single-unit rules (TASK-254, proposed 2026-12-22)"
- **Model**: opus

## Goal

Decide whether what the player sees in towns (overgrown wasteland, fences, walls) also matters in play.

## Context

- Human, 2026-12-24: TASK-274c and TASK-274f are look only; rules for scrub, fences and walls are a separate, later idea.
- Rules read the 250 m hex terrain only (ADR 0028); an urban hex already gives +2 defence. Scrub and fences are placed by rules in the view and are not in the game state.

## Open questions (for /refine-task)

1. Is there a need at all, or does the +2 of urban hexes already cover it?
2. At which scale: a bonus per hex, or per vehicle and squad position once units stand freely inside a hex?
3. Scrub: concealment only (harder to spot), or also cover? Does it block line of sight like forest?
4. Walls and concrete fences: cover for infantry? Do they stop wheeled vehicles, and can tracked ones drive through?
5. Light fences (pickets, wire): no effect?
6. Can walls and fences be destroyed, and is that stored in the game state?
7. Where would the rules read them from? Placement must then move from the view to the core or the map data and stay deterministic.
8. How does the player see the effect (terrain panel, overlay)?
9. How do the AI and auto-resolve take it into account?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

"Terrain" section, if any rule is adopted.

## Out of scope

- The look of scrub, fences and walls (TASK-274c, TASK-274f).

## Implementation notes

_Idea only._
