# TASK-265: Building layer – first-frame GPU hitch after a camera jump

- **Status**: ready
- **Layers**: presentation (`BuildingField`, `ChunkManager` registration, `BuildingGround` globals)
- **Depends on**: TASK-195a
- **Sections**: ARCHITECTURE "Chunked world"; Implementation notes of TASK-195a ("Frame suite hitch regression")
- **Model**: opus (GPU-side hitch with no script cost; needs careful A/B isolation on the target GPU)
- **Topic**: Frame budget for a dense battlefield (ADR 0036)
- **Tags**: battle-look, perf-scale

## Goal

The building layer of TASK-195a no longer makes the first frames after a camera jump slower: the `suwalki/in_forest` frame-suite view is back at its pre-195a worst frame.

## Background

TASK-195a was accepted by the human (2026-12-12) with a known hitch regression. In the frame suite, the worst frame of `suwalki/in_forest` is frame 2 after the camera jump. With the layer it is 42–47 ms (GPU 37.7–38.7 ms, 9 runs); without it, and at the parent commit c7ad10b, it is ~34 ms (GPU 30.9 ms). Average frame time is unchanged. The hitch is intermittent: the recorded TASK-195a run (2026-12-12) passed the gate with `in_forest` at 32.0 ms, while 11 earlier runs on the same code gave 42–47 ms. The other views (`first_fight`, `crop_field`, `stress`) were within run-to-run noise with the layer on and off.

Ruled out, with `in_forest` still at 42–47 ms each time:
- building meshes on the main thread instead of the worker-side `ChunkLayer.assemble`;
- the near-terrain flattening;
- the LOD0 layer;
- the far-shadow roof casters;
- the field present but hidden (no building draws at all);
- pipeline warm-up meshes per LOD material.

Not isolated yet: the gap lies between "field built but hidden" and "no field". The candidates are:
- the three building chunk layers being registered in `ChunkManager`: rescan distance, or the job order of the other layers at a jump;
- the `BuildingGround` and tile-mask globals and textures.

A run with the registration disabled ended after 17 s with no output and was not repeated.

## Acceptance criteria (testable)

- [ ] **Verify first (2026-12-22, human):** this task was written before the TASK-275 load series (275a–275q, 275f) and TASK-278 changed how building chunks are planned, faded in and built near-first. Before any change, re-measure the hitch on today's code and update this task's numbers; if it is gone or changed, stop and report to the human instead of implementing.
- [ ] The cause is identified by an A/B experiment and written in the Implementation notes.
- [ ] The `suwalki/in_forest` hitch ms is <= 36 ms in each of 5 suite runs. The recorded TASK-195a row happened to be a good run, so the reference is the pre-195a value of 34.1 ms. `tools/perf.sh --suite --compare` exits 0.
- [ ] No regression in the TASK-195a budgets (layer <= 1.0 / 2.0 ms at `village` / `town`, <= 150 draws).

## Player manual

None.

## Implementation notes

_Filled in by the agent when done._
