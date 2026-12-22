# TASK-225: Off-map forest frame budget – the ring and the off-map margin cost ≤ 1.5 ms at the closest zoom

- **Status**: done
- **Layers**: presentation (`ForestField` impostor LOD / density off the map, `RealScaleVegetation` stand mask, `MapBackdrop.forest_band`)
- **Depends on**: TASK-204
- **Sections**: TASK-204 "Implementation notes" (frame rows, paired breakdown); ADR 0035; docs/GPU_SCATTER_PATTERNS.md (read first); CLAUDE.md performance budget
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Looking at the map edge from up close costs no more frame time than before TASK-204, while the landscape past the edge still reads as the same forest.

## Acceptance criteria (testable)

- [ ] **Verify first (2026-12-22, human):** this task was written before the TASK-275 load series (275a–275q, 275f) and TASK-278 rebuilt the ring, chunk and ground-height paths. Before any change, re-check the problem and its numbers against today's code (re-measure / re-shoot as the criteria below describe) and update this task's Context and numbers; if the problem is gone or changed, stop and report to the human instead of implementing.
- [ ] Paired breakdown at corner 1.2 (`tools/perf.sh --only=...`, baseline = TASK-204 "before" snapshot vs after): frame Δ ≤ +1.0 ms (TASK-204 ended at +1.36 ms; forest field 0.47 → 1.46 ms, 324 k → 1001 k triangles). Rows east / south / corner at 1.2, 5, 24 recorded before / after (avg and GPU ms, triangles).
- [ ] Lever chosen by measurement, e.g. impostor thinning past the hexes (per-item phase, no wave; keeps canopy coverage via the shell), a lower density in the playable mesh's 6-unit off-map margin + ring band, or a band measured from the hexes (CLAMP_MARGIN + R_imp) instead of the playable mesh; the rejected options and their numbers in the notes.
- [ ] Off-map canopy still closed: no visible gaps in forest past the border at 1.2 / 5 (screenshots east, south, SE corner vs TASK-204 `after_*`); test that planned trees per stand-mask area off the map stay within the chosen share of the map's density.
- [ ] Inside the hexes nothing changes (density test on map stands, golden test unchanged).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Battle on Suwałki, zoom to the closest level at the east edge and the SE corner, pan along the border.
2. Expect: forest past the edge looks as dense as before, no thinning wave or pop-in, frame rate as smooth as over the map centre.

## Player manual

none

## Out of scope

- The map's own forest cost (the 16.7 ms rows already failed at zoom 5 before TASK-204).

## Implementation notes

**Verify-first result (2026-12-22, night run): the problem is gone / far smaller than written – stopped, no code change.**

Re-measured on the RX 580 (1920x1061, HIGH/fsr2_quality, `suwalki_battle`, `tools/perf.sh --only=...`, camera `SCREENSHOT_FOCUS` as in TASK-204; 1 world unit = 144 m). Baseline rows today (avg frame ms; forest field = the "without forest field (impostors + full)" saving):

| view | frame | forest field | other ring rows |
|---|---|---|---|
| corner 52,35.5,-135 @1.2 | 10.06 | 1.98 ms | backdrop ground 0.24, forest shell 0.16, ring shell 0.05 |
| east 52,17,-90 @1.2 | 10.33 | 2.10 ms | |
| south 26,35.5,180 @1.2 | 9.50 | 1.29 ms | |

(TASK-204 recorded corner 1.2 at 9.79 -> 11.15 ms, forest field 0.47 -> 1.46 ms; today the whole corner frame is 10.06 ms.)

Experiment to isolate the off-map share: a debug change in `forest_impostor.gdshader` that kills every impostor outside the hexes' rectangle (`playable lattice rect` shrunk by `MapView.EXTENT`), same views, same run settings:
- corner 1.2: frame 10.06 -> 9.73 ms (-0.3), forest field 1.98 -> 1.66 ms;
- east 1.2: frame 10.33 -> 10.27 (-0.06, within noise);
- south 1.2: forest field 1.29 -> 1.26 ms (nothing).

So **all** off-map impostors together cost <= ~0.3 ms at the worst view (even removing them entirely), not the 1.0+ ms the task was written for; the forest field's ~2 ms is the map's own forest (on-map impostors, their shadows 0.71 ms, full trees 0.22 ms), which is out of scope. The ring's other layers add ~0.45 ms (ground 0.24, shells 0.21). Total ring cost <= ~0.75 ms, inside the "<= +1.0 ms" criterion and the TASK-204 "ring <= 1.5 ms" one. The task's later rework context (TASK-275 series, 278) fits: the ring and ground paths changed since.

Also found: a thinning lever would not work as designed. An impostor that is thinned out is not removed, it collapses to a point (`alive = false`), so the instance's vertex work and the reported triangle count stay the same (840 k tris with or without it); only an actual smaller band / fewer instances per chunk would cut vertex cost, and that would shorten the canopy overlap with the shell. Not worth it for <= 0.3 ms.

[NIGHT DECISION] Stopped per the "verify first" criterion: no code change, no `--suite --compare` / `--record` (nothing changed in the battle scene), no README screenshot. The temporary shader and `look_preset.gd` experiments were reverted (`git status` clean for src / assets).
[NIGHT DECISION] Status left "in progress" as instructed; the human should decide whether to close TASK-225 as obsolete (recommended: ring budget is met, ~0.3 ms for the off-map forest, ~0.75 ms for the whole ring at corner 1.2) or to reopen it for the 840 k-triangle on-map forest cost instead (separate task: collapsed instances still cost vertex work, a compacted impostor list, as for full trees, would be the real lever).

Playtest for the human: none needed (no change). If you want to confirm: corner / east edge at the closest zoom looking outward should hold ~10 ms on the RX 580.

[NIGHT DECISION] 2026-12-22 (orchestrator): closed as done – the measured ring + off-map forest cost (~0.75 ms at the worst view) already meets the ≤ +1.0 ms criterion; no code change.
