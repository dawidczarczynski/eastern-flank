# TASK-347b: Attack helicopters as a unit in battle (Apache and a Russian counterpart)

- **Status**: idea
- **Layers**: core / ai / presentation
- **Depends on**: TASK-208, TASK-345a (soft: TASK-347a)
- **Sections**: GDD "Brigades"
- **Model**: opus
- **Topic**: Two-layer game

## Goal

The player has a fast tank hunter that is afraid of air defence.

## Context

The brigade builder has a third row, Support, with 6 slots (accepted 2026-12-28, `docs/design/hud_v4/brigade-builder.html`, state "With planned units"). It appears only when its first unit is playable. The human: air defence, helicopters and electronic warfare are units the player moves on the battle map. Sample values in the mock-up: Apache, 2 aircraft, 60 points. Air defence should come first or together, otherwise nothing answers a helicopter.

## Open questions (for /refine-task)

1. Movement over forest, water and buildings: free, with a cost, at what height does it see and get seen?
2. Does it stay on the map or come for some turns (fuel, ammunition)?
3. Which ground units can fire at it?
4. Does it hold goals?
5. Which Russian type (Ka-52, Mi-28)?
6. Model, rotor and shadow: frame cost?

## Playtest (for the human)

To be written in /refine-task.

## Player manual

New unit class.

## Out of scope

- Transport helicopters, aircraft.

## Implementation notes

_Not started._
