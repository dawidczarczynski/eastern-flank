# TASK-317a: Battle graphics study (1/2) – light, colour and ground repetition

- **Status**: ready
- **Layers**: presentation + tools (study switches, renders); the shipped look does not change
- **Depends on**: – (soft: TASK-274f, TASK-316)
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The human picks a cinematic light, colour grade and ground look for the battle from rendered variants; TASK-317b then studies buildings and forest in that look.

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

- [ ] Study variants are chosen by a dev switch or study preset (env var) that works in `tools/screenshot.sh` and `tools/perf.sh --suite`; an unknown name warns and gives the default. **[ASSUMPTION]**
- [ ] With no switch set the look is unchanged: a test pins the values of `sun()`, `grade()`, `clouds()` and the air settings, and each perf view differs from the parent commit's render by no more than two parent renders differ from each other + 0.5/255 (mean per channel). **[ASSUMPTION]**
- [ ] Repetition score R = highest normalised autocorrelation of a high-passed 256×256 px luminance crop at lags 8–128 px; unit test: tiled 32 px noise ≥ 0.8, white noise ≤ 0.15. **[ASSUMPTION]**
- [ ] R is reported for a fixed field crop at 0.7 and 1.5 km (HUD off): present state, then with each source switched off alone – second anti-tiling sample, far variant scale, far macro bake, crop rows, parcel patterns. **[ASSUMPTION]**
- [ ] 1–2 ground variants lower R on that crop by ≥ 30 % at both 0.7 and 1.5 km, each with its own before/after pair. **[ASSUMPTION]**
- [ ] Page `/home/dawid/eastern-flank-grafika/index.html` (Polish, outside the repo, opens from disk) shows the present state, the fault list and 3 whole-look variants (light, grade, haze, clouds, ground colours) with before/after sliders and OK / bad + note with "copy notes".
- [ ] The variants are based on stills b (storm sunset), d (soft hazy day) and a (clear day), all with warm lights and cool shadows; c (brown dusk) is offered as a scenario mood. **[ASSUMPTION]**
- [ ] For each variant and its reference the page reports mean luminance, mean saturation and hue of ground, sunlit wall, shaded wall, vegetation and far distance next to the present values, measured on hand-marked regions (as `docs/design/reference/regions.json` and `measured.json` do).
- [ ] Every variant is shown on 16 views: village, town, fields and forest, each at 0.2 / 0.7 / 1.5 / 5 km (camera 1.39 / 4.85 / 10.4 / 34.6 world units), same yaw as the present-state render.
- [ ] Variants are rendered without scanlines and corner darkening over the 3D picture; the page lists each one's sun elevation and colour, shadow tint, grade, haze and cloud values.
- [ ] Readability: each variant is shown on views at 0.2, 0.7 and 1.5 km with ≥ 6 units, ≥ 1 in shadow; unit-to-surroundings luminance contrast (mask from renders with and without units) is ≥ 0.8 × present, and the human gives OK / bad. **[ASSUMPTION]**
- [ ] The page proposes a mood (time of day, weather) for `suwalki_battle` and `contact_battle`, renders each mood on ≥ 2 views, and proposes how a battle started from an operation contact gets one. **[ASSUMPTION]**
- [ ] Cost: `tools/perf.sh --suite` (no `--record`) per variant; the page gives ms and delta for `start`, `overview`, `mid`, `village`, `town`, `in_forest`, `crop_field`, `stress`, and flags any view over +0.8 ms or 16.6 ms as needing optimisation.
- [ ] The page ends with proposed follow-up tasks for light, colour, ground and mood (one change each, estimated ms, sum ≤ 0.8 or the optimisation needed first); no backlog rows here – `game-designer` writes them as `idea` after the human picks. **[ASSUMPTION]**
- [ ] `tools/perf.sh --suite --compare` with no switch set exits 0, or the parent commit fails the same view the same day; nothing is recorded unless the shipped shaders changed (then `--record` and commit `docs/perf/history.csv`).

## Playtest (for the human)

1. Open `/home/dawid/eastern-flank-grafika/index.html`.
2. Compare the variants with the sliders, mark OK / bad, pick the look, the ground variant and the mood per scenario.
3. Copy the notes and paste them back.

## Player manual

none

## Out of scope

- Buildings and forest (TASK-317b), windows and doors from afar (TASK-316), unit models, the staff map, new map layers.
- Fires, smoke and destruction seen in the reference stills.
- Implementing the chosen look, including moving the screen decoration off the 3D picture.
- LOW quality (only for test runs on WSL).

## Implementation notes

_Filled in by the agent when done._
