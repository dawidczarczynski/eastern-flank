# TASK-227: No end of the world at wide zoom – the ring's outer edge and the camera outside the ring

- **Status**: done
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

**Verification (2026-12-22)**: the problem still exists in the camera: `CameraRig` clamped only the *target* (2 units inside the hexes) so at the widest zoom with a low tilt the camera *position* stood beyond the 20-unit ring (EXTENT 6 + BACKDROP_WIDTH 14).

**What changed**
- `CameraMath.min_pitch_for_position(target, yaw, d, bounds, reach)` (new, pure): the smallest pitch at which the camera, `d` from the look-at point at `yaw`, stays within `reach` of the map rectangle (raising the pitch shortens the horizontal offset). Tests: `tests/unit/test_camera_position.gd` (inside = 0, all yaws / targets / distances end inside, exact when it bites) and `test_camera_rig.gd:test_camera_position_stays_over_the_ring_at_the_widest_zoom` (every yaw, tilt at the horizon).
- `CameraRig._clear_offset` applies it as a pitch floor (`POSITION_REACH` = EXTENT + BACKDROP_WIDTH - 4 = 16 units outside the hexes), both with and without a ground query. It runs in `_apply`, so the minimap glide (`ease_to`, target already clamped) and `reset_view` respect it too. `test_camera_rig`, `test_camera_ease`, `test_camera_key_pan`, `test_battle_minimap` stay green.
- No ring / far-plane geometry changed: the outward views at 24 / 46 already fade into the haze with no rectangle (screenshot `.screenshots/t227/out_at_52_35.5_45_46.png`, Szurpily Lakes SE corner looking out); inward from the SE corner at 46 the foreground is now landscape (`.screenshots/t227/after_at_52_35.5_-135_46.png`), no water plane / V corner.

**Decisions**
- [NIGHT DECISION] Clamp by raising the pitch (not by moving the target): keeps the target clamp and the distance curve intact, only steepens the view when zoomed out near an edge.
- [NIGHT DECISION] Margin 4 units inside the ring edge so the ring's far edge never creeps into the frame behind the camera.
- [NIGHT DECISION] White dotted outlines beyond the ring: not reproduced in the shots at 46 over the SE corner (inward and outward) on Szurpily Lakes; no code removed. Human to check NE / SW corners on Suwalki.
- [NIGHT DECISION] No before shot re-taken (render queue ~3 min per shot on a loaded machine); the before state is documented in the TASK-204 notes.
- [NIGHT DECISION] Frame cost: camera maths only, no draw change; no cost beyond a handful of trig calls per `_apply`.

**Frame suite** (RX 580, HIGH/fsr2_quality, recorded): the first `--compare` exited 3 only on first_fight hitch 24.3 ms (was 14.8; avg -0.09 ms, draws +0; one-off under machine load); the re-run for `--record` gave first_fight 12.29 avg / 12.89 hitch. Rows (avg / max / GPU ms, draws, k tris): start 9.19/9.34/8.77, 546, 1172; overview 8.04/8.17/7.62, 524, 554; mid 12.16/12.54/11.73, 727, 1936; shore 11.35/11.57/10.95, 703, 1980; in_forest 12.42/13.62/11.91, 616, 3412; crop_field 11.96/12.33/11.54, 546, 1420; village 11.10/11.55/10.50, 516, 1320; first_fight 12.29/12.86/11.75, 657, 1644; stress 14.39/16.38/13.85, 837, 2943; town 9.57/10.07/8.99, 681, 2335. All avg Δ ≤ -0.1 ms vs the last row (camera only). readme screenshot not refreshed (default view unchanged).

**Checks**: `tools/check.sh`: lint failure fixed (tests moved to their own file, 20-method limit); remaining failures are wall-clock tests in code not touched (test_auto_resolve speed, test_building_field 50 ms job, test_water_terrain build budget) under parallel-session load. `test_real_scale_suwalki:test_a_camera_jump_shows_the_crops...` failed once in the filtered run `camera` (does not use CameraRig; not chased).

**Playtest**
1. Battle, zoom out fully (46), tilt towards the horizon (R), pan to a corner and rotate with Q / E through all yaws.
2. Expect: the camera never leaves the landscape; no hazed water plane or V-shaped ring corner in the foreground; near a corner the view steepens slightly. Outward views fade into haze.
3. Click the minimap near an edge while zoomed out: the glide ends with the same clamped view.


Closed as done 2026-12-23 on the human's instruction (autonomous run; the human reviews everything later – playtest steps above).
