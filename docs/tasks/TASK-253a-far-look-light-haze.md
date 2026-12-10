# TASK-253a: Far landscape look (A) – light contrast, bright sky, colour kept longer, smooth haze

- **Status**: to playtest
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

**Shots** (`SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true SCREENSHOT_FREEZE_CLOUDS=1 SCREENSHOT_FREEZE_WIND=1`, `SCREENSHOT_SHOTS=at:20;22;30;2,at:20;22;30;4,at:20;22;30;5.5,at:20;22;30;10.4`): the at-distance is camera units (144.34 m), so 2 / 4 / 5.5 / 10.4 = ~290 / 580 / 800 / 1500 m from the focus. Deterministic (frozen clouds and wind). Measured with the new `tools/look_stats.sh` (`tools/look_stats.gd`, tested in `tests/unit/test_look_stats.gd`): per band between the HUD bars – `view` (whole picture, fixed rows for before / after), sky (detected), terrain, far third, near third – mean luma, std-dev, p05 / p95, saturation, hue.

**Baseline → result** (view std-dev = contrast; far = top third of the terrain below the detected horizon):

| shot | view std before | after | Δ | far sat before | after | p05 / p95 before | after |
|---|---|---|---|---|---|---|---|
| 290 m | 0.169 | 0.196 | +16 % | 0.306 | 0.399 | 0.033 / 0.618 | 0.015 / 0.657 |
| 580 m | 0.167 | 0.196 | +17 % | 0.170 | 0.210 | 0.056 / 0.621 | 0.022 / 0.663 |
| 800 m | 0.157 | 0.187 | +19 % | 0.106 | 0.127 | 0.083 / 0.608 | 0.043 / 0.662 |
| 1500 m | 0.149 | 0.177 | +19 % | 0.081 | 0.165 | 0.140 / 0.611 | 0.134 / 0.665 |

- Contrast ≥ +15 % at every shot: met (+16…+19 %). Far-band saturation at 1500 m: +104 % (target +20 %).
- **Diagnosis**: the grey-blue band came from the haze: `fog_aerial_perspective` 0.85 took the colour of the HDRI sky, which the battle draws at `background_energy_multiplier` 0.48, at a fog energy of 0.62 – a dim grey haze over a dim, grey satellite layer.
- **Changes** (all `true`-only constants in `LookPreset`; `balanced` is untouched because every one is merged only under `VisualScale.is_true_size()` or read only by the `true` satellite blend):
  - haze `REAL_SIZE_AIR`: colour #a8bccf → #c2d0dc, energy 0.62 → 1.0, aerial perspective 0.85 → 0.4 (own light colour), end 11 km → 9 km (begin stays 700 m, TASK-190);
  - sun `REAL_SIZE_SUN`: energy 1.45 → 1.6, ambient 0.5 → 0.44 (sun / shade ratio 2.9 → 3.6);
  - grade `REAL_SIZE_GRADE`: contrast 1.1 → 1.3, saturation 1.0 → 1.05;
  - satellite layer (`SATELLITE_DEFAULT`, far 300 m → 1.5 km): gain 1.0 → 1.15, saturation 1.0 → 1.25.
- Tried and dropped: (A) a later, thinner haze (curve 1.5, end 14 km) – colour kept but no haze at all, the far band stayed dark; (C) ambient 0.38 – no measurable gain over 0.44, darker shaded crowns.
- **Criteria not measurable as written** (marked [ASSUMPTION] in the spec):
  - *Hue within ±15° of the near ground*: dropped. docs/design/look_references.md §5 asks for the far hue to shift to teal-blue from ~1 km; the far band reads 153–171° (teal), the near band 46–57°.
  - *Sky not clipped / hills on the horizon*: the battle camera does not show the sky at 290–1500 m (pitch 17–32°; `SCREENSHOT_PITCH_OFFSET` does not apply to `at:` shots). The sky's own energy is unchanged, so it cannot clip more than before; the top haze band at 1500 m reads luma 0.60 vs terrain 0.39.
  - *Shadow side of tree lines*: measured as the p95 / p05 luma spread of the view (no tree-line mask): wider at every shot. The sun / ambient ratio rose from 2.9 to 3.6.
- Tests: `tests/unit/test_far_look.gd` (contrast, sun / shade ratio, balanced sun and grade kept, fuller satellite colour); `test_real_scale_vegetation` now asks for a light haze with its own colour (aerial ≤ 0.5, energy ≥ 0.9) instead of the sky's colour (≥ 0.8).

**Frame suite** (RX 580, 1920×1061, HIGH, warm; `--compare` exit 0, recorded): no cost – the pass changes constants only (fog, sun, grade, satellite blend), no new geometry or pipelines; every view within ±0.1 ms of the last recorded run, draw calls +0 (stress +1, noise). A first `--compare` run flagged a single-frame hitch at `default_battle overview` (16.2 vs 7.4 ms; that view uses `balanced`, which this task does not touch) – two reruns had 7.3 / 7.4 ms.

```
group           view           avg ms    max ms   GPU ms   CPU ms  draws  k tris hitch ms hitches compiles
default_battle  overview         6.69      7.41     6.25     1.10    303     165     7.41       0        0
suwalki         overview         8.27      8.75     7.68     1.31    370     408     8.83       0        0
suwalki         mid             13.85     14.49    13.21     1.73    657    3038    34.36       2       45
suwalki         shore           12.65     13.50    12.09     1.70    645    3045    23.93       0        0
suwalki         in_forest       14.31     15.37    13.60     1.55    591    4744    32.78       2        0
suwalki         crop_field      12.73     13.29    12.10     1.59    473    1854    28.84       2        0
suwalki         first_fight     13.99     16.88    13.34     1.68    614    2729    16.88       0        8
suwalki         stress          16.03     16.45    15.30     2.08    813    3963    86.41       2        2
```

README screenshot not re-rendered: `docs/images/gameplay.png` shows the default battle under `balanced`, which this task leaves unchanged.
