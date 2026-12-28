# TASK-347a: Air defence as a unit in battle (Poprad and a Russian counterpart)

- **Status**: idea
- **Layers**: core / ai / presentation
- **Depends on**: TASK-208, TASK-345a (soft: TASK-347b)
- **Sections**: GDD "Brigades"
- **Model**: opus
- **Topic**: Two-layer game

## Goal

The player protects the brigade from helicopters and aircraft with units on the map.

## Context

The brigade builder has a third row, Support, with 6 slots (accepted 2026-12-28, `docs/design/hud_v4/brigade-builder.html`, state "With planned units"). It appears only when its first unit is playable. The human: air defence, helicopters and electronic warfare are units the player moves on the battle map. Sample values in the mock-up: Poprad, 2 vehicles, 20 points.

## Open questions (for /refine-task)

1. What does it shoot at before helicopters exist (support aircraft, drones)?
2. Reaction fire in the enemy's turn, or an order?
3. Which Russian unit (Strela-10, Tor, Pantsir)?
4. Relation to the air defence of the operational map (TASK-098a/b)?
5. Can it fire at ground units?

## Playtest (for the human)

To be written in /refine-task.

## Player manual

New unit class.

## Out of scope

- Helicopters (347b), jamming (347c).

## Implementation notes

_Not started._
