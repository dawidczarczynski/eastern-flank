# TASK-346l: HUD v4 (10/10): the old look removed

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-346k
- **Sections**: ADR 0057; docs/design/hud_v4/README.md
- **Model**: opus
- **Topic**: HUD v4

## Goal

The new look is the only one in the code too.

## Context

Split on 2026-12-31 (autonomous run) so that each part can be playtested alone: **346h** strikes and politics → **346k** battle begins, journal, goals and the end → **346l** the old look removed. The developer switch is gone; the branches `if hud_v4`, the hidden old bars and the tests that set `hud_v4 = false` still have to go.

## Acceptance criteria (testable)

- [x] Old staff-map branches and hidden bars, `HudShapes`, old palettes, the three old font families and unused widgets are removed.
- [x] `docs/design/hud_v3/` and `docs/design/operational_map/` are marked superseded; ADR 0057 status is implemented.
- [x] No window is left in the old amber style, debug panels included.
- [x] The battle briefing ("BRIEFING / TAKE COMMAND", also shown before a Skirmish) and the black "OBJECTIVE" and unit labels over the battlefield follow HUD v4 (seen in the TASK-345d screenshots).
- [x] docs/MANUAL.md chapter 12b no longer describes the old operational HUD: Formations ("Formation panel", "Unit info", posture row), "Playing the battle", Orders ("ORDERS LEFT n / N", "ORDERS n / m") and Turns (old turn bar) are checked against the code.
- [x] Screenshots of the battle, the operational map and its windows before and after are the same, except where an old piece was still visible (named in the notes).

## Playtest (for the human)

1. Click through a campaign and a battle: nothing is missing and no window is in the old amber style.

## Player manual

None.

## Out of scope

- New design.

## Implementation notes

**Removed.** All `hud_v4` branches of the staff map and its hidden old pieces (turn bar, escalation chip, hex card, unit strip, formation panel, posture strip, menu button, turn banner, ring detail card, counters with stacks), the old battle parts (`ActionBar`, `EndTurnButton`, `KeyCap`, `ActionTooltip`, `ActionIcons`, `SideFlag`), the old primitives (`HudShapes`, `ChamferBox`, `HexBadge`, `HatchBar`, `RadialRing`, `MenuStyle`, `Bracketed`), `UiPalette`, `staff_map_palette_v4.tres` (its values are now the defaults of `StaffMapPalette`) and 186 rows of `strings.csv`.

**Where the functions went.**

| Old | Now |
|---|---|
| Turn bar, turn banner | time line, coloured screen edges and words (`HudMoveNotice`) |
| End turn, orders left | ribbon: "End turn", "n of m can act" |
| Escalation chip | level at the end of the time line |
| Hex card | line above the ribbon |
| Unit strip, posture strip, formation panel | ribbon (units, March / Attack / Defend, arrival, Cancel order) and the facts at the top left |
| Ring detail card | words beside the order arc |
| Counter, stacks | `StaffMapSymbol`; close symbols lean apart |
| Class glyphs of `HudShapes` | `HudClassGlyph` |
| Side colours and names of `UiPalette` / `SideFlag` | `FactionLook`, `HudColors` |
| `FramedPanel` | `HudPanel` |
| Black plates of map notes | `StaffMapNote` |
| Hex text of the turn report | `StaffMapPlaceName.hex_text` |

**Restyled** (the player or a developer still uses them): battle briefing, goal names and unit labels over the battlefield, toast, support ghosts, the notes for a closed country, border incidents and a second order to one place, arena panel, load log, FPS counter, developer tools page, contact map debug panel.

**Briefing.** No mock-up shows it, so it is a centred `HudPanel` on a dimmed battle, like the border question in `map_windows.html`, with everything it showed before. **Unit labels** follow `hud_and_map.html`: symbol on a stem, five dots, the name beside enemies and beside the selected or hovered own unit. **Goals** are "Goal n" in the holder's colour without a plate; unit symbols move up to keep the name readable (`ObjectiveMarkers.tag_rects`).

**Fonts.** Chakra Petch, IBM Plex and JetBrains Mono left the game. The old mock-ups and the web tools still load them, so they moved to `docs/design/fonts/`. They were never in `credits.json`.

**Differences before / after** (1440x900, pixel comparison of every state): only the restyled pieces above, plus: the fire card may take another free place because labels have another shape; a route into a closed country has the same dashes as every order (it was dashed twice); Cyrillic place names use the HUD font.

**Tests removed with their code**: test_hud_controls, test_hud_shapes, test_radial_ring_geometry, test_staff_map_unit_card_model, test_staff_map_unit_strip, and the flag widget tests (the rest of test_side_flag is test_side_definition). Rules that still hold were moved to the new code.

**Left.** `.claude/skills/design-ui/SKILL.md` and docs/GDD.md still name old classes and files; the manual changes are in the hand-over report. Markers that change with distance are TASK-327.

**Checks.** `tools/check.sh`: 5442 tests, 2 failed, both wall-clock budgets in untouched code (test_operational_map_layers load + decode, test_road_elevation_timing 32_37 cut); each passes when run alone. Lint clean. HUD only, so no frame suite. README screenshots refreshed.

**After the review** (`tools/check.sh` passed whole, 0 failed)**.** The overlap layout no longer counts the name of an own unit: it comes and goes with the cursor, and a marker that made room for it jumped from under the cursor (`UnitLabel.layout_rect_at`). The name is redrawn when it changes sides at the screen edge. The price of re-aiming ("Free", "Costs 1 order") has its Polish rows. Known: with an order already given, keys 1-3 arm the next click but the ribbon goes on lighting the order's own posture; the class word of the old hover card ("Tank") is shown nowhere (the sign in the symbol shows the class), the human decides whether it comes back.
