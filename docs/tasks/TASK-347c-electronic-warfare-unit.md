# TASK-347c: Electronic warfare as a unit in battle (jammer)

- **Status**: idea
- **Layers**: core / ai / presentation
- **Depends on**: TASK-208, TASK-345a (soft: TASK-007)
- **Sections**: GDD "Brigades"
- **Model**: opus
- **Topic**: Two-layer game

## Goal

The player weakens the enemy without firing.

## Context

The brigade builder has a third row, Support, with 6 slots (accepted 2026-12-28, `docs/design/hud_v4/brigade-builder.html`, state "With planned units"). It appears only when its first unit is playable. The human: air defence, helicopters and electronic warfare are units the player moves on the battle map. Sample values in the mock-up: Jammer, 1 vehicle, 20 points.

## Open questions (for /refine-task)

1. What does it do: fewer command points, worse hit chance, shorter sight, no fire support?
2. A round area around the unit, or a chosen target? Range in metres?
3. Does it reveal its own position?
4. How does the player see the effect on the map?
5. Real vehicles for both sides?

## Playtest (for the human)

To be written in /refine-task.

## Player manual

New unit class.

## Out of scope

- Electronic warfare on the operational map.

## Implementation notes

_Not started._
