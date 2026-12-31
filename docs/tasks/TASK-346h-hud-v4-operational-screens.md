# TASK-346h: HUD v4 (8/10): strikes and politics on the operational map

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-346g, TASK-346c, TASK-346e
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; docs/design/hud_v4/hud_and_map.html (Strikes, Politics)
- **Model**: opus
- **Topic**: HUD v4

## Goal

Strikes and political decisions are made in the ribbon and on the map, in the new look.

## Context

Split on 2026-12-31 (autonomous run) so that each part can be playtested alone: **346h** strikes and politics → **346k** battle begins, journal, goals and the end → **346l** the old look removed. The new look is always on (human, 2026-12-30).

## Acceptance criteria (testable)

- [ ] Strikes: weapons in the ribbon with number left; range, target, chance and price at the target; a weapon that can not be used says why.
- [ ] The report of a strike is in the new look too.
- [ ] Politics: decisions in the ribbon with price and effect, state of the countries on the map.
- [ ] Every function of the replaced panels is still reachable (list in the notes).
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [ ] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Play a few turns: one strike at an installation, one at a brigade, one political decision.
2. Look at a weapon and a decision you can not use: the reason is clear.

## Player manual

Strikes, politics.

## Out of scope

- New rules. Battle begins, journal, goals, end (TASK-346k). Removing old code that other windows still use (TASK-346l).

## Implementation notes

**What was built** (presentation only, the rules are untouched). The tabs Strikes and Politics fill the ribbon themselves: `StaffMapRibbonPage` with `StaffMapStrikePage` (`StaffMapWeaponSlot`) and `StaffMapPoliticsPage` (`StaffMapDecisionSlot`). On the map: `StaffMapAimBlock` (the words beside a target, model `StaffMapStrikeAim`), target corners, range circle and planned flight in `StaffMapStrikeLayer`, `StaffMapCountryStates` (state of each country). Windows at the left: `StaffMapStrikeReport` (with its one-line form `StaffMapStrikeChip`) and `StaffMapSupportWindow`. Deleted, because nothing uses them any more: `StaffMapStrikePanel`, `StaffMapStrikeRow`, `StaffMapWeaponCard`, `StaffMapOddsRow`, `StaffMapStrikeConfirm`, `StaffMapDecisionsPanel`, `StaffMapDecisionParts`, `StaffMapOverviewColumn`.

### Functions of the old panels and where they are now

