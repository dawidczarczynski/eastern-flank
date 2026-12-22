# TASK-227: No end of the world at wide zoom – the ring's outer edge and the camera outside the ring

- **Status**: ready
- **Layers**: presentation (`MapBackdrop` outer ring / far plane, `CameraRig` / `CameraMath` position clamp, the dotted outlines beyond the ring)
- **Depends on**: TASK-204
- **Sections**: ADR 0035; TASK-204 "Implementation notes" (outer end, camera clamp); TASK-052 (backdrop ring)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

At the widest zoom the landscape fades into the haze in every direction; the player never sees the ring's rectangle, the bare water plane or stray outlines beyond it.

## Acceptance criteria (testable)

- [ ] **Verify first (2026-12-22, human):** this task was written before the TASK-275 load series (275a–275q, 275f) and TASK-278 rebuilt the ring, chunk and ground-height paths. Before any change, re-check the problem and its numbers against today's code (re-measure / re-shoot as the criteria below describe) and update this task's Context and numbers; if the problem is gone or changed, stop and report to the human instead of implementing.
- [ ] At zoom 24 over a corner and at the widest zoom (46) looking outwards over the NE / SW corners: no soft rectangular edge of the ring – a cheap far landscape (low-poly terrain + colour, no vegetation) or haze reaches the horizon. Screenshots vs TASK-204 `after_*`.
- [ ] At 46 looking inwards over the SE corner (`after_inward_46.png` case): the camera *position* stays over landscape (clamp the position to the ring, or the far landscape covers it); no V-shaped ring corner, no hazed water plane in the foreground. Test in `CameraMath` for the position clamp at all yaws.
- [ ] The white dotted outlines beyond the ring at 46 (pre-existing, `before_ne_46.png`) found and removed or hidden.
- [ ] Cost: frame Δ ≤ 0.3 ms at 24 / 46, build ≤ 0.2 s.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Battle on Suwałki, zoom out fully, rotate around each corner, look outwards and inwards.
2. Expect: land fading into haze everywhere, no rectangle edge, no water plane, no dotted lines.

## Player manual

none

## Out of scope

- Widening the full-detail ring.

## Implementation notes

_Filled in by the agent when done._
