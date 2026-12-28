# TASK-345d: Brigade builder (4/6): Skirmish mode – one own brigade in a single battle

- **Status**: idea
- **Layers**: core (setup), ai, presentation
- **Depends on**: TASK-345b, TASK-345c, TASK-346c, TASK-346f (soft: TASK-159, TASK-290, TASK-292, TASK-295, TASK-296)
- **Sections**: GDD "Vision decisions (2026-10-30)", GDD "Placement and deployment (TASK-254, built in TASK-291)", GDD "Balance of the default battle", ARCHITECTURE "Two layers"
- **Model**: sonnet
- **Topic**: Two-layer game

## Goal

The player starts a single battle with their own brigade against an AI brigade of the same value.

## Context

Part of the brigade builder: TASK-345a (rules) → 345b (templates, balance) → 345c (builder screen) → 345d (Skirmish) and 345e (Campaign) → 345f (new brigades during the campaign).

- Single battles start today from "Start scenario" (scenario list + map preview, TASK-124) with fixed forces built in `Scenario`.
- `BattleObjectives` already supports different missions per battle; TASK-159 (way out after a single battle) belongs to the same flow.

## Decisions so far

From the human, 2026-12-28:

- One counter = one brigade: the brigade replaces today's battalion-sized formation. The player fills slots with detachments, and the whole brigade fights in one battle. The same template works in both modes.
- The human's idea: "the player builds the brigade from the available unit types and points" and "can save their own templates".
- Mode names: **Campaign** (the operation) and **Skirmish** (single battle).
- Exactly one brigade per player in Skirmish – the one that fights.
- The player also sets: side / faction, map, point limit (the same for both sides) and mission type.
- AI opponent: ready-made templates of its faction worth the same points, one drawn from the game seed.
- Setup page accepted 2026-12-28 (`docs/design/hud_v4/screens.html`, Skirmish): side; one of three places; mission attack, defend or meet; 250, 350 or 500 points; enemy brigade "Any" or a chosen ready-made one; own brigade and "Edit brigade" in the ribbon. This answers questions 4 (which missions) and 5 below.
- Deployment by hand with "Place for me" (accepted 2026-12-28), which answers question 8.

## Open questions (for /refine-task)

1. Does Skirmish replace the "Start scenario" list, or do the authored scenarios stay next to it (and as fixed setups for tests and simulation)?
2. Which maps are offered: the committed battle maps only, or any place cut from the theatre map? What about the random generator maps?
3. Which point limits (for example three sizes)? The ready-made brigades of TASK-345b exist only for 350 points, so other limits need more of them. A brigade is at most 60 units (decided 2026-12-28).
4. Which missions in the first version (attack, defence, meeting engagement), with what objectives, turn limits and points for the defender?
5. Does the player see the opponent's brigade before the battle or choose its style?
6. Can both sides be the same faction (mirror)?
7. Command points and fire support in Skirmish: today's scenario values or derived from the brigade?
8. Deployment: automatic as today, or placed by the player?
9. Are the last settings remembered, and does the end screen offer a rematch?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

New chapter: Skirmish (settings, start, end); "Start scenario" renamed.

## Out of scope

- Multiplayer.
- Campaign (TASK-345e).

## Implementation notes

_Idea only._