| Old function | Now |
|---|---|
| Strike mode: open and close by S, the button, X | S, the tab Strikes; closed by S, Esc, the tab Forces, another tab, a strike that was made |
| Why the mode can not open (not your turn, battle waits, operation over) | same message |
| List of weapons, those with stock first, then by range | ribbon slots, same order |
| Per weapon: name, number left | caption of the slot |
| Range, accuracy | beside the chosen weapon |
| Designation, class, platform, how easy to shoot down, largest salvo, real size | tooltip of the slot |
| Drawing of the weapon | the slot, all weapons at one scale |
| None left: allies only | pale slot, can be chosen; it says what brings more: "4 more come each turn", "Only allies can send more" or "No more will come" |
| Salvo 1 to the largest (slider) | "Fire 3 at once" with − and + |
| Strikes left | before End turn |
| Hint what to do | under the salvo |
| Air defence cover while a weapon is chosen | unchanged |
| Target can be struck / after a raise / not | corners in the side's colour / amber corners / dimmed symbol |
| Pointing at a target: name, reason, chance to be shot down, silent air defence, no cover | the words beside the target |
| Crosshair cursor; message after a click on a target that can not be struck | unchanged |
| Confirm: target, weapon and salvo | rows Target, Weapon, Salvo |
| Confirm: chance, likely hits, integrity or strength after, chance to destroy | large "39 % hit", Likely hits, Condition / Strength, Destroyed |
| Confirm: raise line, incident lines, level after, highest level | Price and the amber lines |
| Confirm (Enter), Cancel (Esc, X) | Launch or "Raise the level and launch" (Enter), Cancel (Esc, a click beside a target); a click on another target aims there |
| Level raised, but the strike failed | same message, the reason in words instead of a code |
| Report: side, weapon and count, target, country, hit / shot down / missed, condition or strength before and after, no damage, destroyed, silenced air defence, who shot down, level and its causes, weapons left, strikes left, which of several | the window "Your strike" / "Enemy strike" |
| Report: turn number | the journal (link in the window) |
| Report after the impact, 9 s / 3.5 s, waits while pointed at, becomes one line; Enter or click = journal, Esc = one line, arrows, X | unchanged |
| Politics: open and close by H, the button, X | H, the tab Politics; closed by H, Esc, the tab Forces, another tab, end of the turn |
| Decisions 1-5, nuclear attack 6 (Russia) | ribbon slots, same keys; Request support is 7 |
| Price, effect, danger | caption, text beside, red Confirm |
| Country choice with its stance (arrows, buttons) | ‹ › beside the decision, left / right; the country is white on the map |
| Why a decision can not be taken | in place of Confirm |
| Take and confirm (Enter) | Confirm; only the highest level and the nuclear attack ask a second time (before, every change of level asked) |
| Result line | message at the top |
| Decisions left, rules text | before End turn, its tooltip |
| Turns until you can escalate again | in the reason of the decision ("…, turns left: 2") |
| Level and its name | the time line (always there), click = Levels |
| Tab Support: supporters, packages (what, where, when, level, conditions, state, reason), stock, requests of the other bloc and free answers | window at the left while Request support is chosen; a click on a package chooses it |
| Tab Ladder: levels, what may be struck, events | window Levels (click on the level) |
| Ladder: raised / taken back per side; strength and readiness of the own army and when it collapses | bottom of the window Levels (nothing about the enemy's army) |
| Tab Overview: stance, open or closed, brigades there, brigades that would come | on the map under each country's name |
| Tab Overview: event log | Journal, filter Politics |
| Country card | unchanged (T or a click on the country) |
| Tab key: next sub-tab | gone, there are no sub-tabs |

### Decisions and assumptions

- Strikes and politics left the right dock, so the map no longer slides for them; the journal keeps the dock until TASK-346k. Only one of the three is open.
- The report has no mock-up: a glass window like Report and Levels. Support has none either: same form.
- Strikes opens with the first usable weapon chosen (mock-up). Politics opens with none, so that Enter can not take a decision by accident.
- The large percentage is the chance that at least one missile of the salvo hits.
- Weapon lengths are true to scale. Wings are pressed together to fit the ribbon and the loitering munition is drawn twice as large, else it would be a dot.
- The range circle is left out when it is wider than the screen.
- The words beside a target stand at the upper right as in the mock-up; if symbols are there, at the nearest free place.

### Differences from the mock-up

- Confirm stands under the effect, not at its right: the country choice needs that line.
- A salvo stepper and the hint were added beside the weapon, Cancel beside Launch, and the lines about the price (function of the old panel).
- Countries show up to two more lines (brigades).
- The map is darkened by one flat layer of the HUD (38 % politics, 14 % strikes); the 3D world is not changed.
- Names of installations are not written beside every target, only of the one pointed at.

### After the review

- Levels window: army strength, readiness and both collapse conditions only for the viewer's side; the open window follows the side, the language and the level.
- Request support: a click on the chosen slot opens the closed window again. Godot sends `toggled(true)` for the pressed button of a group too, so this already worked (checked with real mouse events in a running scene); a test keeps it.
- Dangerous decisions: Confirm and Enter are not heard for 0.5 s after the question appears; the button of the nuclear question reads "Use nuclear weapon".
- No strikes left: the chosen weapon says so in place of the salvo.
- A weapon with none left tells the real rule: resupply at the end of each round (`state.strike_resupply`), a support package still to be had, or nothing.
- The chance of a hit is one function in `StrikeRules` (`missile_hit_probability`, `salvo_hit_probability`), used by `forecast` and the words beside the target.
- Countries and packages wrap round, as before this task.
- The support window scrolls when it would reach the ribbon; messages under the time line move clear of it and of Levels.
- Nuclear attack: the words say what the rule does (nobody wins, a defeat for the side that used it).
- 64 unused rows removed from `strings.csv` (rows that were already unused before this task were left).
- At 1280x720 with HUD size 150 % long texts beside a decision (a package's name and reason) are cut by the ribbon's right end; the support window shows them whole.

### Checks

- `tools/check.sh`: OK, 5467 tests, 0 failed (79 slow ones skipped). After it one more change (another language refreshes the open tab, with a test); rerun only for the affected staff map tests. The rewritten `tests/shard_weights.json` and `tests/slow_tests.txt` were put back, because other tests' rows changed too; the next check drops three rows of renamed tests in `test_staff_map_decisions.gd`.
- Screenshots: 1280x720, 1440x900, 1920x1080 and 1920x1080 at 150 %, English and Polish (1440x900 only English). States: header of `tools/screenshot.gd` (`strike`, `strikehover`, `decisions`, `support`).
- No perf suite and no README shot: only the HUD of the operational map changed.
- Known, not from this task: on a zoomed-in map the air defence layer sometimes prints "Invalid polygon data, triangulation failed" (`staff_map_air_defence_layer.gd`, not touched here).
- On a crowded, fully zoomed-out map the words can stand some way from their target (about 300 px at 1440x900); the white corners and the row Target tell which one it is.
- Final state after the merge with master (345d): `tools/check.sh` 5521 tests, 1 failed (`test_politics_screen` still expected the arrows to stop at the first country; corrected, the file passes). Weapon notes wrap to two lines.
