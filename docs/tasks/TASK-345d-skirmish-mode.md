# TASK-345d: Brigade builder (4/6): Skirmish mode – one own brigade in a single battle

- **Status**: to playtest
- **Layers**: core (setup, victory rule), presentation
- **Depends on**: TASK-345b, TASK-345c, TASK-346c, TASK-346f (soft: TASK-159, TASK-290, TASK-292, TASK-295, TASK-296)
- **Sections**: GDD "Brigades (brigade builder, planned – TASK-345a to 345f)", ARCHITECTURE "Two layers", `docs/design/hud_v4/screens.html` (page Skirmish)
- **Model**: sonnet
- **Topic**: Two-layer game

## Goal

The player fights a single battle with their own brigade against an AI brigade of about the same value, choosing side, place, mission and point limit.

## Context

- Two parts, one agent each: **A. Logic** (`src/core/`, data, tests) first, then **B. View**.
- Reuse `ContactMap` (cut, deployment), `Brigade.battle_companies`, the ready-made brigades and AI draw (345b), the builder screen (345c), hand deployment and the result screen (346f).
- No balance work: no simulations, bands or price tuning (TASK-345g does that).

## Decisions

Human, 2026-12-28: one brigade per player; setup page as in the mock-up; own brigade and "Edit brigade" in the ribbon; deployment by hand with "Place for me".

Human, 2026-12-31:

- Point limits 250 and 350 (no 500: Russia can spend at most 396 points). 8 more ready-made brigades for 250, without balance tuning.
- Skirmish replaces "Start scenario" in the menu; `suwalki_battle` stays for tests, simulation and tools.
- Missions: attack, defend, meet. The defender starts holding the goals; 12 turns. Meet: goals in the middle, nobody's; more goals at the end wins, equal = draw.
- No limit of orders, no off-map fire support; artillery is bought in the brigade.

**[ASSUMPTION]**:

- The two sides are always different factions.
- Attack / defend use the contact-battle rules: the attacker wins at once by holding both goals at the end of its turn; the defender wins by owning both after turn 12; one goal each at the end = draw.
- The attacker moves first; in a meeting engagement the player moves first. No posture or defence bonus for either side.
- Two goals per map.
- The last settings are remembered on this computer.
- A brigade over the limit or with problems cannot fight and says why; a brigade below the limit may fight.
- "Fight again" keeps the setup and the drawn enemy brigade, with a new seed.
- No F5 record in a skirmish, Save button hidden: `MatchRecord` / `Replay` hold only a scenario name, not a `BattleSetup`.

## Acceptance criteria (testable)

### A. Logic

- [ ] A pure `Skirmish` builder turns {side, place, mission, limit, own brigade, enemy brigade, seed} into a `BattleSetup`; places and goal offset are data (`data/battle/skirmish.tres`).
- [ ] The setup has `vehicle_level` = true, `unit_cap` = 60, companies from `Brigade.battle_companies`, turn limit 12 (`data/operational/contact.tres`), and for both sides `command_points` = 0, `fire_support` = 0, `position_bonus` = 0.
- [ ] Places (west / east operational hex, approximate, verify on the map): Szurpiły Lakes (17,31) / (18,31); Augustów Forest (19,39) / (20,39); Kuźnica crossing (19,49) / (20,49). Poland starts west, Russia east.
- [ ] For each place the cut contains the named ground, each side's third is at least 50 % passable, and the hexes are adjusted if not.
- [ ] Two goals (radius 125 m) 1500 m north and south of the cut centre, each on the nearest passable tile, at least 2000 m apart.
- [ ] Attack / defend: the attacker starts in its third of the cut, the defender around the goals (alternating between them, from 760 m outwards); the defender owns both.
- [ ] Attack = the player attacks (player 0), defend = the enemy attacks (player 0) and the player is player 1; missions `attack` / `defend` are set for both.
- [ ] Meet: each side starts in its own third, both goals have owner -1, `attacker` = -1, missions `meet`, the player is player 0.
- [ ] New `VictoryCondition` kind `hold_most` (player -1, both goals): after the last player ends turn 12, the side owning strictly more goals wins; JSON round-trips.
- [ ] `hold_most` cases: owners 2–0 and 1–0 win; 1–1 and 0–0 draw; no win before turn 12 even with 2–0; eliminating the enemy wins at once; a goal stays owned after the unit leaves.
- [ ] `uses_points()` is true for `hold_most`, so the AI goes for the goals: on a small test map an AI unit moves towards a neutral goal.
- [ ] Attack / defend cases: both goals held by the attacker at its turn end = immediate win; 1 each after turn 12 = draw; both still the defender's = defender wins.
- [ ] `Scenario.from_setup` succeeds for all 3 places × 3 missions × 2 sides with the largest ready-made brigades (57 units v 51), every unit placed (slow test is fine).
- [ ] Same choices and seed give equal `BattleSetup.to_dict()` and `GameState.snapshot()`; "Any" with the same seed draws the same brigade.
- [ ] `data/brigades/` gets the 8 ready-made brigades of 250 points from the GDD table: each valid at 250, 220–250 points, at most 60 units.
- [ ] The AI draw and the Enemy list take only ready-made brigades costing `limit - 30` … `limit`: at 350 never a 250 one (extends the 345b rule "valid at budget").
- [ ] A mission is one entry of a list (id, text, how it sets goals, deployment and victory conditions); the page, briefing and remembered settings read the list, so TASK-352 can add missions without changing them.
- [ ] Contact battles are unchanged: the existing `ContactMap` tests pass as they are.

