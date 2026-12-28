# TASK-348: Battle turns: orders first, then everything moves at once and freezes in a still frame

- **Status**: idea
- **Layers**: core + ai + presentation
- **Depends on**: TASK-213 (soft: TASK-007, TASK-090)
- **Sections**: ADR 0029 (decision 6); GDD "Gameplay loop", "Unit orders"; VISION (WeGo is outside the MVP)
- **Model**: opus
- **Topic**: Tactical rules
- **Tags**: tactical-rules

## Goal

A battle turn looks like a film scene: the player gives orders to the units, all orders are carried out together at the end of the turn, and then the units freeze in a still frame while the next orders are given.

## Context

The human, 2026-12-28 (translated): "The player first gives orders to the units, and then they are all carried out at the end of the turn, in some sequence or simultaneously, and after the orders are carried out the units 'freeze' in a still frame – I want such a cinematic effect of the action."

Today every command runs at once when it is given, turns alternate, and the view plays events one after another (`EventQueue`). Simultaneous resolution was rejected for the operational layer only (2026-11-01); VISION puts WeGo in the battle after the MVP.

The `continuous-space` work is a usable base: positions in metres, `TacticalMap`, routes, footprints, line of sight, free deployment and the track preview stay. `Movement.execute` already moves in steps (25 m), but takes one unit to the end of its route; it would need one clock for all units.

## Decisions so far

- 2026-12-28: only an idea for now. Nothing in the open `continuous-space` tasks changes because of it.
- Must-keep: orders are given first and carried out together later; the picture freezes afterwards.

## Open questions (for /refine-task)

1. Who acts at once: (A) only the animations overlap and the rules stay, (B) the player's side carries out its plan and then the enemy takes its turn, or (C) both sides plan and act at the same time (WeGo)? Claude's proposal: C.
2. Simultaneous, or a sequence? Claude's proposal: simultaneous, as a sequence gets long with many vehicles.
3. Prototype first? Claude's proposal: one staged scene (a dozen or so vehicles, about 10 s of action, freeze, free camera) without rule changes, to judge the effect before the rules are designed.
4. How long is the action part, and does a unit that is not finished carry on next turn?
5. What does the freeze stop: shells in flight, smoke, explosions, tracks, wind, water? Does time slow down to the freeze? It needs one clock for animations, particles and shaders.
6. Can the camera move during the action, and can the player replay it?
7. What does a unit do when its target dies or leaves, or an enemy appears (for example "move and fire", "stop on contact", "fire at an area")?
8. What becomes of counterattacks, Ambush, Scoot, Smoke, `move_interrupted`, command points and the capture of objectives?
9. How do units moving at the same time pass each other without colliding?
10. How does the AI plan without knowing the player's orders?
11. How are the plan and its execution stored so that replays stay deterministic (orders as commands plus one command that resolves the turn)?
12. Does the frame limit (ADR 0056) hold on the RX 580 with many effects at once?
13. Does auto-resolve need new calibration?
14. How is it split: prototype, rules design, core, AI, view, HUD?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

docs/MANUAL.md: the course of a battle turn and the orders, if it is built.

## Out of scope

- Operational turns: they stay alternating (human, 2026-11-01).

## Implementation notes

_Idea only._
