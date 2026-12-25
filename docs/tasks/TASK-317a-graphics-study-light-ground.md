# TASK-317a: Battle graphics study (1/2) – light, colour and ground repetition

- **Status**: done
- **Layers**: presentation + tools (study switches, renders); the shipped look does not change
- **Depends on**: – (soft: TASK-274f, TASK-316)
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The human picks a cinematic light, colour grade and ground look for the battle from rendered variants; TASK-317b then builds a model scene in that look.

## Context

- Human, 2026-12-25: "from afar the textures are very repetitive, which spoils the whole effect, up close they look better".
- Decided the same day: **cinematic** stylisation with clear grading, **warm lights, cool shadows**; time of day and weather **differ per scenario**; scanlines and corner darkening (`ui/screen_decor.gd`) stay **on the HUD panels only** (deviation from the HUD mockup).
- References: `docs/design/look_references.md` "Cinematic references" (stills a–d in `/home/dawid/eastern-flank-grafika/wzorce/`, never committed). Fires, smoke and destruction in them are out of scope.
- All follow-ups of 317a and 317b together may cost at most **+0.8 ms** per frame; dearer work needs an optimisation first. Today: heaviest normal view ~13.5 ms, `stress` ~15.8 ms, limit 16.6 ms (RX 580, HIGH).
- Build on, do not repeat: TASK-055, 201b, 235, 250a, 250c, 253a–c. Any downloaded asset is CC0 or CC-BY (ADR 0039).
- Code: `look_preset.gd`, `color_grade.gd`, `graphics_quality.gd`; shaders `terrain_material.gdshaderinc` (`anti_tiling`, `far_rotation`), `macro_ground.gdshaderinc`, `terrain_macro_bake.gdshader`; `tools/screenshot.sh`, `tools/side_by_side.sh`, `tools/reference_colours.sh`, `tools/perf_views.json`.
- Trap: `LookPreset.REAL_SIZE_SUN`, `_GRADE`, `_CLOUDS`, `_AIR` and `_LEAF_COLORS` override every preset, so a study preset must be able to override them.
- Model the page on `/home/dawid/eastern-flank-przeglad-miasta/`.

## Acceptance criteria (testable)

- [x] Study variants are chosen by a dev switch or study preset (env var) that works in `tools/screenshot.sh` and `tools/perf.sh --suite`; an unknown name warns and gives the default. **[ASSUMPTION]**
- [x] With no switch set the look is unchanged: a test pins the values of `sun()`, `grade()`, `clouds()` and the air settings, and each perf view differs from the parent commit's render by no more than two parent renders differ from each other + 0.5/255 (mean per channel). **[ASSUMPTION]**
- [x] Repetition score R = highest normalised autocorrelation of a high-passed 256×256 px luminance crop at lags 8–128 px; unit test: tiled 32 px noise ≥ 0.8, white noise ≤ 0.15. **[ASSUMPTION]**
- [x] R is reported for a fixed field crop at 0.7 and 1.5 km (HUD off): present state, then with each source switched off alone – second anti-tiling sample, far variant scale, far macro bake, crop rows, parcel patterns. **[ASSUMPTION]**
- [ ] 1–2 ground variants lower R on that crop by ≥ 30 % at both 0.7 and 1.5 km, each with its own before/after pair. **[ASSUMPTION]**
- [x] Page `/home/dawid/eastern-flank-grafika/index.html` (Polish, outside the repo, opens from disk) shows the present state, the fault list and 4 whole-look variants (light, grade, haze, clouds, ground colours): 3 from the stills plus 1 of our own (human, 2026-12-25) with before/after sliders and OK / bad + note with "copy notes".
- [x] The variants are based on stills b (storm sunset), d (soft hazy day) and a (clear day), all with warm lights and cool shadows; c (brown dusk) is offered as a scenario mood. **[ASSUMPTION]**
- [x] The fourth look is our own proposal, "Poranek po deszczu" (morning after rain; no reference still, marked as such): tonal order of the materials first (sunlit walls the brightest large surfaces, vegetation and soil the darkest, roads between), wet surfaces, low golden sun with thin mist in the basins, soft non-periodic field tones, calm water, a light grade last. The page says whether the measurements confirm that the present tonal order is wrong.
- [x] A step series on one village and one town view turns its parts on one after another (today -> tonal order -> ground variant -> wet surfaces -> morning air -> grade), each step with its own cost and effect.
- [x] For each variant and its reference the page reports mean luminance, mean saturation and hue of ground, sunlit wall, shaded wall, vegetation and far distance next to the present values, measured on hand-marked regions (as `docs/design/reference/regions.json` and `measured.json` do).
- [x] Every variant is shown on 16 views: village, town, fields and forest, each at 0.2 / 0.7 / 1.5 / 5 km (camera 1.39 / 4.85 / 10.4 / 34.6 world units), same yaw as the present-state render.
- [x] Variants are rendered without scanlines and corner darkening over the 3D picture; the page lists each one's sun elevation and colour, shadow tint, grade, haze and cloud values.
- [ ] Readability: each variant is shown on views at 0.2, 0.7 and 1.5 km with ≥ 6 units, ≥ 1 in shadow; unit-to-surroundings luminance contrast (mask from renders with and without units) is ≥ 0.8 × present, and the human gives OK / bad. **[ASSUMPTION]**
- [x] The page proposes a mood (time of day, weather) for `suwalki_battle` and `contact_battle`, renders each mood on ≥ 2 views, and proposes how a battle started from an operation contact gets one. **[ASSUMPTION]**
- [x] Cost: `tools/perf.sh --suite` (no `--record`) per variant; the page gives ms and delta for `start`, `overview`, `mid`, `village`, `town`, `in_forest`, `crop_field`, `stress`, and flags any view over +0.8 ms or 16.6 ms as needing optimisation.
- [x] The page ends with proposed follow-up tasks for light, colour, ground and mood (one change each, estimated ms, sum ≤ 0.8 or the optimisation needed first); no backlog rows here – `game-designer` writes them as `idea` after the human picks. **[ASSUMPTION]**
- [x] `tools/perf.sh --suite --compare` with no switch set exits 0, or the parent commit fails the same view the same day; nothing is recorded unless the shipped shaders changed (then `--record` and commit `docs/perf/history.csv`).

