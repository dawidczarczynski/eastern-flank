# TASK-346k: HUD v4 (9/10): battle begins, journal, goals and the end of the campaign

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-346h
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; docs/design/hud_v4/hud_and_map.html (Battle begins), docs/design/hud_v4/screens.html (Journal, Goals, End)
- **Model**: opus
- **Topic**: HUD v4

## Goal

The last windows of the campaign have the new look.

## Context

Split on 2026-12-31 (autonomous run) so that each part can be playtested alone: **346h** strikes and politics → **346k** battle begins, journal, goals and the end → **346l** the old look removed.

## Acceptance criteria (testable)

- [ ] Battle begins: both forces and odds; play it or let it be resolved; several battles wait in a visible queue.
- [ ] The result of a resolved battle is in the new look.
- [ ] Journal (`J`) with filter and jump to the place.
- [ ] Goals (`O`) with points; end of the campaign with the score.
- [ ] Every function of the replaced windows is still reachable (list in the notes).
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [ ] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Play a campaign for five turns with a played and a resolved battle.
2. Open the journal, filter it and jump to a place; open the goals.

## Player manual

Contact, journal, goals, end of the campaign.

## Out of scope

- New rules. Removing the old look (TASK-346l).

## Implementation notes

**Parts.** `HudScreen` + `HudBackdrop` (`src/presentation/ui/`) are the frame of the three full screens: `StaffMapBattleBegins` (pure model `StaffMapContactModel`), `StaffMapBattleResult` (`StaffMapBattleResultModel`) and `StaffMapEndNotice` (`StaffMapEndModel`). `StaffMapScrollWindow` is the glass window with scrolled lines at the left (journal, goals, support from abroad). `StaffMapWaitingNotice` brings back what was put aside, `StaffMapPlaceRing` marks the place of the chosen journal line or goal. Deleted: `StaffMapContactNotice`, `StaffMapContactQueue`, `StaffMapJournalRing`, `StaffMapRightDock`, `StaffMapRightDockView` and 47 rows of strings.csv nothing uses any more.

### Old functions and where they are now

| Old window | Function | Now |
|---|---|---|
| Contact notice | phrase and place, terrain | title and the line under it |
| | names, side, attacker / defender / holds out | under the drawings and in "You attack." |
| | type symbols of both sides | drawings of the vehicles; own side with losses, enemy one drawing per type without counts |
| | strength %, posture, fire support (and reduced) | the lines of each side (reduced = amber) |
| | strength totals and odds | the bar and the line under it |
| | mission of the attacker | "Your order: …" / "Enemy order: …" |
| | Play battle, `B` | Fight this battle, `B` |
| | Auto-resolve | Resolve now |
| | debug draw (`--debug`) | the same button, `--debug` only |
| | turn number | time line at the top |
| | the map could be looked at beside the notice | Look at the map (`Esc`); "Battle waits: …" with Show (`B`) brings it back |
| Contact queue | Now / Next / Later | the rows under the buttons (4 at most, then "n more") |
| Contact ring on the map | the ring of the active battle | unchanged, seen after Look at the map |
| Result notice | winner, reason, turn | title and the line under it |
| | holds the field, retreats to, blocked, destroyed | under the name of each battalion |
| | strength and readiness before → after, losses | bar and line of each side |
| | company table | the same table under each side |
| | Continue, `Enter`, `Esc` | Back to the map, `Enter`, `Esc` |
| Journal | five filters | the five buttons at the top |
| | turn headings, sticky heading, pages | the same (pages are built while scrolling) |
| | amber bar on unseen lines | the same |
| | click: centre and ring | centre and white ring with a dotted line, while the line stays chosen |
| | opened from a strike report at its line | the same |
| | texts of an empty journal / filter | the same |
| | `J`, `✕`, `Esc`, closes on a selection, `S` or `H`, stays on a map click | the same; also the Journal button |
| Goals | main goal with rule and progress | the first row |
| | side goals, points, holder, who scores it | the other rows |
| | round n of m | the line under the heading |
| | `↑` `↓`, `Enter`, click | the same |
| End, nuclear | fade, pictogram, who, Back to menu | the same in the new frame |
| End, scored | headline, reason, table, rounds | the same, plus battles fought / won and brigades lost |
| | Review map | Look at the map (`Esc`); "The war is over. …" with Show the result (`Enter`) brings it back |
| | Back to menu | Main menu |

### Decisions

- A screen hears no button and no key for the first 500 ms, also when the next waiting battle replaces the last one, so a double click cannot answer it.
- While a screen is up the keys of the map are swallowed; `F5`, the Menu and the time line still work, strike reports wait, `Tab` selects nothing, and a short message stands under the time line, in room the screen leaves free (`HudScreen.top_edge`).
- The retreat after a battle slides once its result is closed; the next battle or the enemy's turn waits for it.
- Wrapped words know their height only at their width. `HudScreen.lay_out` gives the containers their sizes at once before measuring, and the open screen compares its height every frame (`minimum_size_changed` stays silent when the height swings and comes back). `tests/hud_layout_probe.gd` checks this over real frames in a process of its own (`tests/run_probe.gd`).
- Brigades lost at the end count those destroyed in battles and by strikes (the journal keeps the latter within the strike).
- Journal, goals and report share the left place: opening one closes the other.
- Hidden facts: the enemy's count of units is not shown before the battle, only what the old notice had. The goals show only the own points.

### Deviations from the mock-up

- Battle begins: the map behind is blurred, not only darker (labels of the map made the words hard to read). Order, posture, fire support and the odds in numbers are extra: the old notice had them.
- Journal and goals stand in the glass window of the other windows, not on a gradient over the left third.
- The journal headings also give the turn number.
- The result (no mock-up) follows the result screen of the single battle, plus the company table.
- A chosen goal gets the white ring; the old hex outline is gone.
- HUD 150 % at 1280x720: the drawings of the result are smaller and without words; the table has the numbers.

### Known limits

- The branches of the old look (`hud_v4 = false`, used only by tests) are still there; TASK-346l removes them.
- Place names keep the local spelling (Славск), and orders say "to hex <place>": both come from texts that existed before.

Screenshots looked at: 1280x720, 1440x900, 1920x1080 at 100 %, 1280x720 and 1920x1080 at 150 %, English and Polish.
- Final state: `tools/check.sh` 5538 tests, 0 failed (with TASK-161).
