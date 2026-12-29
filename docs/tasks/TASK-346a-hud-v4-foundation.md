# TASK-346a: HUD v4 (1/8): colours, font, HUD size and shared parts

- **Status**: to playtest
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

- [x] The colours of the README's "Key values" live in one class beside `UiPalette`; a test compares every value with the README list.
- [x] B612 Regular and Bold with `OFL.txt` in `assets/fonts/b612/`; a test finds a glyph for every character of `strings.csv` (en, pl), of the place names of the theatre map and of the symbols the HUD uses, or a named fallback font covers it.
- [x] Setting "HUD size" 100 / 125 / 150 %, saved with the other settings; it scales the new parts only, never the 3D picture.
- [x] Shared parts, each with its states (normal, hover, selected, disabled, keyboard focus): main button, plain button, ribbon (88 px) with slots, time line (760 x 64 px), text on the map with outline, value bar, own and enemy unit symbol with strength dots.
- [x] A devtools page shows all parts in all states; its screenshot is read next to the mock-up.
- [x] Blur behind the ribbon measured on the RX 580 at 1920x1080 in the heaviest suite view, with and without, ms in the notes. More than 0.3 ms **[ASSUMPTION]** or a regression of the frame suite → no blur, fill at 85 % instead.
- [x] No existing screen changes its look (screenshots of battle, menu and staff map before and after).

## Playtest (for the human)

1. Main menu → Devtools → HUD v4 parts: compare with `docs/design/hud_v4/hud_and_map.html`.
2. Change the HUD size to 150 %: only the new parts grow.

## Player manual

None until the first screen uses it (346c).

## Out of scope

- Moving any screen (346c to 346h). Unit drawings (346b).

## Implementation notes

Done 2026-12-29.

- **Classes** (`src/presentation/ui/`): `HudColors`, `HudFonts`, `HudSize`, `HudPaint`, `HudButton`, `HudMapText`, `HudValueBar`, `HudUnitSymbol`, `HudRibbon`, `HudRibbonSlot`, `HudTimeLine`; devtools page `HudPartsPage` (`scenes/ui/hud_parts.tscn`). Tests: `tests/unit/test_hud_v4_parts.gd`.
- **Font**: B612 has no Polish, Lithuanian or Cyrillic letters (the browser hid this in the mock-up). `tools/build_hud_font.py` adds the Latin letters from B612's own shapes and the symbols; Cyrillic comes from Fira Sans. See the addendum of ADR 0057.
- **HUD size** is stored by `GameSettings` (`graphics/hud_size`). Its only switch is on the devtools page until 346c builds the new Settings screen. Lengths and font sizes are multiplied, so text stays sharp.
- **Blur**, RX 580, 1920x1061, ULTRA, `scene_lake_200` (the heaviest suite view), 8 rounds of 40 frames per variant in one run (`SCREENSHOT_HUD_RIBBON=1`), GPU median: no ribbon 20.147 ms, plain fill 20.248 ms, blur 20.324 ms. Blur over fill **+0.08 ms**, under the 0.3 ms limit: the blur stays (`HudRibbon.BLUR`). The frame suite was not run: nothing in the battle scene uses the parts yet.
- **Existing screens**: menu, staff map and the battle compared pixel by pixel before and after. No visible change in the menu and the staff map; in the battle the HUD is identical, only edges of trees and roads in the 3D picture differ (wind and temporal antialiasing).
- Differences from the mock-up: Godot draws small text a little lighter than Chrome. The ribbon drawings on the devtools page are still the mock-up's pictures, until 346b.