## Playtest (for the human)

1. Open `/home/dawid/eastern-flank-grafika/index.html`.
2. Compare the variants with the sliders, mark OK / bad, pick the look, the ground variant and the mood per scenario.
3. Copy the notes and paste them back.

## Player manual

none

## Out of scope

- Buildings, forest, water, units on the ground, effects and HUD (TASK-317b, model scene), windows and doors from afar (TASK-316), unit models, the staff map, new map layers.
- Fires, smoke and destruction seen in the reference stills.
- Implementing the chosen look, including moving the screen decoration off the 3D picture.
- LOW quality (only for test runs on WSL).

## Implementation notes

Study only: with no switch nothing changes. Page for the human: `/home/dawid/eastern-flank-grafika/index.html` (Polish).

**How to use.** `EF_LOOK_STUDY=storm|haze|clear|rain|dusk` (or parts joined with `+`, e.g. `tonal+soft+streaks`) for `tools/screenshot.sh` and `tools/perf.sh --suite`; `SCREENSHOT_CLEAN=decor,grid,...` leaves layers out. All values are in `tools/look_study.gd` (plus `look_study_sky.gdshader`); the game only got the empty `LookPreset._study` overrides. Shaders are edited in memory, so the shipped ones have no study branches. Delete these files and `_study` once the look is chosen.

**How R is measured.** R is taken on the plain high-passed 256 px crop (trees, buildings and roads hidden), as the criterion says. It is the highest local *peak* of the autocorrelation (a lag no neighbouring lag beats), not the literal maximum over lags 8-128: in any soft picture the literal maximum sits at the shortest lag, only because neighbouring pixels look alike, and says nothing about repetition (the tool prints it as `shoulder`). "Contrast" is the rms of the same high-passed crop. An earlier version of these notes gave the *divided* values (crop / the same view with every pattern source off) without saying so; they now stand only next to the raw ones.

**Ground variants, raw** (R / change of contrast against today; "no pattern" = `off_all`):

| Crop | today R / rms | A `soft` | B `soft+streaks` | no pattern |
|---|---|---|---|---|
| 0.7 km, 1 | .313 / .060 | .308 / -32 % | .302 / -31 % | .298 / -40 % |
| 0.7 km, 2 | .180 / .063 | .157 / -27 % | .156 / -25 % | .171 / -34 % |
| 0.7 km, 3 (1728 px) | .313 / .060 | .403 / -31 % | .387 / -30 % | .404 / -36 % |
| 0.7 km, 4 (1728 px) | .109 / .061 | .164 / -37 % | .166 / -35 % | .128 / -40 % |
| 1.5 km, 1 | .100 / .075 | .134 / -14 % | .135 / -14 % | .116 / -19 % |
| 1.5 km, 2 | .102 / .077 | .121 / -3 % | .149 / -3 % | .160 / -4 % |
| 1.5 km, 3 (1728 px) | .185 / .057 | .231 / -7 % | .222 / -6 % | .234 / -5 % |
| 1.5 km, 4 (1728 px) | .114 / .064 | .132 / -8 % | .123 / -8 % | .104 / -12 % |
| 1.5 km, 5 (1728 px) | .133 / .069 | .160 / -6 % | .163 / -5 % | .145 / -6 % |

