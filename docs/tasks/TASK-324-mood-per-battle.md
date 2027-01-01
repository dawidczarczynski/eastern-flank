# TASK-324: Battle graphics: every battle gets its time of day and weather

- **Status**: idea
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

## Open questions (for /refine-task)

1. How is the pick made deterministic without drawing from `GameState.rng` (which would change the simulation)?
2. Where is the mood stored: scenario data, battle setup, save file?
3. The morning mist has one height for the whole map; is it good enough on maps with lakes at different heights?
4. Can the player choose the mood in the battle options?

## Acceptance criteria (testable)

To be written in /refine-task (incl. the frame suite gate and before / after pairs).

## Player manual

A short note that battles differ in time of day and weather, without effect on the rules.

## Out of scope

- Weather rules (visibility, movement), real night, changes of weather during a battle, the look and cost of wet surfaces (TASK-337).

## Implementation notes

_Idea only._
