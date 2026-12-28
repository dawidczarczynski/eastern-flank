# TASK-346a: HUD v4 (1/8): colours, font, HUD size and shared parts

- **Status**: ready
- **Layers**: presentation
- **Depends on**: –
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; ARCHITECTURE "Localization"
- **Model**: opus
- **Topic**: HUD v4

## Goal

The parts every new screen is built from exist once, with the accepted colours, font and sizes.

## Context

Series: **346a (foundation)** and 346b (drawings) → 346c (menus) → 346d, 346e, 346f (battle) → 346g, 346h (operational map). Existing screens keep their look until their own task; a screen is moved over whole, never half (ADR 0057). Today: `UiPalette`, `HudShapes`, fonts of ADR 0013.

## Acceptance criteria (testable)

- [ ] The colours of the README's "Key values" live in one class beside `UiPalette`; a test compares every value with the README list.
- [ ] B612 Regular and Bold with `OFL.txt` in `assets/fonts/b612/`; a test finds a glyph for every character of `strings.csv` (en, pl), of the place names of the theatre map and of the symbols the HUD uses, or a named fallback font covers it.
- [ ] Setting "HUD size" 100 / 125 / 150 %, saved with the other settings; it scales the new parts only, never the 3D picture.
- [ ] Shared parts, each with its states (normal, hover, selected, disabled, keyboard focus): main button, plain button, ribbon (88 px) with slots, time line (760 x 64 px), text on the map with outline, value bar, own and enemy unit symbol with strength dots.
- [ ] A devtools page shows all parts in all states; its screenshot is read next to the mock-up.
- [ ] Blur behind the ribbon measured on the RX 580 at 1920x1080 in the heaviest suite view, with and without, ms in the notes. More than 0.3 ms **[ASSUMPTION]** or a regression of the frame suite → no blur, fill at 85 % instead.
- [ ] No existing screen changes its look (screenshots of battle, menu and staff map before and after).

## Playtest (for the human)

1. Main menu → Devtools → HUD v4 parts: compare with `docs/design/hud_v4/hud_and_map.html`.
2. Change the HUD size to 150 %: only the new parts grow.

## Player manual

None until the first screen uses it (346c).

## Out of scope

- Moving any screen (346c to 346h). Unit drawings (346b).

## Implementation notes

_Not started._
