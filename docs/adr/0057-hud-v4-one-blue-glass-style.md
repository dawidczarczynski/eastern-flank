# ADR 0057: HUD v4 – one blue, see-through style for the whole game, three fixed places instead of panels

- **Status**: accepted (2026-12-28, decided by the human); **implemented** by TASK-346a to 346l (2027-01-01)
- **Date**: 2026-12-28
- **Task**: grew out of TASK-345c (brigade builder). Supersedes the look decided in ADR 0013 (HUD v3) and the staff-map mock-ups in `docs/design/operational_map/`, screen by screen, as each screen is rebuilt.

## Context

The battle HUD (HUD v3: amber lines, chamfered frames, Chakra Petch) and the staff map have their own looks, and both put information into framed panels around the picture. While the brigade builder was being designed the human rejected renders in tiles and large, spread-out layouts, and asked for a new style for the whole game: like the HUD of a modern military system, blue, see-through, modern and compact, with technical drawings.

A look at other games of the kind (WARNO, Broken Arrow, Regiments, Phantom Brigade, Sea Power, Unity of Command 2), based on screenshots, showed what works: translucent blue over a dimmed map, data without frames, strength as dots, the forecast shown at the target, and interface scaling for 4K.

The human saw the battle and the operational map in the new style and accepted the direction and the minimap.

## Decision

1. **One style for every screen**: battle, operational map, menus, brigade builder. The reference is `docs/design/hud_v4/` (README for values, `hud_and_map.html` for the look).
2. **Three fixed places instead of panels.** Time and events run along the top. What you command is in an 88 px ribbon at the bottom, and its contents change with the mode. Everything else is drawn on the map, next to the thing it is about. A new feature first looks for its place among these three; a framed window needs a reason.
3. **NATO is always blue, Russia always red, amber is time and warnings.** The colours never swap with the side the player leads. Own and enemy are told apart by shape: own rectangle, enemy diamond. The interface itself (text, buttons, ribbon) stays blue for both sides.
4. **Units are technical drawings** made from the game's own 3D models, not photos or shaded renders.
5. **Compact**: controls 20 to 28 px high, text 11 to 14 px, headings up to 26 px at 100 %. A HUD size setting (100, 125, 150 %) serves large screens.
6. **Font B612** (SIL OFL, drawn for Airbus cockpits) replaces Chakra Petch, JetBrains Mono and IBM Plex in the interface.
7. **No hexes in the battle interface** (ADR 0029): smooth reach, tracks, distances in metres, round areas. The operational map does not show its hexes either.
8. **The minimap is a rectangle with the real terrain**, framed on the units; `M` shows the whole battle map. The zoom strip is dropped.

## Rejected

- **Restyle only the brigade builder**: a third look next to the two existing ones.
- **Recolour HUD v3**: the frames and panels stay, and they are what makes the screen heavy.
- **Round minimap with a compass ring** (first version of this design): it wasted space and units ran into each other.

## Consequences

- (+) One set of tokens, one font and one set of parts for the whole game; the bottom ribbon and the time line are shared by the battle and the operational map.
- (-) Nearly every widget in `src/presentation/ui/` and the staff-map windows get rebuilt. Until that is finished two looks exist side by side. A screen is moved over whole, never half.
- (-) Blur behind the ribbon is not measured. It must be measured on the RX 580 before it is used, within the frame limits of ADR 0056; the fallback is a more opaque fill without blur.
- The battle screens build on free positions, so they wait for TASK-208 and give TASK-210 and TASK-211 their look.
- B612 has to be checked for every Polish, Lithuanian and symbol glyph the game uses (as ADR 0013 did for its fonts), and the drawings need a repeatable tool, because every new unit needs one.
- The same day the human also accepted the remaining screens (`screens.html`), the brigade builder (`brigade-builder.html`), the splash screen (`splash.html`) and the lighter logo `assets/branding/logo_hud.png`; the splash screen is already in the game. The main menu has a moving map behind it (`main_menu.html`, TASK-346i); flights over the battlefield as a film were shown and not chosen.

## Addendum 2026-12-29 (TASK-346a): B612 has no Polish letters

The check asked for above found that B612 1.008 covers Western Latin only: no Polish or Lithuanian letters except ó and š, no Cyrillic, no ■ ▲ ◆ ✕. The mock-up hid it, because the browser filled the gaps from another font.

- The missing Latin letters are put together from B612's own base letters and accents, the symbols are drawn as plain shapes: `tools/build_hud_font.py` (repeatable, reads the originals in `docs/design/hud_v4/assets/`, writes `assets/fonts/b612/`). The OFL allows it; the family is renamed "B612 Eastern Flank", because B612 is a trademark. They kern like their base letters.
- Cyrillic names come from the fallback font Fira Sans (OFL, `assets/fonts/fira_sans/`). These are whole words, so the two fonts never mix inside a word.
- Rejected: a fallback font for the Polish letters too (two fonts inside nearly every Polish word), and another HUD font (B612 is part of the accepted look).
