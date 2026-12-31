# TASK-159: Single battle (outside an operation): exit option after the battle ends

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: –
- **Sections**: to be filled when specified
- **Model**: sonnet
- **Topic**: Two-layer game
- **Tags**: playtest-fix

## Goal

After a standalone (non-operation) battle ends, the player can leave: back to the main menu, or start the battle again.

## Notes for the later specification

Source: the human's notes after a full operation playthrough (2026-11-16). Standalone battle result screen has no way out; add return to main menu / restart.

- Find where the result/end-of-battle panel is shown for standalone vs operation battles (grep CODEMAP).
- Bug-like: confirm what is shown today before specifying.
- Acceptance criteria and playtest steps to be written (`/refine-task TASK-159`).

## Player manual

To be decided when specified.

## Out of scope

- To be decided when specified.

## Implementation notes

Done as part of TASK-346f (result screen: Fight again, Change setup, Main menu).
