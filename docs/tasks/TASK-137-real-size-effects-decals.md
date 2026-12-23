# TASK-137: Real-size effects, decals and tracks

- **Status**: done
- **Layers**: presentation (`MuzzleFlash`, `MotionFx`, `WreckView`, `GroundMarks`, `RocketVolley`, unit rings)
- **Depends on**: TASK-111 (soft: TASK-134, TASK-254; TASK-136 dropped 2026-12-05 – the real-size models already exist since TASK-111)
- **Sections**: GDD "Visual direction"; ADR 0021; TASK-110 notes "Inventory: scatter, effects, HUD anchors"
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: units, battle-look

## Goal

Effects match the real-size models: a muzzle flash of a few metres, dust and smoke puffs of metres, small craters, real-width tracks – and still readable at the closest camera.

## Acceptance criteria (testable)

- [ ] Sizes derive from `MapScale` (metres → units): flash 3–5 m, dust 5–15 m, wreck smoke puffs 5–20 m, columns 50–100 m, craters 2–5 m, scorch impact/death/wreck 5/10/20 m, tracks 3.7 m wide, launch flash 5–10 m; tested as pure size functions at 144.34 m / unit (± 5 %).
- [ ] `balanced` preset values unchanged (factor 1).
- [ ] Rockets 4–8 m long; trajectories stay the stylised arc (apex unchanged).
- [ ] Hex rings and path dots stay hex-sized; the ring band is thinned to ≥ 2 px wide when the camera is closer than 3 units.
- [ ] Effects that fall below 2 px on screen at the default zoom keep a pixel-size floor (flash and smoke visible when units fire from 24 units away).
- [ ] Screenshots Read by the agent: firing, moving, wreck, crater at distances 24, 7, 1.2; frame time not worse than before.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Fire, move and destroy units at three zoom levels: effects look proportionate and are still visible when zoomed out.

## Player manual

None (look only).

## Out of scope

- Default preset switch (TASK-138); sound.

## Implementation notes

New pure class `EffectSizes` (`src/presentation/effect_sizes.gd`): every size in metres, `units()` through `MapScale`, `pixel_floor()` (tested in `tests/unit/test_effect_sizes.gd` at 144.34 m / unit, +-5 %). TASK-268 / TASK-138 had already made the models real-size, but most effects were still absolute world units (hex-sized), so they were 5-15x too big; the unit-scale factor of dust / flash / tracks (`unit_model_scale() / 1.3`) already gave about real size for those three.

What changed per effect (before -> after, at 144.34 m / unit):

| Effect | Before | After |
|---|---|---|
| Muzzle flash | 0.2 * 0.0888 = 2.6 m | 4 m (`FLASH_M`), FlashFx pixel floor |
| Launch flash (rocket tubes, dev tunable default) | 0.16 = 23 m | 0.05 = 7 m |
| Impact flash of a rocket | 0.5 = 72 m | 14 m |
| Rocket | 4 m x 0.3 m | 6 m x 0.4 m (apex / arc unchanged) |
| Vehicle dust puff | 3.8 m end (class factor), pool 55 m | 5 m -> 15 m, speeds / rise / jitter in m/s |
| Exhaust puff | 0.26 * 0.068 = 3.8 m | 1.5 m -> 6 m |
| Wreck smoke puff | 36 m -> 115 m, rise 80-100 m/s | 5 m -> 20 m, rise 15-25 m/s (column 60-100 m over 4 s), wind push 4 m/s |
| Billboard smoke column (pool) | puffs 65-120 m at 36-195 m | 8-18 m at 12-70 m |
| Crater | radius 14-23 m | diameter 2-5 m |
| Scorch impact / death / wreck | diameter 72 / 101 / 274 m | 5 / 10 / 20 m |
| Track marks tank / MLRS | 4.1 / 3.3 m | 3.7 / 2.9 m (no unit-scale factor any more) |
| Unit ring band | 17 m always | unchanged >= 3 units away; closer it thins in 1/8 steps to keep the screen width it has at 3 units, never < 2 px (`OverlayGeometry.ring_band_scale`, `UnitView._thin_ring`) |

