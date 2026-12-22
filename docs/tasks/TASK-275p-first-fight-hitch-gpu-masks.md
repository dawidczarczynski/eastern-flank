# TASK-275p: Terrain load time (7b/n) – the ~30 ms first_fight frame with the GPU mask device alive

- **Status**: done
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

- [x] Step 1, measurement: first check that `MASK_GPU_OFF=1` reaches the suite run (`tools/perf.sh --suite` -> screenshot / battle process; fix the pass-through if not, and say so in the notes). Then 5 suite runs with the pass on and 5 with `MASK_GPU_OFF=1`, same tree, same day, warm.
- [x] Notes hold a per-run table: `first_fight` worst frame (hitch ms) on / off, plus min / median / max per side, and the flagged views of the other groups per run (so the existing noise is visible).
- [x] Verdict by the pass bar: on-runs' `first_fight` worst frames all within [min, max] of the off-runs -> hitch is noise: document it, no code change, the task ends `done` with the table (still do the gate criterion below).
- [x] Step 2, only if the on-runs are worse: free the session device and stop its thread once the map build ends (every pass queued by then is answered; a later pass takes the CPU rule). Check the D3D12 device is really released (manual check noted: how it was observed).
- [x] Step 2 repeat: 5 + 5 runs again; `first_fight` on-runs within the off-runs' range. If not: stop and report to the human (table + options), do not merge a fallback.
- [x] Headless test: after the release, `MaskSegmentPainter.available()` is false / passes use `paint_cpu`, output bytes equal the reference (existing frozen references), no hang with requests queued behind the release.
- [x] Masks stay byte-identical: `MASK_GPU_VERIFY=1` shows 0 differ at the 3 hexes (Suwalki 47:45, town, Vilnius 64:17); GPU-vs-reference tests re-run on the RX 580.
- [x] Load times of TASK-275g kept: map build at the 3 hexes within +0.5 s of the 275g final numbers (median of 3).
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, then `--record`, `docs/perf/history.csv` committed, the table rows in Implementation notes.

## Playtest (for the human)

1. Start a Suwalki battle and fire the first volley; watch for a stutter.
2. If step 2 was done: load a battle, play a few turns, quit; no crash or warning about a GPU device in the log.

## Player manual

None.

## Out of scope

- The hitch noise of other views without the GPU pass.
- Any other change to the mask shaders or the CPU path.

## Implementation notes

### Result 2026-12-21: STOPPED for the human – the pass bar fails by its letter, but the hitch is not the GPU pass

**Stop-and-ask (decision for the human).** Both 5 + 5 rounds miss the pass bar literally (some
on-runs' `first_fight` worst frame lies a few ms above the off-runs' max), so step 2 was done and the
repeat still misses it – the task's rule says stop and report. But the measured cause is not the
mask device: the ~35–39 ms frame comes in **8 of 10 runs with `MASK_GPU_OFF=1`** (no GPU pass, no
second device at all) and in 8 of 10 runs with the pass on; the on / off distributions are the same
two clusters (~17 ms or ~32–39 ms). TASK-275g's "4 of 8 on, 0 of 8 off" was luck in a small sample.
The recorded `first_fight` row (17.6 ms, 9468b88) is a run from the fast cluster, so `--compare`
now exits 3 on this view in most runs with or without the pass. Nothing recorded.

