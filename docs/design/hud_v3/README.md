# Handoff: Tactical HUD — Eastern Flank

> **Superseded by [HUD v4](../hud_v4/README.md)** (ADR 0057). Nothing of this look is left in the game (TASK-346l); kept as a record only. Its fonts are in `../fonts/`.

## Overview
HUD for a turn-based hex strategy game (3D map rendered separately). Military C2 / fire-control aesthetic: chamfered panels, thin amber frames, angled header tabs, hatched stripes, monospace data. Covers: turn bar, unit card, terrain card, radial orders menu, end-turn module, key hints, targeting bar, toast, turn banner, loading screen.

## About the Design Files
`hud-elementy.html` is a **design reference built in HTML** (self-contained, open in a browser) — not production code. Recreate these components in the target codebase's environment (React/Vue/game-engine UI etc.) using its patterns. All visuals are CSS (clip-path, gradients) + inline SVG — no bitmap assets except the unit portrait (supplied by the game).

## Fidelity
**High-fidelity.** Colors, type, spacing and shapes are final. Reproduce pixel-accurately.

## Design Tokens
Colors
- `--bg-app` #0a0c09
- `--panel` rgba(8,11,8,.86) (popups/cards: rgba(8,11,8,.93)); backdrop-filter: blur(10px)
- `--line` rgba(232,176,74,.34) — all 1px frames, dividers, tick marks
- `--amber` #e8b04a — system accent (tabs, brackets, keycaps, bullets)
- `--text` #dfe5d6 · `--muted` #8d9585 · `--desc` #b7bfae
- Faction A (Sojusz Północny) #5b93d6, badge text #0f1a26
- Faction B (Pakt Wschodni) #d76a52, badge text #2a110b
- Ink on colored fills #0a0c09
- HP good #b9d38a · mid #e2c069 · low #e07c5e · empty rgba(233,231,223,.12)
- Disabled / error #e07c5e · note bg rgba(232,176,74,.1), note text #f0c66e

Type (Google Fonts)
- Display: **Chakra Petch** 600/700, uppercase, letter-spacing .03–.14em
  - Panel title 20–21px/1.1 · faction name 15px/1 ls .06em · button 15px 700 ls .14em · banner 40px 700 ls .1em
- Data: **JetBrains Mono** 400–700
  - Body data 11–11.5px · labels 9.5–10.5px ls .1–.3em uppercase · turn number 32px 700
- Description body: Chakra Petch 400 12px/1.45

Shapes
- Chamfer clip-path (c = 8–16px), e.g. top-right + bottom-left:
  `polygon(0 0, calc(100% - 12px) 0, 100% 12px, 100% 100%, 12px 100%, 0 calc(100% - 12px))`
- **Framed panel = 2 nested elements**: outer `padding:1px; background:var(--line); clip-path:X` → inner `background:var(--panel); clip-path:X`. (CSS borders get cut by clip-path.)
- Header tab: `padding:4px 18px 4px 10px; clip-path: polygon(0 0, calc(100% - 10px) 0, 100% 100%, 0 100%)`, fill = amber or faction color, text #0a0c09 mono 10.5px 600 ls .12em.
- Hatch thin: `repeating-linear-gradient(135deg, C 0 2px, transparent 2px 6px)`; hatch wide (active bars): `… C 0 6px, transparent 6px 9px)`.
- Hex badge: `clip-path: polygon(25% 0,75% 0,100% 50%,75% 100%,25% 100%,0 50%)`, 40×36.
- Corner bracket: 9×9, 2px amber border on two sides, offset −1px.
- Brackets for tags: `[` `]` in amber around mono text.
- No border-radius anywhere (except crosshair circle).

## Components

### 01 Turn bar (top center, top:0)
Trapezoid hanging from top edge: `clip-path: polygon(0 0,100% 0,calc(100% - 26px) 100%,26px 100%)`, framed (outer padding `0 1px 1px`). Inner padding 12px 44px, gap 18px.
- Faction block 236px: hex badge + name + meta (`AKTYWNA|OCZEKUJE · N JEDN.`). Beneath: 4px wide-hatch bar in faction color when active, transparent otherwise. Inactive block opacity .6 (transition .3s).
- Center: `TURA` (9.5px ls .3em muted), number `03` (32px mono 700), `▸ FACTION NAME` in active color 9.5px. 1px line dividers left/right, padding 0 18px.
- Under the bar: 300×10 tick ruler (61 ticks every 5px; heights 8/5/3 for every 10th/5th/other), stroke `--line`.

