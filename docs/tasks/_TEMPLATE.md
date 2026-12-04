# TASK-NNN: Title

- **Status**: idea | blocked | ready | in progress | to playtest | done
- **Layers**: core / ai / presentation
- **Depends on**: –
- **Sections**: GDD "Heading", ARCHITECTURE "Heading" (the only doc sections to read; `tools/doc.py gdd` lists headings) – keep the task file short: one line per criterion
- **Model**: sonnet | opus (opus only for hard tasks: tricky algorithms, determinism, timing, large refactors)

## Goal

One or two sentences: what the player gains.

## Acceptance criteria (testable)

- [ ] Concrete behaviour with numbers, e.g. "a unit with attack 4 deals 2 damage to a defender with defense 2".
- [ ] Edge cases / rejections (reason code from `validate()`).
- [ ] (Only if the task changes what the battle scene draws – keep this line, add the layer's own budget in ms above it) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Steps to perform in the game.
2. What to expect.

## Player manual

What to add or change in docs/MANUAL.md (mechanic, rule, numbers, controls) – or "none" for purely internal tasks.

## Out of scope

-

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
