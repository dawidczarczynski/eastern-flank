# TASK-294: Expanded armies in the stress battle and the frame suite gate

- **Status**: blocked
- **Layers**: presentation, perf
- **Depends on**: TASK-230, TASK-281, TASK-291, TASK-293
- **Sections**: GDD "Units" → "Vehicle-level battle units" (AI, performance and auto-resolve targets); CLAUDE.md "Performance budget"
- **Model**: sonnet
- **Topic**: Performance
- **Tags**: units, battle-look

## Goal

Two expanded battalions on the map hold 60 FPS on the target GPU.

## Acceptance criteria (testable)

- [ ] The stress battle (TASK-230) can run with the expansion: 2 × 60 units at cap 60 plus its wrecks and craters.
- [ ] ≤ 16.7 ms avg on the RX 580 at Suwałki `start`, `overview`, `mid`, `village`, `first_fight` and `stress` with the expanded armies.
- [ ] Unit draws (visible) ≤ 1.15 per unit at the stress view (TASK-232: 169 for ~150), ≤ 8 per model (`UnitRenderRules.max_draws`).
- [ ] Unit markers for 120 units stay within the HUD budget (measured, ms in notes).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Flag on, stress battle with expanded armies: pan and zoom across the front – no visible stutter, FPS counter ≥ 60.

## Player manual

None.

## Out of scope

- New unit LODs beyond what the budget needs.

## Implementation notes

_Filled in by the agent when done._