**Criterion open.** Raw R falls 30 % on no crop and rises on seven of nine. It cannot be reached there by the ground alone: with no pattern at all R changes by -9 to +57 %, because it also scores the layout of the fields. On four crops (0.7 km 2 and 3, 1.5 km 3 and 4) `soft` peaks within 1 px of the lag of the picture without a pattern, so R shows the field layout there; on the others the cause of the rise is unknown. What the variants do is lower the contrast: 25-37 % at 0.7 km, only 3-14 % at 1.5 km. A and B do not differ measurably.

**Left to gain at 1.5 km:** little from the ground. Removing every pattern takes 4-19 % of the contrast, A and B already 3-14 %; about nine tenths of the rest lies within 3 px of field edges. The whole looks do more: on two crops of the normal 1.5 km picture (with trees) storm lowers the contrast by 35 / 43 %, haze 44 / 47 %, clear 33 / 32 %, rain 43 / 44 %, A alone 3 / 5 %. That includes light, haze and grade, so it is flatter fields, not proof of a better picture.

**Pattern left after removing field shapes and shading (divided by `off_all`)**, R / change of strength:

| Crop | today R / rms | A `soft` | B `soft+streaks` |
|---|---|---|---|
| 0.7 km, 1 | .191 / .085 | .100 / -62 % | .113 / -59 % |
| 0.7 km, 2 | .144 / .085 | .085 / -60 % | .091 / -56 % |
| 0.7 km, 3 (1728 px) | .177 / .093 | .210 / -62 % | .210 / -60 % |
| 0.7 km, 4 (1728 px) | .129 / .087 | .079 / -61 % | .090 / -59 % |
| 1.5 km, 1 | .104 / .135 | .127 / -53 % | .123 / -51 % |
| 1.5 km, 2 | .066 / .062 | .162 / -28 % | .169 / -25 % |
| 1.5 km, 3 (1728 px) | .122 / .066 | .076 / -27 % | .105 / -25 % |
| 1.5 km, 4 (1728 px) | .053 / .071 | .080 / -42 % | .074 / -38 % |
| 1.5 km, 5 (1728 px) | .078 / .057 | .148 / -29 % | .142 / -26 % |

The pattern alone loses 56-62 % at 0.7 km and 25-53 % at 1.5 km, yet its R rises on four of five crops at 1.5 km. That this is residue at field edges was a guess; tested by leaving out all pixels within 3 px of an edge, it does not hold in general (1.5 km, 1: R still rises, .182 -> .287, and the edges hold no more than their share). Cause unknown.

**Causes, raw** (change of R / of contrast with one source off):

| Off | 0.7 km, 1 | 0.7 km, 2 | 1.5 km, 1 | 1.5 km, 2 |
|---|---|---|---|---|
| crop rows | -17 % / -8 % | -34 % / -5 % | +4 % / +0 % | +1 % / -1 % |
| tiled 24 m detail relief texture | +36 % / -19 % | +29 % / -19 % | +0 % / +0 % | +0 % / +0 % |
| second anti-tiling sample | +15 % / -8 % | +18 % / -7 % | +53 % / -17 % | +8 % / -5 % |
| far variant (photoscan blown up 75x) | +21 % / -10 % | +27 % / -9 % | +22 % / -17 % | +12 % / -6 % |
| far macro bake | +10 % / +1 % | +11 % / +0 % | -19 % / +11 % | +28 % / +10 % |
| parcel patterns | -2 % / -1 % | -7 % / -1 % | -3 % / -1 % | +75 % / +0 % |
| relief | +14 % / -4 % | +16 % / -4 % | +20 % / -17 % | +11 % / -5 % |

- 0.7 km: the crop rows are the only source whose removal clearly lowers R on both crops. The detail relief texture gives the most contrast (19 %), but R rises without it: it adds visible texture, not the repetition.
- 1.5 km: no source lowers R on both crops, so the raw data names no cause of repetition there. The second sample, the enlarged photoscan and the relief each carry 5-17 % of the contrast.
- The far macro bake adds no contrast (without it +10-11 % at 1.5 km); its effect on R goes either way, so "not a cause" is not proven for R. Parcel patterns hardly matter except R +75 % without them on one crop.

