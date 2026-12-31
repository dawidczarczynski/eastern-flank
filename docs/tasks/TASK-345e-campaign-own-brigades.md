# TASK-345e: Brigade builder (5/6): Campaign starts with the player's own brigades

- **Status**: idea
- **Layers**: core (operational), ai, presentation
- **Depends on**: TASK-345b, TASK-345c, TASK-346g
- **Sections**: GDD "Formations", GDD "Sides", GDD "Operational AI", ARCHITECTURE "Two layers", ARCHITECTURE "Replays and match records"
- **Model**: opus
- **Topic**: Two-layer game

## Goal

Before a campaign the player spends a point pool on several brigades, which replace the fixed order of battle on the staff map.

## Context

Part of the brigade builder: TASK-345a (rules) → 345b (saved templates, ready-made brigades) → 345c (builder screen) → 345d (Skirmish) and 345e (Campaign) → 345f (new brigades during the campaign).

- The campaign is today the operation `suwalki_gap` with a fixed order of battle and start hexes: 6 NATO formations, 7 Russian (`FormationPlacement` in `data/operations/suwalki_gap.tres`).
- Balance of the operation rests on these forces (about 1.07 : 1 strength); allies and outside support join later with their own formations.
- `CampaignRecord` replays the operation from its definition and commands, so the player's brigades must become part of the record.

## Decisions so far

From the human, 2026-12-28:

- One counter = one brigade: the brigade replaces today's battalion-sized formation. The player fills slots with detachments, and the whole brigade fights in one battle. The same template works in both modes.
- The human's idea: "the player builds the brigade from the available unit types and points" and "can save their own templates".
- Mode names: **Campaign** (the operation) and **Skirmish** (single battle).
- Many brigades per campaign.
- Brigades are created before the start from a point pool; creating them during the campaign is a separate, later task (TASK-345f).
- AI opponent: ready-made templates of its faction worth the same points, one drawn from the game seed.

## Open questions (for /refine-task)

1. How large is the pool, and is there a minimum and maximum number of brigades (today 6 v 7)? Is the pool the same for both sides? The staff map allows one formation per hex.
2. Where do the brigades start: the authored start hexes in order, a choice of hexes, or free placement in a zone?
3. Does the player also get a default order of battle for a quick start?
4. Do allies (Lithuania, Belarus) and outside support keep their fixed formations?
5. How are brigades named (real names such as "15th Mechanised Brigade", or typed by the player)?
6. How do the chosen brigades enter the state: part of the operation setup in `CampaignRecord`, or commands before turn 1? What happens to existing saves?
7. Does the operational AI cope with any composition of its own and of the player's brigades (goals, strength estimates)?
8. Balance: how is a campaign with free compositions measured, and how is auto-resolve recalibrated for detachments (moved here from TASK-345a)?
9. UI wording: is "operation" replaced by "campaign" everywhere or only in the menu?
10. Battalion → brigade on the staff map (`echelon`, X symbol; moved here from TASK-345a): do the allies' and support formations change too?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

Campaign chapter: point pool, creating brigades, start; mode renamed.

## Out of scope

- Points and new brigades during the campaign (TASK-345f).
- New operations or theatres.

## Implementation notes

_Idea only._