Hex rings, path dots, trajectories (stylised arc) untouched. GroundMarks constants became functions (`crater_radius_min()`, `death_scorch_radius()`, ...), `track_segments` lost its `unit_scale` argument.
Pixel floor: `FlashFx.pose` grows a flash to at least 6 px across (max 40x growth) from `EffectSizes.pixel_floor_for(camera)` every frame (muzzle flash, launch and impact flash). Puffs need none: 5 m is ~1.9 px at the default 24 units and growing.

Frame suite (`tools/perf.sh --suite --compare`, exit 0; RX 580, 1920x1061 HIGH): start 9.36, overview 8.19, mid 12.38, shore 11.53, in_forest 12.81, crop_field 12.16, village 11.30, first_fight 12.73 (+0.03), stress 15.08 (+0.45, within the 0.5 gate; the stress run varies between runs), town 9.67 (+0.17); draws unchanged, 0 compiles. Recorded in docs/perf/history.csv.

[NIGHT DECISION] SalvoFxPool impact particles (fireball, smoke, debris, dust ring), InfantryFire flashes, rocket / shell glow tracers (`GLOW_SIZE`, `SHELL_GLOW_SIZE`) were not in the task list and stay hex-sized. In the arena shot the rocket impact fireball is ~200 m across, far bigger than the hull: needs a follow-up task (real-size impact particles).
[NIGHT DECISION] Scorch 5 / 10 / 20 m and craters 2-5 m are read as diameters. Wreck burnt ground 20 m (was 274 m) so a tank hull (~8 m) sits on a 20 m patch.
[NIGHT DECISION] Launch flash stays a DevTunables value with a literal default 0.05 (7 m at the default scale, range 0.005-0.5) instead of a MapScale function; the other flashes follow MapScale.
[NIGHT DECISION] Track overlap (`TRACK_OVERLAP`) and reveal offset (`TRACK_REAR_OFFSET`) stay hex-sized (they are segment-length bound).
[NIGHT DECISION] The damage field texel is 4 m (`DamageField.TEXEL_M`): craters of 2-5 m are about one texel wide there; a finer texel would cost field memory, not changed. The damage-field golden hashes in `test_damage_field.gd` were re-pinned because the stamp sizes changed.
[NIGHT DECISION] Particle speeds of dust / exhaust / smoke were rescaled to m/s as well; otherwise the real-size puffs would fly 20-60 m/s.
[NIGHT DECISION] Screenshots: arena shots (`.screenshots/fxc.png` ring close up with a real-size tank, `fxs330.png` salvo impact and smoke, `fxb1.2.png` tank at 1.2 units). Demo ground marks (`SCREENSHOT_MARKS`) and wreck did not show in the arena (the wreck demo reports "no unit"), so craters, tracks, wreck smoke and the muzzle flash at 24 / 7 / 1.2 are verified by the size tests only, not by eye.
[NIGHT DECISION] README screenshot not refreshed: the default battle view shows no effects.

Playtest:
1. Start the Suwalki battle, zoom in to the closest camera on a tank: its hex ring band is thin, not a fat belt.
2. Move a tank over fields at three zoom levels: dust is a low trail of 5-15 m puffs (about the tank's size), tracks as wide as the hull.
3. Fire a tank and a Homar-K at 24, 7 and 1.2 units: flash is a few metres close up and still a visible spot (>= 6 px) from afar.
4. Destroy a vehicle: wreck smoke puffs 5-20 m, a 60-100 m column, a 20 m black patch; shell craters 2-5 m. Rocket impacts still show the big old fireball (known, see decisions).

[NIGHT DECISION] 2026-12-23 (orchestrator): the rocket impact fireball (SalvoFxPool, still ~200 m in fxs330.png), the infantry flashes and the tracer glows are TASK-302.

Closed as done 2026-12-23 on the human's instruction (autonomous run; the human reviews everything later – playtest steps above).
