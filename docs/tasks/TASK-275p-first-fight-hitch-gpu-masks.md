# TASK-275p: Terrain load time (7b/n) – the ~30 ms first_fight frame with the GPU mask device alive

- **Status**: idea
- **Layers**: presentation (`MaskSegmentPainter` session GPU thread / device; `tools/perf.sh --suite`)
- **Depends on**: TASK-275g
- **Sections**: Implementation notes of TASK-275g (both A/B rounds); docs/adr/0045-bit-exact-gpu-load-masks.md; docs/TOOLS.md `tools/perf.sh --suite`
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Find out whether the GPU mask pass of TASK-275g (a second D3D12 device that lives for the session) causes the single ~30 ms frame in the frame suite's `first_fight` view, and remove it if it does, so the hitch gate is reliable again.

## Context

TASK-275g frame suite A/B (RX 580): `first_fight`'s worst frame reached ~30 ms (recorded 18.8 ms) in 4 of 8 runs with the pass on and in 0 of 8 runs with `MASK_GPU_OFF=1` (worst off-run 23.1 ms). The hitch metric also flags off-runs elsewhere (village, stress), so part of it is noise. Averages, draws and compiles were flat. The human accepted the flakiness for 275g (2026-12-20) and asked for this follow-up.

## Acceptance criteria (testable)

- [ ] 5 suite runs with the pass on and 5 with `MASK_GPU_OFF=1`: `first_fight`'s worst frame per run in a table in Implementation notes.
- [ ] If the on-runs are worse: try freeing the session device (and stopping its thread) once the map build ends; the 5 + 5 runs repeated show no on/off difference in `first_fight` (worst frame within the off-runs' range).
- [ ] Masks stay byte-identical (`MASK_GPU_VERIFY=1` 0 differ at the 3 hexes); load times of TASK-275g kept (within 0.5 s).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Start a Suwalki battle and fire the first volley; watch for a stutter.

## Player manual

None.

## Out of scope

- The hitch noise of other views without the GPU pass.

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
