# TASK-275p: Terrain load time (7b/n) – the ~30 ms first_fight frame with the GPU mask device alive

- **Status**: ready
- **Layers**: presentation (`MaskSegmentPainter` session GPU thread / device; `tools/perf.sh --suite`)
- **Depends on**: TASK-275g (done)
- **Sections**: Implementation notes of TASK-275g ("GPU time", "Frame suite", both A/B rounds); docs/adr/0045-bit-exact-gpu-load-masks.md; docs/TOOLS.md `tools/perf.sh --suite`
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Find out whether the GPU mask pass of TASK-275g (a second D3D12 device that lives for the session) causes the single ~30 ms frame in the frame suite's `first_fight` view, and remove the cause if it does, so the hitch gate is reliable again.

## Context

- TASK-275g frame suite A/B (RX 580): `first_fight`'s worst frame reached ~30 ms (recorded 18.8 ms) in 4 of 8 runs with the pass on and in 0 of 8 runs with `MASK_GPU_OFF=1` (worst off-run 23.1 ms). The hitch metric also flagged off-runs elsewhere (village, stress), so part of it is noise. Averages, draws and compiles were flat. The human waived the gate for 275g (2026-12-20) and asked for this follow-up.
- `MaskSegmentPainter` owns one local RenderingDevice on one GPU thread for the whole session (ADR 0045); it is only needed during the map build.

## Decisions (human, 2026-12-20)

- Pass bar: over 5 suite runs with the pass on and 5 with `MASK_GPU_OFF=1`, the `first_fight` worst frame with the pass on is within the range of the off-runs (min..max; the pass adds nothing beyond the existing noise), and a recorded `--compare` run exits 0.
- If the pass causes the hitch and freeing the session device after the map build does not fix it: **STOP and report to the human** with the measured table and options (e.g. GPU pass only on the main device, CPU masks again at a load-time cost). No automatic fallback, no silent acceptance.
- **[ASSUMPTION]** Model opus (GPU device lifetime, threading).
- **[ASSUMPTION]** Presentation layer only (`MaskSegmentPainter`, its session thread and device); no look change, no data or GDD change.
- **[ASSUMPTION]** Test for the device release if testable headless (thread stopped, later passes take the CPU rule with the same bytes); the real D3D12 release is a documented manual check (GPU run, device count / VRAM before and after the build).

## Acceptance criteria (testable)

- [ ] Step 1, measurement: first check that `MASK_GPU_OFF=1` reaches the suite run (`tools/perf.sh --suite` -> screenshot / battle process; fix the pass-through if not, and say so in the notes). Then 5 suite runs with the pass on and 5 with `MASK_GPU_OFF=1`, same tree, same day, warm.
- [ ] Notes hold a per-run table: `first_fight` worst frame (hitch ms) on / off, plus min / median / max per side, and the flagged views of the other groups per run (so the existing noise is visible).
- [ ] Verdict by the pass bar: on-runs' `first_fight` worst frames all within [min, max] of the off-runs -> hitch is noise: document it, no code change, the task ends `done` with the table (still do the gate criterion below).
- [ ] Step 2, only if the on-runs are worse: free the session device and stop its thread once the map build ends (every pass queued by then is answered; a later pass takes the CPU rule). Check the D3D12 device is really released (manual check noted: how it was observed).
- [ ] Step 2 repeat: 5 + 5 runs again; `first_fight` on-runs within the off-runs' range. If not: stop and report to the human (table + options), do not merge a fallback.
- [ ] Headless test: after the release, `MaskSegmentPainter.available()` is false / passes use `paint_cpu`, output bytes equal the reference (existing frozen references), no hang with requests queued behind the release.
- [ ] Masks stay byte-identical: `MASK_GPU_VERIFY=1` shows 0 differ at the 3 hexes (Suwalki 47:45, town, Vilnius 64:17); GPU-vs-reference tests re-run on the RX 580.
- [ ] Load times of TASK-275g kept: map build at the 3 hexes within +0.5 s of the 275g final numbers (median of 3).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, then `--record`, `docs/perf/history.csv` committed, the table rows in Implementation notes.

## Playtest (for the human)

1. Start a Suwalki battle and fire the first volley; watch for a stutter.
2. If step 2 was done: load a battle, play a few turns, quit; no crash or warning about a GPU device in the log.

## Player manual

None.

## Out of scope

- The hitch noise of other views without the GPU pass.
- Any other change to the mask shaders or the CPU path.

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
