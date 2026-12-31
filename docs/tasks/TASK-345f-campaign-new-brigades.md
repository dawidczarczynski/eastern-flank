# TASK-345f: Brigade builder (6/6): new brigades during the campaign

- **Status**: idea
- **Layers**: core (operational), ai, presentation
- **Depends on**: TASK-345e (soft: TASK-105, TASK-096)
- **Sections**: GDD "Operational turns", GDD "Outside support", GDD "Operational AI", ARCHITECTURE "Two layers"
- **Model**: opus
- **Topic**: Two-layer game

## Goal

During the campaign the player earns points and fields new brigades from their templates.

## Context

Part of the brigade builder: TASK-345a (rules) → 345b (saved templates, ready-made brigades) → 345c (builder screen) → 345d (Skirmish) and 345e (Campaign) → 345f (new brigades during the campaign).

- Formations today enter play later only with an allied country (`Reinforcements`, TASK-118) or outside support (TASK-121).
- TASK-105 (replacements and mobilisation: rebuilding strength over time) is a close neighbour and may share the same resource.

## Decisions so far

From the human, 2026-12-28:

- One counter = one brigade: the brigade replaces today's battalion-sized formation. The player fills slots with detachments, and the whole brigade fights in one battle. The same template works in both modes.
- The human's idea: "the player builds the brigade from the available unit types and points" and "can save their own templates".
- Mode names: **Campaign** (the operation) and **Skirmish** (single battle).
- The human wants brigades to be created both before the start and during the campaign; this part comes later as its own task.

## Open questions (for /refine-task)

1. Where do points come from: a fixed income per round, held territory, objectives, escalation level, or decisions?
2. Is it one resource with TASK-105 (repairing a damaged brigade costs the same points as a new one)? Which task goes first?
3. How long does a new brigade take, and where does it appear (rear cities, map edge, intact installations)? What if that hex is taken or lost?
4. Is there a limit on brigades in play, and can a destroyed brigade be rebuilt?
5. Can an existing brigade be changed (detachments swapped) during the campaign?
6. How does the AI spend its points?
7. Does the income prevent a snowball for the side that is winning?
8. Command shape (for example `RaiseBrigadeCommand`), and how it is recorded and replayed?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

Campaign chapter: income, raising new brigades.

## Out of scope

- Replacements for damaged brigades, unless merged with TASK-105 in `/refine-task`.

## Implementation notes

_Idea only._