### B. View

- [ ] Menu: the entry "Skirmish" replaces "Start scenario" (Continue, Campaign, Skirmish, Units, Settings, Quit); `MenuScenarioPage` is gone.
- [ ] The page follows the mock-up: Side (Poland, Russia), Place (3), Mission (Attack, Defend, Meet), Points (250, 350), Enemy, one sentence about the mission.
- [ ] The map shows terrain, roads and rivers of the chosen place, both start sides in faction colours and both goals (neutral in Meet); it follows Side, Place and Mission.
- [ ] Ribbon: own brigade (ready-made and saved ones of the side, with points and units), "Edit brigade" and the start button.
- [ ] "Edit brigade" opens the 345c builder on that brigade with the chosen limit as its budget; Back returns here with the saved brigade chosen, or the previous one if nothing was saved.
- [ ] Enemy: "Any" or a ready-made brigade of the other faction at the chosen limit; changing Side or Points sets it back to "Any" when the choice is no longer listed.
- [ ] A brigade with problems disables the start button and shows the reason: "%d points over the limit", "More than 60 units", "The brigade is empty", or "This brigade has units that no longer exist or do not fit" (all other codes).
- [ ] Side, place, mission, points, enemy and own brigade are stored in `user://settings.cfg`; a missing or unknown value falls back to Poland, Szurpiły Lakes, Defend, 350, Any, the side's `balanced` brigade.
- [ ] Start opens the battle with deployment by hand ("Place for me"), the player as player 0 or 1 as set, and the AI playing the other side.
- [ ] The battle shows the mission line and the "Goals" button (O) with briefing as in campaign battles; texts name both goals, and Meet reads "Hold more goals than the enemy when turn 12 ends."
- [ ] Neutral goals are drawn neutral on the ground, minimap and time line until taken.
- [ ] Result screen: Fight again (same choices and enemy brigade, new seed), Change setup (back to this page), Main menu; no "Report to staff".
- [ ] No Save button in a skirmish; F5 does nothing.
- [ ] All new texts go through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.
- [ ] Screenshots of the page at 1280x720, 1440x900, 1920x1080 and HUD size 150 % at 1920x1080, read next to the mock-up: no overlap or cut text, deviations stated.
- [ ] Measured and written in the notes: loading time and one enemy turn with about 57 units per side; if the turn keeps the player waiting over 10 s, say so and point to TASK-292 (no AI performance work here).
- [ ] No new 3D drawing, so no frame suite gate.

## Playtest (for the human)

1. Main menu → Skirmish: change side, place and mission; the map follows.
2. Defend with 350 points: place your units, check you hold both goals and the enemy comes to you.
3. Meet with 250 points: goals are nobody's; take one and end 12 turns (or destroy the enemy).
4. Choose a 350 brigade with the limit at 250: the reason is clear.
5. Edit brigade, save, come back; fight; use Fight again and Change setup; restart the game and check the settings stayed.

## Player manual

New chapter "Skirmish": settings, the two limits, the three missions and their win conditions, goals, turn limit, no order limit or fire support, deployment, result buttons, no match record. Remove "Start scenario" and the Szurpiły Lakes scenario text (start, goals, turn limit, result screen, menu).

## Out of scope

- Balance of prices and brigades (TASK-345g), AI changes beyond the new condition.
- Multiplayer, mirror matches, random maps, other places, 500 points.
- Saving a skirmish in progress or replaying it; Campaign (TASK-345e).

## Implementation notes

### A. Logic (done; view not started)