### 02 Unit card (hover popup, 320px)
Position: cursor x+24 (flip to x−344 if overflows), y clamped to [110, H−620]. `pointer-events:none`. Frame chamfer 16 (tr bl).
1. Tab row: type label tab (faction color) + faction name right (faction color, 10px mono, padding-right 20px).
2. Name 21px Chakra uppercase; designation 11px mono muted. Padding 9/12/8.
3. Portrait 296×160 (margin 0 12px, bg #1b1f1a): scanlines `repeating-linear-gradient(rgba(0,0,0,0) 0 2px, rgba(0,0,0,.12) 2px 3px)`; centered crosshair (46px circle 1px rgba(232,176,74,.55) + 68px cross lines .4); 4 corner brackets; rank chip bottom-left (3 diamond pips 6px rotated 45°, gold #e2c069 / rgba(233,231,223,.18)).
4. HP: label `SIŁA` + `8/10`; segmented bar, one segment per HP, 8px tall, gap 2px, each skewed `clip-path: polygon(3px 0,100% 0,calc(100% - 3px) 100%,0 100%)`.
5. Stats grid 2 cols gap 8×14: label muted / value 600, bar 4px (track rgba(141,149,133,.15), fill --text) with tick overlay `repeating-linear-gradient(90deg, transparent 0 9px, rgba(8,11,8,.95) 9px 10px)`.
6. Tags in brackets (10.5px mono, gap 3×8). Active effects (Okopana, Zamaskowana…) appended as tags.
7. Optional note: border-left 3px amber, bg amber .1.
8. Status footer: border-top 1px line; 8px hex dot (green ready / grey moved / faction color for enemy) + uppercase status.

### 03 Terrain card (bottom-left, 262px)
Stacked column (gap 10) at left:24 bottom:24: operation label (`■ OP. ŻELAZNY BRZEG` amber 10.5px ls .18em + 150×3 thin hatch) then the card. Frame chamfer 12 (tr bl). Tab `TEREN` + `HEKS 07·04` right. Title 20px; city `◆ Name` amber 12px mono. Rows with dotted leaders (`KOSZT RUCHU`, `MOD. OBRONY`, `WYSOKOŚĆ`). Tags in brackets. Path row (only when hovering a reachable hex): 1px border + text in active faction color, `TRASA · 3 / 5 PR`.

### 04 Radial orders menu (right-click on own unit)
Screen-space overlay centered on the unit's projected position, follows camera each frame. 400×400 SVG, origin center.
- Six trapezoid segments forming a pointy-top hex ring, inner vertex radius 84, outer 160, 3px gaps. Points (clockwise from NE):
  - 1 NE `3,-84 3,-160 137.1,-82.6 71.2,-44.6`
  - 2 E `74.2,-39.4 140.1,-77.4 140.1,77.4 74.2,39.4`
  - 3 SE `71.2,44.6 137.1,82.6 3,160 3,84`
  - 4 SW `-3,84 -3,160 -137.1,82.6 -71.2,44.6`
  - 5 W `-74.2,39.4 -140.1,77.4 -140.1,-77.4 -74.2,-39.4`
  - 6 NW `-71.2,-44.6 -137.1,-82.6 -3,-160 -3,-84`
  - Label centers: (52.8,−91.5) (105.7,0) (52.8,91.5) (−52.8,91.5) (−105.7,0) (−52.8,−91.5). Icon 20px above center, 2-line label below (mono 10.5px 600 ls .05em).
- Segment states: normal fill rgba(8,11,8,.88) stroke rgba(232,176,74,.4) ink #dfe5d6 · hover fill+stroke = faction color, ink #0a0c09 · disabled fill rgba(8,11,8,.62) ink rgba(223,229,214,.3), cursor not-allowed · hover-disabled fill rgba(58,26,20,.94) stroke #e07c5e.
- Inner dashed hex (vertex r 75, faction color, dash 6 4). Outer tick ring r 168→172 every 5°, →178 every 30°. Key numbers 1–6 at r 190 (amber mono 10px).
- Drop shadow 0 10px 22px rgba(0,0,0,.5).
- Detail card 272px beside ring (x+206, flips left), shows hovered action: tab `ROZKAZ` (faction color; #e07c5e if disabled) + `[n]`, title, description, `▸` effect list, footer `KOSZT` / cost — or `NIEDOSTĘPNE` / reason in #e07c5e. With no hover: unit summary + "Wybierz rozkaz…".
- Slots: 1 Ruch · 2 Ostrzał na oślep · 3 unit-specific (tank: Zasłona dymna, infantry: Zasadzka, MLRS: Zmiana stanowiska) · 4 Uzupełnienie · 5 Okopanie · 6 Maskowanie. Icons in `icons.svg` (ids move, blind, smoke, ambush, scoot, supply, dig, camo).

### 05 End-turn module (bottom-right, right:24 bottom:24)
- Ready counter (frame chamfer 10 tl): `GOTOWE` + `2 / 3`, one 14×8 block per unit (filled = faction color, empty = 1px inset outline rgba(141,149,133,.45)).
- Button: min-height 52, fill = active faction color, chamfer 14 bottom-right, Chakra 15px 700 ls .14em uppercase `Zakończ turę`, left 10×26 dark hatch, `↵` hint. Hover brightness 1.12, active .9.
- Key hints above (bottom:92): panel rgba(8,11,8,.82) + 1px line border, chamfer 8 tl; keycaps = 1px line border, amber mono 10px.

### 07 Bottom command bar (accepted 2026-11-10, TASK-139; `bottom_bar.html`, variant A)
Replaces the bottom-left stack, the bottom-right end-turn block and the floating action bar. Full width, docked, 76 px high, fill rgba(8,11,8,.93), 1 px `--line` top edge with a 4 px thin hatch above it; zones divided by 1 px `--line` (padding 0 14).
- Left: operation label (110×3 hatch) | terrain strip: tab `HEX 07·04`, title 17 px, city, key/value columns MOVE COST / DEF. MOD / ELEVATION (mono 10), `ROUTE 3/5` chip in the faction colour; empty state `HOVER A HEX`. Staff map: the hex card in the same strip (elevation, road, river, country, stance).
- Left slot height is fixed (accepted 2026-11-13, `bottom_bar_stable_slot.html` variant A): the terrain strip and the unit strip (battle: same widget as the staff map's, tab `UNIT · OWN/HOSTILE`, name ≤ 2 lines, HEALTH / MOVES / STATUS) share one 470×56 px slot, 9 px below the bar's top edge and top-aligned, so the bar stays 76 px and the tab row and the centre zone never move when the hover switches between a hex and a unit. Priority: unit under the cursor > hovered hex > selected unit.
- Centre: icon buttons (38×38, 22 px line icon 1.5 px, 1 px `--line`); hover shows a tooltip (title Chakra 13 + key cap, description Chakra 12 `--desc`, 240 px, chamfer 8 tl/br). Superseded the labelled key-cap buttons of the original proposal (2026-11-10); hover amber .12 fill, on = amber .2 fill + amber label, disabled muted. Battle: GRID G · RESET Home · DESELECT Esc · SAVE F5. Staff map: GRID G · NAMES N · BORDERS B · POLITICS P · FLAT V · NEXT Tab · CANCEL X · REPORT R · SAVE F5. No separate key-hint rows.
- Right (battle): ready counter + End turn exactly as §05. The staff map keeps End turn in its top turn bar.
- Toasts and prompts float 18 px above the bar.

### 06 Notices
- Targeting bar (top:118 center): 16px amber hatch | amber block `OSTRZAŁ NA OŚLEP` | unit · instruction · keycaps. Border 1px rgba(232,176,74,.6).
- Toast (bottom:130 center, auto-hide 2.8s): chamfer 8 tl/br, `>>` in faction color + mono 11.5px message.
- Turn banner (top 36%, 1.5s): full-width horizontal fade band rgba(8,11,8,.88), wide hatch bars 420px above/below, `TURA 03 // RUCH`, faction name 40px in faction color.
- Loading: centered `OPERACJA` amber / `ŻELAZNY BRZEG` 34px / 220×6 hatch / status mono.

### 08 Zoom indicator (accepted 2026-12-13, TASK-267; `zoom_indicator.html`, variant A "altimeter tape")
Display-only (no input), screen-space, `mouse_filter = IGNORE`. Shows the camera distance to its look-at point in metres: `CameraRig.distance() × MapScale.metres_per_unit` (25 m … 6.5 km, `CameraMath.MIN_DISTANCE_M` / `MAX_DISTANCE_M`), on a **logarithmic** tape (one wheel notch = the same shift).
- Placement: left 18 px, vertically centred on the play area above the bottom bar (centre y = (H − 76) / 2).
- `ZOOM` header tab (amber, §Shapes) above a framed panel 58×302 (outer `--line`, inner `--panel` 56×300, chamfer 10 tr+bl).
- Tape: 150 px per decade, the current value at the tape centre. Ticks on the right edge: 12 px at 25 / 50 / 100 / 250 / 500 / 1k / 2.5k / 5k m (labelled: `25`…`500`, `1k`, `2.5k`, `5k`; JetBrains Mono 9.5 `--muted`, right edge 15 px left of the tape edge), 6 px at the other 1–9 × 10ⁿ; stroke amber .5. Outside the range (below the minimum, above the maximum) a thin hatch in `--line`. Top / bottom 40 px fade out. A 9 px hex outline in `--amber` at 250 m (one hex across), at x 5.5.
- Pointer: 1 px amber line across the tape at its centre + 8×12 amber caret just right of the frame pointing in; readout chip 10 px right of the frame, framed chamfer 8 (tr+bl), JetBrains Mono 15 bold `--text` (amber while zooming) + unit 10 px `--muted`: `< 1 km` → `480 m`, otherwise `3.46 km` (2 decimals below 10 km).
- At the limit: amber `MIN` / `MAX` tag (ink text, mono 9.5) in the chip.
- Under the panel: `ALT 1.84 km` (camera height above the look-at point), mono 9.5 `--muted` ls .12em.
- Timing: the tape eases to the new value in 0.12 s; 1.5 s after the last zoom change the whole indicator fades to 55 % opacity in 0.3 s; any zoom change restores 100 % at once.
- **Superseded in placement and orientation by §09 (2026-12-22)**: the tape becomes the horizontal zoom strip of the minimap; the scale maths, ticks, readout format, MIN / MAX and timing above still apply.

### 09 Minimap with zoom strip (accepted 2026-12-22, TASK-280; `battle_minimap.html`, variant B, buttons B1 "end caps")
One framed block in the bottom-right corner: a north-up overview of the whole battle map that navigates the camera, with the zoom tape (§08) docked under it as a horizontal strip.
- Placement: right 18 px, bottom 98 px (18 px above the bottom bar's hatch); never over the End-turn zone or the toast row.
- Header: tab `MAP · ZOOM` (amber, §Shapes) + right meta `N ↑ · 7.5 × 5.2 KM` (map extent, mono 9.5 `--muted`). No buttons in the header.
- Frame: framed panel 306 px wide, chamfer 12 (tr+bl), outer `--line` (hover over the block: amber .7), inner `--panel`, 6 px padding.
- Map rect 292 × 202 (letterboxed to the map's aspect): flat raster baked once at load – open `#627c33` at 70 % darkened 25 % by ink, forest `#2f4a26`, water `#17323b`, built-up `#86837b`, roads `#a29c8f` 1 px, rail dashed `--muted`; no hex grid. Units: own 6×6 squares `--fa`, enemy 7 px diamonds `--fb`, both 1 px ink outline; selected unit = 4 amber corner brackets 12 px. New enemy contact: red ring (r 9, 1.5 px) pulses 3× in 1.5 s.
- Camera footprint: the view frustum cut with the ground, a trapezoid (far edge wide), 1.5 px `--amber`, fill amber .08 (dragging: .22); 3 px amber dot at the camera target; 1 px dashed amber line from the near edge to the camera position. Turns with yaw, scales with distance.
- Map controls (round, 22 px, fill `--panel` .7, 1 px `--line`; hover border `--amber`): top-left north arrow (amber N arrow + `--muted` yaw tick; click = face north), top-right reset `⌂` (= Home).
- Zoom strip under the map, 1 px `--line` above: `−` end cap left, `+` end cap right (27 × 53, the strip's full height, 1 px `--line` divider; 14 px line icons 1.5 px, amber .75, hover `--amber` + cell fill amber .12, pressed .2, disabled `rgba(223,229,214,.3)` at MAX / MIN). Between them a 28 px horizontal log tape (120 px per decade, ticks hanging from the top edge 12 / 6 px, labels under them mono 9.5 `--muted`, hex mark at 250 m, amber caret + 1 px line at the centre, side ends fade 30 px), then a 24 px row: `HEX 07·04` under the cursor left, readout (mono 14 bold, amber while zooming, `MIN` / `MAX` tag as §08) centre, `ALT 1.90` right.
- Tooltips on the buttons: bottom-bar tooltip (title Chakra 13 + key cap, description Chakra 12 `--desc`, 240 px, chamfer 8 tl/br) after 0.4 s – `ZOOM IN [Wheel ↑]`, `ZOOM OUT [Wheel ↓]`, `RESET VIEW [Home]`.
- Input: LMB click on the map → the camera target eases there in 0.25 s (yaw and zoom kept); LMB drag → the footprint follows the cursor live; wheel over the block → zoom by one notch; RMB does nothing; `M`, the header tab hide button or the handle slide the block out to the right (see Slide-out).
- Slide-out (human 2026-12-22, replaces the fold-to-header state): `M` or a click anywhere on the amber `MAP · ZOOM ▸` header tab (an `--ink` triangle 7 × 9 px, 9 px after the label; the tab lightens on hover; tooltip `HIDE MAP [M]`; human 2026-12-22: the separate 18 px `▸` at the row end was too small to find) slides the whole MAP · ZOOM block right, off screen, in 0.2 s (ease out, cubic). What stays is a handle at the right screen edge, centred on the block's height: 22 × 80 px, amber fill (`--amber`, ink text `#0a0c09`, mono 11 600), chamfer 6 on its left corners, 1 px `--line` outline, text `MAP` stacked vertically under a `◂` arrow; hover lightens the amber (like the bottom-bar buttons); tooltip `SHOW MAP [M]`. A click on the handle or `M` slides the block back in (0.2 s). The handle fades in while the block leaves and is the only part that takes the mouse when out (the rest passes through; End turn and the toast row stay free).
- Idle: only the tape strip dims to 55 % (§08 timing); the map never dims.

### Screen-level decoration
Vignette `radial-gradient(ellipse 110% 85% at 50% 50%, transparent 62%, rgba(0,0,0,.42))` + scanlines `repeating-linear-gradient(transparent 0 3px, rgba(0,0,0,.05) 3px 4px)` over the map; 22px corner brackets (1.5px line) at 10px inset in all four screen corners. All overlays pointer-events:none.

## Interactions & State
- Hover unit → unit card; hover hex → terrain card (+ path row if reachable).
- RMB click (no drag) on own unit → radial menu; RMB drag = rotate camera. Keys 1–6 trigger slots; Esc / LMB elsewhere closes. Hovered card popup is hidden while menu open.
- Ostrzał na oślep → targeting mode: highlight hexes in range (tank/inf 1–2, MLRS 3–6) in #e2c069 (fill .16, ring .6); LMB fires, RMB/Esc cancels.
- Order effects stored per unit (`camo, dug, smoke, ambush, scoot, suppressed`); movement clears camo/dug/ambush; smoke/scoot/suppressed clear at owner's next turn.
- State: turn, active faction, per-faction units/ready, hovered unit, hovered hex, menu {unit, actions[], hoveredIndex, screenPos}, target mode, toast, banner.

## Files
- `hud-elementy.html` — all components with sample data (self-contained, offline).
- `icons.svg` — order icons (24×24 stroke).

### 10 Battle deployment (accepted 2026-12-28, TASK-210; `battle_deployment.html`, variant A "pick on the map"; B roster panel and C card strip rejected)
Phase before turn 1: own units already stand on their automatic places; the player may move and turn them inside the own area, then starts the battle. No new panel.
- **Enemy hidden until the start** (human): no enemy models, markers, minimap marks or unit count; they appear on START BATTLE.
- Turn bar centre: `BEFORE TURN 01` (label) over `DEPLOYMENT` (Chakra 21 px 700); own block `DEPLOYING · N UNITS`, enemy block `WAITING` at opacity .6.
- Area: ground decal, outline 2 px faction colour, inner thin hatch 14 px at 35 %, fill 6 %; also outlined on the minimap; fades out in 0.3 s at the start.
- Picking: LMB on an own unit, or Tab for the next one (camera follows). The unit counter by the button (`UNITS 4`, one block per unit) shows the picked unit in amber.
- Ghost: unit model at 55 % opacity at the cursor, footprint ring 2 px solid faction colour with a facing wedge; a faded ring and a dashed line mark the place it came from. LMB places, holding LMB and dragging sets the facing, RMB / Esc puts the unit back.
- Illegal: ring 2 px **dashed** `#e07c5e` with a cross, model tinted the same; LMB only shakes the tag (0.2 s).
- Tag at the cursor (`TargetTag` frame, +22 / +18): `✓ CLEAR` + ground and elevation, or `✕ TOO CLOSE` (metres and the unit's name), `✕ BLOCKED GROUND`, `✕ OUTSIDE THE AREA` (metres from the edge).
- Prompt while a unit is picked: `TargetingBar` at top 118: `DEPLOY` | unit · Click to place, hold and drag to turn · keys.
- `START BATTLE ↵` replaces End turn (same button, no confirmation); the first centre icon returns all units to the automatic places.
