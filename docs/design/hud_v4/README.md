# HUD v4 – accepted 2026-12-28 (ADR 0057)

The look of the whole game: battle and operational map, blue and see-through, without panels. Open [hud_and_map.html](hud_and_map.html) in a browser; it is clickable. Implementation: TASK-346a to 346l, done for every screen. `hud_v3/` and `operational_map/` are superseded.

| File | Contents |
|---|---|
| `hud_and_map.html` | Battle (orders, fire, enemy turn) and operational map (forces, strikes, politics, battle begins) |
| `installation_markers.html` | Markers of airfields, depots, command posts and air defence on the operational map, all states |
| `living_map.html`, `living_map/` | The land of the operational map (accepted 2026-12-29, ADR 0058): renders of the prototype and the game |
| `common.css`, `common.js` | Shared tokens, drawings, symbols and map code |
| `main_menu.html` | Main menu with the moving map and the start sequence |
| `screens.html` | Main menu (Continue, Campaign, Skirmish, Units, Settings), loading, deployment, pause, battle result, journal, goals, end of the campaign |
| `skirmish-setup.html`, `skirmish_setup/` | Skirmish page: places, settings, both brigades, choice of a brigade (accepted 2027-01-01, variant A; replaces the Skirmish of `screens.html`) |
| `cta-button.html` | The main button (call to action), all states (accepted 2027-01-01, variant B) |
| `brigade-builder.html` | Brigade builder: units on the left, slots in the middle, drawing and values on the right; drag and drop |
| `splash.html` | Source of the splash screen `assets/branding/splash.png` |
| `assets/` | B612 (OFL), unit drawings (`s_*` side view, `p_*` three-quarter), battle frame, operational map, minimap |

The numbers in the mock-up (losses, prices, names, positions) are sample data, not balance.

## Key values

