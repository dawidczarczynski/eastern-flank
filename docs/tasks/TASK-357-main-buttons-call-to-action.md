# TASK-357: Main buttons are calls to action

- **Status**: to playtest
- **Layers**: presentation (HUD parts)
- **Depends on**: TASK-356
- **Sections**: docs/design/hud_v4/README.md "Controls"
- **Model**: opus
- **Topic**: HUD
- **Tags**: hud, buttons

## Goal

Human, 2027-01-01: buttons such as "Take command" in the briefing must stand out as the next step; in many places they looked like any other button.

## Acceptance criteria

- [x] Every `HudButton` of kind MAIN is 40 px high with a glow (was 24 px), plain buttons stay 24 px.
- [x] The one goal of a page or window is `large` (56 px): briefing, Continue, start of the campaign, Build brigade, battle begins, battle results, end of the campaign, Skirmish.
- [x] A dimmed main button does not glow.
- [x] The look of cta-button.html, variant B (human, 2027-01-01): lit blue with white words and two arrows that move when pointed at.
- [x] On full-screen windows the main button stands centred, the other buttons in a row under it (human, 2027-01-01).

## Playtest (for the human)

1. Start a Skirmish: Start battle, Take command, End turn and the button of the result screen stand out.
2. Campaign: start page, a strike (Launch), a decision (Confirm), leaving the operation.

## Player manual

None.

## Out of scope

- Red confirmations (delete, leave) keep their size: they are not what the game recommends.

## Implementation notes

- `HudCallBox` (a StyleBox) draws the plate, `HudButton` the arrows. Nothing moves while idle.
- The size is the default of `HudButton.Kind.MAIN`, so new screens get it; `large` is set where the window has one goal. No frame suite: HUD only.