**Step 1: the switch reaches the suite run.** `tools/perf.sh --suite` -> `tools/screenshot.sh`
-> `GODOT_WIN_ENV` (lists `MASK_GPU_OFF`, passed through WSLENV). Checked on the suite path (a
scratch copy of perf.sh's group loop that keeps the group logs), `suwalki_town` group:
`MASK_GPU_OFF=1 MASK_GPU_VERIFY=1` -> 0 `Mask GPU verify` lines (CPU path), `MASK_GPU_VERIFY=1`
alone -> 2 lines (GPU path, 0 differ). No fix needed. The Windows mirror copy of
`mask_segment_painter.gd` was `cmp`-identical to the WSL file before the rounds.

**Step 2: per-run `first_fight` worst frame (hitch ms), RX 580, warm, same tree, runs interleaved
on / off.** Round 1 = HEAD (session device alive in play); round 2 = with the release below (the
device freed after the mask jobs; "off" = `MASK_GPU_OFF=1` both rounds). Other flagged views =
`--compare` REGRESSION lines of the run besides `first_fight` (against the 9468b88 rows).

| run | R1 on | R1 off | R2 on (released) | R2 off |
|---|---|---|---|---|
| 1 | 45.84 | 17.29 | 39.17 | 32.17 |
| 2 | 29.22 | 38.21 | 17.25 | 35.51 |
| 3 | 35.47 | 18.59 (stress 104.4 flagged) | 35.48 | 17.31 |
| 4 | 38.62 | 36.08 | 38.22 | 34.98 |
| 5 | 17.17 | 38.10 | 38.68 | 35.13 |
| min / median / max | 17.17 / 35.47 / 45.84 | 17.29 / 36.08 / 38.21 | 17.25 / 38.22 / 39.17 | 17.31 / 34.98 / 35.51 |
| runs > 25 ms | 4 / 5 | 3 / 5 | 4 / 5 | 4 / 5 |

- Pass bar R1: on max 45.84 > off max 38.21 (one run) -> fails by the letter -> step 2.
- Pass bar R2: on 39.17 / 38.22 / 38.68 > off max 35.51 -> fails by the letter (by 2.7–3.7 ms);
  against all 10 off-runs (max 38.21) only 39.17 and 38.68 are outside, by < 1 ms.
- Pooled (10 + 10): on median 36.85, off median 35.32 ms; > 25 ms in 8 / 10 on, 8 / 10 off. Averages,
  draws (± 4–5) and compiles (8 every run) flat in all 20 runs; the only other flagged view in 20
  runs was stress once (off run).
- Likely cause (not verified, out of scope): `first_fight` compiles 8 pipelines in every warm run
  (the D3D12 driver prints "PSO caching is not implemented", so these compile at run time each
  launch); whether the compile lands in one frame or spreads decides the cluster.

**Step 2 code (kept in the tree, not a fallback – the GPU pass still paints the masks at load):**
`MaskSegmentPainter.release()` stops the GPU thread and frees its local RenderingDevice;
`RealScaleVegetation.build_forest` calls it once the forest mask job's result is taken and the base
shrub mask job is joined (the only two jobs that paint with it). A pass queued before the release is
answered; a later pass (none in the current load path) paints on the CPU with the same bytes; the next
load's `available()` starts a new device. Revert the two call / function hunks if the human prefers
the 275g session device back – it did not change the hitch.
- Device release check: with `MASK_GPU_VERIFY=1` the release prints `Mask GPU device released:
  thread joined, device freed in N ms` – seen once per load at all 3 hexes (7.0 / 8.4 / 8.8 ms, main
  thread, behind the loading screen). How it was observed: the GPU thread is joined and
  `RenderingDevice.free()` ran (that destroys the local D3D12 device); no OS-level device count / VRAM
  reading was taken (manual check for the human: Task Manager, the game's dedicated GPU memory
  before / after the loading screen).
- Masks byte-identical: `MASK_GPU_VERIFY=1 tools/load_time.sh --runs=1` – 0 differ in all 6 passes
  (47:45: 149567 / 147304 segments; town: 78514 / 75678; Vilnius: 330288 / 324648).
- GPU-vs-reference tests on the RX 580 (Windows Godot, `run_tests.gd test_mask_segment_painter`,
  mirror `cmp`-checked): 9 / 9 PASS, the new release test included (in a GPU run it releases the
  real session device first, then a real local device answers the queued pass).
- Headless test: `test_release_answers_queued_passes_and_later_ones_paint_on_the_cpu` (a request
  queued before `release()` is answered, the thread is stopped, a second release is a no-op, a pass
  after it gives the reference bytes on the CPU).
- Load times (`tools/load_time.sh`, median of 3, "scene built"): 47:45 25.61 / **25.67** / 25.81 s,
  town 18.17 / **18.20** / 18.32 s, Vilnius 46.12 / **46.16** / 46.25 s – against the last recorded
  numbers (TASK-275o final, which already include 275g) 25.70 / 18.22 / 47.05 s: within +0.5 s.

**Frame suite gate: `tools/perf.sh --suite --compare` exits 3, not recorded.** Only flag:
`first_fight` hitch 35.6 ms (was 17.6) – the same flag 8 of 10 `MASK_GPU_OFF=1` runs raise without
the pass (table above); every other view is −0.34..+0.00 ms avg, draws +0, compiles +0:

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| suwalki | start | 9.28 | 9.40 | 8.79 | 1.32 | 486 | 1171 | 9.40 | 0 | 0 |
| suwalki | overview | 8.06 | 8.20 | 7.61 | 1.28 | 462 | 552 | 8.21 | 0 | 2 |
| suwalki | mid | 12.26 | 12.66 | 11.75 | 1.58 | 667 | 1934 | 12.81 | 0 | 25 |
| suwalki | shore | 11.45 | 11.66 | 10.97 | 1.54 | 647 | 1979 | 11.73 | 0 | 0 |
| suwalki | in_forest | 12.90 | 14.50 | 12.19 | 1.39 | 559 | 3411 | 14.50 | 0 | 0 |
| suwalki | crop_field | 12.11 | 12.48 | 11.50 | 1.37 | 487 | 1419 | 14.47 | 0 | 0 |
| suwalki | village | 11.19 | 11.49 | 10.48 | 1.21 | 456 | 1319 | 12.98 | 0 | 0 |
| suwalki | first_fight | 12.75 | 16.27 | 12.03 | 1.48 | 593 | 1644 | 35.63 | 1 | 8 |
| suwalki | stress | 14.73 | 15.21 | 14.02 | 2.02 | 786 | 2943 | 84.13 | 2 | 2 |
| suwalki_town | town | 9.47 | 9.91 | 8.90 | 1.60 | 611 | 2333 | 11.12 | 0 | 25 |

**Options for the human** (none applied):
1. Accept the verdict "not the GPU pass": treat the bar as met in substance (same frequency, medians
   within 1.5 ms), keep or revert the release, and re-baseline `first_fight` with `--record` (the
   recorded 17.6 ms is the lucky cluster) – or record a run whose `first_fight` lands in the slow
   cluster so the gate compares like with like.
2. Follow up the real hitch in its own task: the 8 pipeline compiles of the first volley's effects
   (warm them behind the loading screen, e.g. draw the effect materials once off screen), then the
   gate becomes reliable for every task.
3. If the human still wants the pass cleared by the strict letter: GPU pass on the main device
   (`RenderingServer` compute on the frame's device during load) or CPU masks again (the CPU rule
   costs 1.5–18 s of worker time per pass at the 3 hexes, the `CPU` ms of the verify lines; load
   cost in TASK-275g's notes) – neither is supported by these measurements.

Logs (scratch, not committed): per-run suite group logs and reports of the 20 A/B runs and the
verify / load runs were kept in the session scratchpad.

### Closed 2026-12-22: the human's decision – not the GPU pass; re-baselined

- **Decision (human, 2026-12-22):** option 1 – the verdict "the hitch is not the GPU mask pass" is
  accepted (same frequency of the slow frame with and without the pass, medians within 1.5 ms), the
  device release stays in the tree, `first_fight` is re-baselined. The real cause (8 pipeline
  compiles of the first volley's effects, compiled at run time on each launch by the D3D12 driver)
  goes to **TASK-240** (warm-up behind the loading screen), whose Context now holds this evidence.
- **Re-baseline at b005598 (RX 580, warm):** 6 suite runs today; `first_fight` worst frame 27.05 /
  27.84 / 22.61 / 16.96 / 18.91 / 28.77 ms (no run in the ~35 ms cluster today). Every run flagged
  some hitch noise (`first_fight` in 4, `start` / `mid` / `village` once each); the recorded run is
  the last one, whose only flag was `first_fight` 28.8 ms (was 17.6). Recording a higher row cuts
  false `first_fight` flags for other tasks until TASK-240 removes the compiles; the earlier 5 runs
  were rolled back from the history. `--compare` therefore exited 3 on `first_fight` only – waived
  by the human's decision above, not a regression of this task. Recorded rows:

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| suwalki | start | 9.62 | 9.96 | 9.05 | 1.33 | 486 | 1171 | 9.96 | 0 | 0 |
| suwalki | overview | 8.33 | 8.75 | 7.77 | 1.31 | 462 | 552 | 8.76 | 0 | 2 |
| suwalki | mid | 12.62 | 13.28 | 12.06 | 1.61 | 667 | 1934 | 13.34 | 0 | 25 |
| suwalki | shore | 11.72 | 11.99 | 11.19 | 1.59 | 647 | 1979 | 12.10 | 0 | 0 |
| suwalki | in_forest | 13.00 | 13.52 | 12.27 | 1.41 | 559 | 3411 | 13.60 | 0 | 0 |
| suwalki | crop_field | 12.48 | 13.01 | 11.85 | 1.37 | 487 | 1419 | 13.06 | 0 | 0 |
| suwalki | village | 11.63 | 12.18 | 10.81 | 1.25 | 456 | 1319 | 12.20 | 0 | 0 |
| suwalki | first_fight | 12.72 | 16.41 | 11.98 | 1.49 | 593 | 1644 | 28.77 | 1 | 8 |
| suwalki | stress | 15.10 | 15.72 | 14.35 | 2.04 | 786 | 2943 | 84.62 | 2 | 2 |
| suwalki_town | town | 9.80 | 10.37 | 9.15 | 1.64 | 611 | 2333 | 10.44 | 0 | 25 |
