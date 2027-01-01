# TASK-324: Battle graphics: every battle gets its time of day and weather

- **Status**: in progress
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

- [ ] `suwalki_battle` starts in `rain`, `contact_battle` in `dusk`; `EF_MOOD` still overrides.
- [ ] Day turns give only rain, clear or haze, night turns only dusk or storm; all five occur; the same campaign seed and turn always give the same one, and the RNG state does not change.
- [ ] A battle made on contact has the mood the time line names for that turn; `mood` survives JSON, a setup without it loads, a non-string is rejected.
- [ ] A campaign file without moods replays in full.
- [ ] A skirmish's mood follows from its seed.
- [ ] HIGH stays at or under 22.2 ms and PERFORMANCE at or under 16.6 ms in every suite view in rain (the dearest mood) and in the other moods.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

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

_Idea only._
