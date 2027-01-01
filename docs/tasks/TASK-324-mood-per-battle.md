# TASK-324: Battle graphics: every battle gets its time of day and weather

- **Status**: to playtest
- **Layers**: data (scenario), presentation (`LookPreset`), operation-to-battle hand-over
- **Depends on**: TASK-344
- **Sections**: GDD "Visual direction", open question "Battle mood per scenario"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

Battles differ in mood: storm at sunset, soft haze, clear day, morning after rain or brown dusk.

## Context

- The human accepted every look and statement on the TASK-317a study page on 2026-12-25 (`/home/dawid/eastern-flank-grafika/index.html`). Values and shader edits: `tools/look_study.gd`; render with `EF_LOOK_STUDY=<name> tools/screenshot.sh`; numbers in the TASK-317a notes.
- Mood values: looks `storm`, `haze`, `clear`, `rain`, `dusk`. Only light, sky and haze change; the ground colours stay the same.
- Only one mood runs at a time, so it should add no cost of its own. Purely visual, no rule effect.

- The model scene carries the five moods on ULTRA first (TASK-317b and 317g); since ADR 0056 that look becomes HIGH (TASK-344), so this task only picks the mood per battle.

From TASK-344: in the rain mood the synthetic `stress` view takes 22.8 ms on HIGH (limit 22.2, ADR 0056); the lakes 22.0. Cut that before a battle gets rain.

## Decisions so far (human, 2026-12-25)

- All five moods are accepted.
- `suwalki_battle`: morning after rain. The town fight `contact_battle`: brown dusk.
- A battle from the operational map follows the time of day in the operation. Our proposal on the page: day turn - morning, clear day or haze; night turn - dusk or storm; picked from the battle number, so a loaded save keeps its weather.

Decided while specifying (agent, 2027-01-01):

1. The pick is a hash of a seed and a number (`BattleMood.pick`); nothing is drawn from `GameState.rng` or the operation's dice.
2. In an operation the weather belongs to the **turn**, not to the single battle: the time line of the staff map (TASK-346g, designed later than this idea) names one weather per turn, so every battle of those 12 h is fought in it. Seed = campaign seed, number = turn; a campaign file holds both, so the save format stays and older saves load.
3. Day turns: morning after rain, clear day or haze. Night turns: brown dusk or storm.
4. The battle carries it as an optional `mood` in `BattleSetup`. It is no rule: a full replay of an older campaign file without moods still agrees.
5. Scenarios name theirs in `Scenario.MOODS`. A skirmish takes one of the five from its seed, so "Fight again" may bring other weather. No choice in the menu (that needs a design of its own).
6. One mist height per map stays.
7. The frame suite always runs in storm, or its history would stop being comparable; the other moods are measured by hand with `EF_MOOD`. The terrain viewer and the arena stay in storm too.

## Acceptance criteria (testable)

- [x] `suwalki_battle` starts in `rain`, `contact_battle` in `dusk`; `EF_MOOD` still overrides.
- [x] Day turns give only rain, clear or haze, night turns only dusk or storm; all five occur; the same campaign seed and turn always give the same one, and the RNG state does not change.
- [x] A battle made on contact has the mood the time line names for that turn; `mood` survives JSON, a setup without it loads, a non-string is rejected.
- [x] A campaign file without moods replays in full.
- [x] A skirmish's mood follows from its seed.
- [x] HIGH stays at or under 22.2 ms and PERFORMANCE at or under 16.6 ms in every suite view in rain (the dearest mood) and in the other moods.
- [ ] (see the notes: machine drift, not recorded) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Main menu, Skirmish, fight; then Fight again two or three times: light and weather change between battles.
2. Start an operation: the weather word on the time line changes with the turns; a day turn says Rain, Clear or Haze, a night turn Dusk or Storm clouds.
3. Move next to an enemy and fight: the battle has the weather the time line named for the turn in which you gave End turn.
4. Save, leave, load: the word and the battle's weather are the same.

## Player manual

A short note that battles differ in time of day and weather, without effect on the rules.

## Out of scope

- Weather rules (visibility, movement), real night, changes of weather during a battle, the look and cost of wet surfaces (TASK-337).

## Implementation notes

- `BattleMood.pick` (hash of seed and number), `OperationalState.mood()` and `weather_seed`, `Scenario.MOODS`, optional `BattleSetup.mood`; `rules_dict()` leaves it out when `CampaignRecord` compares setups. `BattleController` chooses the battle before it sets up the light. The time line names the turn's mood.
- A battle started by the side that moves second belongs to the turn just ending; the time line already shows the next turn while it waits.
- `tools/perf.sh --suite` always runs in storm and refuses `--record` / `--compare` with another `EF_MOOD`.

Cost of rain: wet ground took 1.9 ms in `stress`, even at wetness 0. The depth pass draws ROUGHNESS and NORMAL too, and both were worked out from the ground's colour, so the whole colour was computed twice. They now come from the ground layers and the town's hard cells; the colour itself still darkens by its own hue. Puddle noise runs only on hard ground. Side by side in rain (field, village, town from above and in the street) no difference is visible.

| View, HIGH, rain | before | after |
|---|---|---|
| stress | 23.07 | 20.99 |
| in_forest | 20.86 | 19.91 |
| mid | 18.81 | 17.28 |
| crop_field | 18.55 | 17.08 |
| village | 17.57 | 16.02 |

Dearest view of each mood (limits 22.2 / 16.6): HIGH storm 21.04, rain 20.99, clear 19.76, haze 21.08, dusk 20.92; PERFORMANCE rain 15.53, clear 15.33. No compiles in play in any of them.

Frame suite in storm: `--compare` exits 3, because all 22 views are 0.17 to 0.59 ms slower than the rows of f0785053 with the same draws (as in TASK-344). Nothing that storm compiles changed. master and this branch in turns, twice: town 16.21, 16.21 against 16.28, 16.39; estate_main 15.41, 15.08 against 15.10, 15.15; estate_200 15.03, 14.98 against 14.76, 14.97; once: mid 16.98 against 17.17. Machine drift, so the run is not recorded and the faster rows stay the baseline.

`tools/check.sh --full`: 5546 tests, one failed: the time budget of the shrub masks in `test_real_scale_suwalki.gd` (3043 of 3000 ms, untouched code); the file passes alone (14 tests).
