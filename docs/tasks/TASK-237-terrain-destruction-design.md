# TASK-237: Terrain destruction – design study: what fire does to the ground, forests, buildings and bridges, and what it changes in the rules

- **Status**: idea
- **Layers**: design (GDD), later core (`GameState`, commands, events)
- **Depends on**: –
- **Sections**: GDD "Combat" and "Terrain" sections (game-designer picks), ADR 0029 (continuous tactical space), ADR 0036 (decision 7)
- **Model**: opus (game-designer)
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The battlefield shows and remembers what happened on it – craters, burnt and felled forest, ruined houses, broken bridges – and where it matters for play, the damage changes cover, sight, movement and crossings.

**Direction from the human, 2026-12-31**: everything will be destructible – bridges, roads, buildings. **Decided**: every kind has a few fixed states (whole / damaged / destroyed) as rules, no free physics, **and every state is drawn on the 3D map**: a destroyed bridge, building or road looks destroyed at every zoom, never only a marker or a number. Proposed order: first bridges, then buildings, then roads. The missions of TASK-352 (hold the bridges) need the bridge part.

## Acceptance criteria (testable)

- [ ] GDD section "Terrain destruction" written by the game-designer, approved by the human: kinds of damage (crater field, burnt / felled forest, damaged / ruined building, destroyed bridge, burnt field), what causes each (weapon classes, HE amount, fire), and per kind whether it is **rules** (state, changes cover / LOS / move cost / crossing) or **look only**.
- [ ] Granularity decided: rules damage on the 16 m land-cover cells (ADR 0028) or per hex / per building / per bridge; the decision respects ADR 0029 (continuous space).
- [ ] Determinism and saves: rules damage only through commands / events (architecture rules 2 and 4); look-only damage derived from events, so a replay or a loaded save rebuilds the same picture.
- [ ] Follow-up tasks written: the core part (state + events + tests) and the view part (TASK-238 refined against this design).

- [ ] For each kind and state the study says how it is drawn (model, ground marks, change-over effect), near and far, on the minimap, after loading a save, and its frame budget; the view tasks pass the frame suite gate.

## Playtest (for the human)

1. Read the GDD section and decide the open questions (multiple choice from the game-designer).

## Player manual

Written in the follow-up core task, not here.

## Out of scope

- Implementation.

## Implementation notes

_Filled in by the agent when done._