- `Skirmish.build(side, place, mission, limit, own, enemy, seed)` (`src/core/skirmish.gd`) returns the `BattleSetup` or null (unknown id, wrong faction, a brigade with problems at `limit`, no room). `Skirmish.next_seed(seed)` for "Fight again".
- Data: `data/battle/skirmish.tres` (`SkirmishSettings`, `SkirmishPlace`, `SkirmishMission`). Cut size, turn limit, spacing, 760 m and the goal radius come from `data/operational/contact.tres`; the unit cap is `BrigadeRules.unit_limit` (60).
- `hold_most` decides at the turn limit only when no `hold_hexes` condition is met. `ContactMap.deploy` is split into `deploy_third` and `deploy_around`; with one goal it behaves as before.
- Ready-made brigades: 8 for 250 added (ids `*_250`, same display names as the 350 ones). `ReadyBrigades.of_limit(faction, limit, rules)` (window `BrigadeRules.ready_window` = 30) serves the draw and the Enemy list.
- Places: the hexes of the task are unchanged. Passable share per third (west / middle / east): Szurpiły 99 / 99 / 93 %, Augustów 81 / 96 / 95 %, Kuźnica 100 / 100 / 100 %. The cuts contain Lake Szurpiły, Augustów Forest (874 of 1200 tiles forest) and the village of Kuźnica.
- For the view: `SkirmishSettings.shipped()` (`sides`, `places`, `missions`, `limits`, `enemy_of`); `SkirmishMission.player_index()`; "Any" = `BrigadeDraw.draw(enemy, limit, seed, 1 - player_index()).brigade()`, kept for "Fight again"; `Brigade.validate(rules, limit)` for the reason. `setup.missions[i].formation_name` is empty (set it to the brigade's name if the briefing needs it). `intent_key` is the mission's sentence, worded for the player, so do not show it for the enemy.
- The briefing (`battle_briefing.gd`) does not know `hold_most` yet, and names one goal only: view work.

### B. View (done; not playtested)

- Page: `src/presentation/ui/menu_skirmish_page.gd` over the pure `SkirmishModel` (choices, lists, reasons, `[skirmish]` section of settings.cfg), map in `skirmish/skirmish_map_view.gd` + `skirmish_map_data.gd` (land cover, roads, water and goals of the cut, read once per place on a worker), `skirmish/skirmish_run.gd` carries the choices to the battle (`BattleOptions.skirmish`) and into "Fight again".
- Battle: `BattleController.skirmish` gives the briefing, mission line and Goals button of a campaign battle with the single-battle result buttons; `human_player` = 1 in Defend. Briefing, loading screen and reminder name both goals; the result says when more goals decided.
- `MenuScenarioPage`, `ScenarioPreview` and `BattleOptions.LABELS` are removed; `suwalki_battle` still starts from tools and `--scenario=`.
- Menu order: Continue, Campaign, Skirmish, Brigades, line, Units, Settings, Quit ("Brigades" has no place in the mock-up).
- Deviations from the mock-up: points 250 / 350 only; goals are "Goal 1" / "Goal 2" (no place names); own-side tabs are the four ready-made brigades of the limit plus the saved ones in columns of four (scroll after three columns); the start button is "Fight"; the map is drawn from the game's data and its height follows the cut; a start zone around the goals reaches as far as units are put.
- "Fight" in the builder opened from this page starts the skirmish with the brigade as it stands; only a saved one is remembered.
- The briefing hides the "Intent" row when it only repeats a mission line (Meet).
- Fixed on the way: `FireLightPool` read a source that had ended between two selections (script errors in a large enemy turn); one over-long line in `tests/unit/test_hold_most.gd`.
- Screenshots: `SCREENSHOT_SKIRMISH=` (docs/TOOLS.md). Checked at 1280x720, 1440x900, 1920x1080 and 1920x1080 at HUD size 150 %; all three missions in deployment and first turn.
- Measured, Defend at Szurpiły with 51 v 57 units (108 in all), RX 580, `LOAD_FULL=0`: `Skirmish.build` 0.36 s; scene built 32.0 s after the load started (map build 21.6 s, unit views 4.0 s), measured by the screenshot tool, not by a click on "Fight". AI computation of an enemy turn (headless, WSL, turns 1-6, 9 mission x place cases; attack rows not captured): up to 3.7 s. The first enemy turn as the player waits for it was 94.7 s (screenshot tool, playback running), almost all of it the artillery salvos, which had no limit together. `EventQueue.MAX_VOLLEYS_SECONDS` (15 s for all salvos of a burst; few salvos still play at up to 1.5x) brings the same turn to **26.1 s**. Still over 10 s: about 8 s of other events, 15 s of salvos, the rest the AI's computation (TASK-292). A skip key or overlapping salvos would shorten it further and is open.
- Review (part B): deleting the chosen brigade in the builder now falls back to the default one; Fight waits for the map's worker, which reads the same terrain layer. A saved brigade that was only opened in the builder becomes the chosen one on Back (kept on purpose: it is the one the player looked at last).
- No new 3D drawing: no frame suite run, README screenshot unchanged (its scenario battle is not touched).
- `tools/check.sh` (fast): 5517 tests, 4 failed. `test_hex_use` (the new and removed files; list updated) and three timing / first-frame tests in untouched code (`test_building_mass`, `test_real_scale_suwalki`, `test_water_terrain`); all four files pass alone. The whole check was not run again after that.
- Final state: `tools/check.sh --full` 5602 tests, 1 failed (`test_building_field`, a 50 ms plan budget at 57 ms under load, untouched code; alone 30 tests, 0 failed). Result screen, pause and the page in Polish were looked at.
- Known: the skirmish title keeps the language the battle was started in when the player changes it during the battle.
