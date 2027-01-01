# Visual design reference – game screen

Source: "Ekran Gry" mock-up made in Claude Design (three.js + HTML HUD), extracted from the offline bundle. This is the **target look** of the battle screen. It is a reference, not code to run: port ideas and numbers to Godot, don't copy the web stack.

| Folder / file | Status | Contents |
|---|---|---|
| `hud_v4/` | **current** (whole game, TASK-346a to 346l) | HUD v4 (ADR 0057): blue see-through style for battle, operational map and menus; all HUD work follows it |
| `hud_v3/` | superseded by `hud_v4/` (TASK-346l) | HUD v3 tactical C2 look – spec, tokens, `hud-elementy.html`; supersedes the v1 HUD palette and fonts below |
| `operational_map/` | superseded by `hud_v4/` (TASK-346l) | Style spec and mock-ups of the operational map |
| `units/` | **current** (unit catalog) | Unit catalog: classes, mechanisms, per-unit data and reference images (`tools/unit_catalog.sh`) |
| `v2/` | reference | Second iteration of the battle-screen mock-up: detailed terrain, scatter and unit models (`game_screen.scene.js`, template, `shots/`) |
| `v1/` | legacy | First "Ekran Gry" mock-up: `game_screen.scene.js` (terrain generation, scatter, `makeTank`/`makeInf`/`makeMLRS`, overlays, camera, lighting) and `game_screen.template.html` (old HUD layout). Source of the palette and scene values below; the source code ports cite it |
| `showcase/` | reference | Model detail study (2026-10-21) |
| `crop_plants.html` | **current** (crop plants) | Standing crops near the camera (TASK-217d), variant B accepted 2026-12-04 |
| `look_references.md` | **current** (battle look) | Target look per camera height from the human's reference shots (2026-12-05), TASK-249..253 |
| `proposals/` | proposals | HTML proposals from `/design-ui`, not accepted until the human picks a variant |

UI text in the mock-up is Polish. Per CLAUDE.md, UI strings in code are English; the Polish version comes through Godot translations.

## Key values

**Palette (HUD)**: background `#11130f`, panels `rgba(17,19,15,.84)` with 1px border `rgba(235,232,223,.12)`, text `#ebe8df`, secondary text `#a8a598` / `#d8d5cb`, accent yellow `#e2c069`, HP colours `#b9d38a` (>60%), `#e2c069` (>35%), `#e07c5e`.
**Factions**: player 0 `#5b93d6` (uniform `0x4f5934`), player 1 `#d76a52` (uniform `0x7a7354`).
**Fonts**: IBM Plex Sans Condensed (400–700) for text, IBM Plex Mono (400–600) for numbers/labels – in `docs/design/fonts/ibm_plex/` (OFL).
**HUD v3 (tactical C2 look, superseded by HUD v4)**: superseded the HUD palette and fonts above; spec and reference render in [hud_v3/](hud_v3/README.md), decisions in ADR 0013 (Chakra Petch + JetBrains Mono, now in `fonts/` for the old mock-ups and the web tools only).
**Scene**: sky/fog `#a9b4b2`, fog 38–90, ACES tone mapping, exposure 1.05, hemisphere light `#dde7ee`/`#4b4534` 1.0, sun `#fff0d8` 2.7 from (-18, 26, 14) with soft shadows; camera FOV 34°, distance 7–46, pitch grows with distance.
**Terrain colours**: deep water `#17323b`, shoal `#5d8778`, sand `#c6b78a`, grass `#627c33`/`#87974b`, forest `#2f4a26`/`#3f5a2d`, hills `#837b50`, rock `#756e5e`/`#a29c8f`, snow `#eef0ef`, urban `#86837b`; water plane `#2c5866`, opacity 0.84; grid lines `#0d120c` at opacity 0.2.

**Crop plants (TASK-217d, [crop_plants.html](crop_plants.html), variant B accepted 2026-12-04)**: `true` preset, HIGH only. One **row segment** per cell (cell = row index × 1.5 m along the row): a vertical alpha-tested strip card (fringe of 20–30 stalks with ears / pods, ragged top), a second card slanted 70°, and a thin horizontal canopy card at ear height – 3 quads. Colours = `CropKind.colour` / `harvest_tone` (no new tokens). Heights (m): wheat 0.75–0.95, green cereal 0.45–0.65, rape 1.2–1.6, maize 2.0–2.5 (broad-leaf strip texture), stubble 0.12–0.18 (one short card); ±10 % per segment. Rows centred, jitter ≤ 15 % of spacing. Tramlines: pair of empty 0.45 m tracks 1.8 m apart every `tramline_m` (data per kind; 18 m cereals / rape, 0 = none). No plants on headland, balks, paths, roads or within 1 m of the parcel border. Full density to 25 m, thinned by hash to 0 at 40 m.

**Operational (staff) map**: style spec and mock-ups (Claude Design, 2026-11-07; superseded by HUD v4) in [operational_map/](operational_map/README.md).