**Tonal order** (luminance, `docs/design/reference/look_measured.json`): partly confirmed. Light fields (.71-.73) stand just below white sunlit walls (.77-.84) and above the pale fronts of ordinary town houses (.43-.64 on five houses; two red ones .08) and roads (.44); on the stills ground is .09-.29 against sunlit walls .45-.67. So the order is wrong against ordinary walls and roads, not against white ones. After: light fields storm .43, haze .49, clear .59, rain .42, dusk .40; white walls .72-.82.

**Other finds.** The grade's contrast 1.3 clips everything under ~11.5 % to black. The shipped `ambient_energy` is a dead value: with sky contribution 1.0 Godot ignores it.

**Readability: INVALID, do not use** (found by the human, 2026-12-25). The added crowd kept the 8x size floor (ADR 0040) of the distant camera it was built under, because `debug_focus_point` refreshed only the units of the battle. Pictures and numbers of the units section therefore show units up to 8x too large. The hook is fixed (it refreshes every `UnitView`); the study was not measured again, TASK-317b checks readability at the right size. The old numbers (unit contrast to surroundings against today, at 0.2 / 0.7 / 1.5 km; plain luminance difference in brackets): storm .81/.87/1.01 (.71/.68/.75), haze .68/.67/.63 (.71/.64/.62), clear .73/.77/.89 (.82/.83/.86), rain .74/.75/.90 (.75/.64/.73), dusk .77/.85/1.00 (.60/.59/.67). Dark olive units no longer stand out against glaring fields. **Criterion open**: only storm passes, and only relative to the surroundings.

**Cost** (avg ms, RX 580, HIGH, 1920x1061, nothing recorded):

| Look | start | overview | mid | village | town | in_forest | crop_field | stress |
|---|---|---|---|---|---|---|---|---|
| today (mean of 2) | 9.94 | 8.90 | 13.15 | 11.99 | 11.11 | 13.40 | 13.05 | 16.11 |
| storm | 9.91 | 8.83 | 13.23 | 12.31 | 11.05 | 13.82 | 13.36 | 16.34 |
| haze | 9.76 | 8.74 | 13.08 | 12.25 | 11.08 | 13.91 | 13.33 | 16.38 |
| clear | 9.67 | 8.79 | 13.12 | 11.86 | 11.17 | 12.93 | 13.27 | 15.79 |
| rain | 10.42 | 9.28 | 13.68 | **13.47** | 11.70 | 14.17 | **14.48** | **17.47** |
| dusk | 9.87 | 8.76 | 13.22 | 12.42 | 11.03 | 14.11 | 13.41 | 16.43 |
| rain without wet surfaces | 9.92 | 8.87 | 13.21 | 12.25 | 11.16 | 13.85 | 13.39 | 16.42 |

Bold = over +0.8 ms or 16.6 ms. The wet surfaces cost ~1 ms and are hardly visible: not worth keeping. In the step series the tonal order and the low-contrast grade bring the most.

**Default look unchanged.** Ten perf views, clouds and wind frozen, parent commit twice against this tree, antialiasing `msaa4`: 0.00-0.18 of 255 per channel, no more than two parent renders differ (0.00-0.15). With the shipped FSR 2 the same comparison gives 0.1-2.5: the difference lies on edges only, and `town` jumps between two states (0.01 or 0.8) in the parent alone, so it follows the sub-pixel phase in which a run happens to stop, not the code.

**Frame gate** (`tools/perf.sh --suite --compare`, no switch, not recorded; no shipped shader changed): exit 3, and the parent commit fails the same views the same evening: `first_fight` (hitch 27.1 ms parent, 22.5 ms this tree, 14.9 recorded) and `stress` (+0.86 ms = 16.63 ms, over the budget, parent; +0.58 ms = 16.35 ms this tree). Every view of the parent is 0.2-0.4 ms slower than the recorded row at equal draws. An earlier run of this tree failed `in_forest` alone (+0.61 ms); repeated it is +0.33 ms, parent +0.34 ms.

**Result (human, 2026-12-25).** Every statement on the page was marked OK:

- Ground variant B (`soft+streaks`), darker ground, lower contrast.
- All looks are kept as moods: `suwalki_battle` morning after rain, the town fight brown dusk, operational battles by the time of day. No single favourite was named.
- Wet surfaces stay wanted, against our advice; they need a cheaper way first (TASK-325).
- The OK marks for unit visibility do not count: the pictures were wrong (see Readability).
- The two open criteria stay unmet: R -30 % (raw contrast fell only at 0.7 km) and readability (not validly measured).

Follow-ups: TASK-321 (colours), 322 (ground pattern), 323 (light, grade, haze), 324 (mood per battle), 325 (wet surfaces); TASK-320 and 317b as planned.