- **Logo**: `assets/branding/logo_hud.png` (stripes in the blue and red of the two sides) on dark backgrounds: menu 195 px wide, loading 300 px, brigade builder 120 px beside Back. Not shown in battle or on the operational map.
- **Splash screen**: logo 900 px wide on the dimmed theatre map, edges fading to `#061320` = `boot_splash/bg_color`; no text, no progress.
- **Main menu**: the theatre map tilted by 50 degrees, drifting slowly to and fro, with brigades, routes and rockets on it; dark towards the left, where the menu stands. Logo 330 px, entries 16 px in rows of 34 px. At the start the logo moves from its place on the splash screen (2.6 s). With a page open: logo 195 px as in `screens.html`.
- **Brigade builder**: unit list 270 px on the left; slots 96 x 72 px, 6 per row; fitting slots lit and the others dimmed while dragging; points line on top shows the cost before the drop.
- **Skirmish page** (accepted 2027-01-01, [skirmish-setup.html](skirmish-setup.html), variant A): two sections filled with PANEL, 12 px apart, padding 16 px, headings 18 px bold. Left the places as cards 90 px high with a picture 112 x 73; right the map, the settings, a card of 128 px for each side's brigade (the enemy's with a red line) and Fight. Choices 28 px high, ice when chosen. Fight is 280 x 56 px, 20 px bold, with a glow. "Change" opens the list of brigades in the place of both sections: rows of 50 px with search, filter and order, and the marked one large on the right.
- **Deployment**: unit chosen in the ribbon, placed with a click, reason at the cursor when the place is not allowed; "Place for me" does the rest.
- **Battle result**: both sides' drawings with the lost units dimmed, losses per turn below.
- **Colours**: ice `#deF1ff` (text, selected), NATO `#8fc8ff`, `#6fb6ff` (bars), soft `#b4d0ea` (labels), line `rgba(160,210,255,.34)`, Russia `#ff8070`, warning and time `#ffc65c` (text on the map `#ffe0a3`), ink `#06213a`.
- **Sides**: NATO is always blue and Russia always red, also when the player leads Russia; own is a rectangle, enemy a diamond. Drawings take the colour of their side. The battle and the operational map are drawn from the NATO side only.
- **Font**: B612 regular and bold, extended with the Polish and Lithuanian letters B612 lacks (`tools/build_hud_font.py`); Cyrillic place names in Fira Sans. Text 11 to 14 px, headings 18 to 26 px. Text on the map has a dark outline (`rgba(4,24,44,.75)`, 2.5 px).
- **Controls**: 20 to 28 px high, radius 2 px. One main button per screen, the call to action (human, 2027-01-01, TASK-357; [cta-button.html](cta-button.html) variant B; the older mock-ups still show it in ice): gradient `#4aa3ff` to `#1c66c4`, white text with two arrows, light edge `rgba(190,225,255,.55)`, blue glow, stronger when pointed at, and the arrows then move 5 px; 40 px high with 15 px bold text in a ribbon, card or question, 56 px with 20 px where it is the one goal of a page or window (briefing, Continue, start of the campaign, battle begins, results). On a full-screen window (battle begins, results, end of the campaign) it stands centred in a row of its own and the other buttons in the row under it (human, 2027-01-01). Dimmed without glow when not allowed. Other buttons: 1 px line, filled `rgba(111,182,255,.3)` when chosen.
- **HUD size**: 100, 125, 150 %.
- **Time line** (top centre, 760 x 64 px): turn or day, coming events in amber; in battle the goals as dots, on the operational map the weather and the level of the war.
- **Ribbon** (bottom, 88 px): gradient `rgba(14,58,106,.42)` to `rgba(8,36,70,.72)`, blur 9 px (to be measured on the RX 580). Unit drawings stand on a 1 px line at 58 px, name and strength dots under it. Vehicles share one scale; infantry is drawn twice as large and centred in its slot. The selected one grows and shows weapons, move and range. End turn is always at the right end. On the operational map the tabs Forces, Strikes, Politics change its contents.
- **Unit symbols**: own rectangle 24 x 16, enemy diamond 28 x 28, on a thin stem, strength as dots; the selected one is ice with ink lines. A small arrow on the ground shows where the unit faces.
- **Land of the operational map** (accepted 2026-12-29, [living_map.html](living_map.html), ADR 0058): a landscape in the evening instead of land coloured by side; perspective camera, 52 degrees at the start. Symbols, badges and windows keep the values below. Enemy names only when pointed at. This replaces the blue and red land of `hud_and_map.html`.
- **Installation markers** (accepted 2026-12-29, [installation_markers.html](installation_markers.html)): a badge lying on its place, no stem; own a circle 21 px, enemy a six-sided frame 21 x 24 px; four dots 17 px below the middle for what still works, the last one amber; destroyed grey with a cross; silenced air defence grey with an amber stroke and the rounds left; strike target with ice corners (amber = at a cost, 40 % opacity = not allowed). Name only when pointed at. Several at one place stand side by side, 30 x 34 px each.
- **Windows, cards and messages of the operational map** (accepted 2026-12-29, [map_windows.html](map_windows.html), variant A): fill `rgba(10,48,90,.86)` (PANEL, as in the pause), radius 3 px, padding 10 / 12 px, no frame. A window (250 to 360 px) opens at 14, 78 px under the buttons, one at a time, with ✕; heading 13 px bold, rows 22 px, label soft, value bold. A card (190 px) stands 22 px beside what is pointed at. A message stands under the time line, 78 px from the top: 2.8 s, 9 s with a button, a refusal in amber words. A question stands in the middle and dims the map 45 %, its main button the call to action. The menu is the pause panel (210 px, rows 28 px). Goal words have no plate. The enemy's move: red edges and red words under the time line for 1.5 s, no banner.
- **Battle, move**: smooth reach area (fill `rgba(70,158,255,.17)`, ice outline), track to any point, parts the enemy sees in red, cost in metres, ground and "seen by" at the cursor, a reason when the point can not be reached. Orders stand in an arc beside the unit, keys 1 to 5.
- **Battle, fire**: light area = what the unit sees, rings every 1 km, hit chance as a ring around the target with the forecast beside it, the point where a forest blocks the line.
- **Enemy turn**: red tone at the edges, what happened is written on the map and in two lines at the bottom left.
- **Minimap**: 272 x 184 px, bottom right above the ribbon, north up, framed on the units and goals. `M` or its corner button shows the whole battle map, 528 px wide, with the names of the goals. Land `#4d7089`, forest `#28495c`, water `#0a2038`, buildings `#8aa3b5`, roads `#e4f1fb`. Own units rectangle 13 x 10, enemy diamond 15 px, dark outline, white ring around the selected one. A click on a unit selects it; a click on the ground moves the camera there (not shown in the mock-up).
