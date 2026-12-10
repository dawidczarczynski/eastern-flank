# TASK-253a: Far landscape look (A) – light contrast, bright sky, colour kept longer, smooth haze

- **Status**: ready
- **Layers**: presentation (`src/presentation/look_preset.gd`, environment / aerial perspective)
- **Depends on**: TASK-201a, TASK-201b, TASK-190 (all done)
- **Sections**: docs/design/look_references.md sections 3–5 (targets); TASK-190 (haze from ~700 m), TASK-201a/b (sun, cloud shadows, grade) notes; parent TASK-253
- **Model**: sonnet
- **Tags**: battle-look

## Goal

At 300–1500 m over farmland the picture has a clear sunlit and shadow side, long soft shadows, a bright non-washed sky, colour kept longer with smooth haze (no grey-blue band) and hills visible on the horizon. Muted natural palette. Touches only `LookPreset` and environment / aerial perspective (cheap, no new geometry).

## Acceptance criteria (testable)

- [ ] Step 1: add fixed shots at 800 m and 1500 m next to the existing `at:20;22;30;4` and `at:20;22;30;2` (`SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true`, `SCREENSHOT_SHOTS`); the shots at 300 / 800 / 1500 m are deterministic (same seed, same camera).
- [ ] Step 2: record the baseline numbers (today, before any change) in Implementation notes: luminance standard deviation per shot (contrast) and mean saturation of the far band (top third of the terrain area below the horizon).
- [ ] A test helper computes luminance std-dev and far-band saturation from an image; unit test covers it on synthetic images (flat grey = std-dev 0; two-tone half black / half white = 0.5 of the range).
- [ ] Contrast: luminance std-dev at 300, 800 and 1500 m is >= baseline +15 % **[ASSUMPTION – confirm after measuring the baseline]**.
- [ ] Far-band saturation at 1500 m is >= baseline +20 % and the haze colour has no grey-blue band: hue of the far band within +-15 degrees of the near ground hue blend **[ASSUMPTION – confirm after measuring]**.
- [ ] Sky mean luminance at 800 m is higher than baseline but its brightest 1 % of pixels is not clipped (< 1.0 in linear before tonemap) **[ASSUMPTION]**.
- [ ] Sun / shadow: shadow side of tree lines is darker than the sunlit side by a measured ratio >= baseline +15 %; shadow length scale kept in a range set in `LookPreset` (value in the `.tres` / preset, not in code).
- [ ] Hills on the horizon stay visible at 1500 m: horizon band luminance differs from the sky band by >= 0.03 **[ASSUMPTION]**.
- [ ] The `balanced` preset values are byte-identical to before (test compares every changed property).
- [ ] Only the `true` preset changes; haze start stays >= 700 m (TASK-190) unless the notes justify otherwise.
- [ ] Budget: <= +0.2 ms at suite views `overview` and `mid`, no extra draw calls (draw-call delta 0); the absolute 16.6 ms gate holds at all suwalki views (overview, mid, shore, in_forest, crop_field, first_fight, stress).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Start `suwalki_battle` with the `true` preset; place the camera over farmland at 300, 800 and 1500 m, looking towards the horizon, and compare with the reference shot (docs/design/look_references.md).
2. Expect: sunlit and shadow sides clearly different, long soft shadows on fields, bright sky that is not white, colours still visible at the far fields, haze fading smoothly into light (no grey-blue band), hills on the horizon.
3. Compare with the baseline screenshots from Implementation notes; confirm the numbers match what you see.

## Player manual

none

## Out of scope

- Tree lines, hedges, shrub specks (TASK-253b), forest edge (TASK-253c).
- Villages / buildings (TASK-193+), roads (TASK-202), tall meadow (TASK-252), near grass.

## Implementation notes

_Filled in by the agent when done: baseline numbers first, then the result._
