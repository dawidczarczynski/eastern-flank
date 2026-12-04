# TASK-243: Far forest shadows too long – baked shadow length matches the real cascades

- **Status**: to playtest
- **Layers**: presentation (`FarSunShadow` / `far_shadow_bake.glsl`, `FarShadowMap` reference, `LookPreset.far_shadow_canopy_share`)
- **Depends on**: TASK-234
- **Sections**: ADR 0030 (amended by TASK-234); TASK-234 Implementation notes (deviations: canopy share 1.3, SOFT_M, floor)
- **Model**: sonnet
- **Tags**: battle-look, perf-scale

## Goal

Human playtest of TASK-234 (2026-12-04, screenshot of a mid-distance view over fields and forest stands): the forest shadows at some distance look too long. Likely cause: the bake lifts the whole forest stand mask to `far_shadow_canopy_share` = 1.3 × the mean tree height (raised from the shell's 0.8 because baked shadows looked shorter than the real ones), so every stand edge casts the shadow of its tallest trees; `FarShadowMap.SOFT_M` may lengthen the soft edge further. At the 37.9° sun a shadow is 1.28 × the caster height: ~42 m for a 25 m stand at 1.3 instead of ~32 m at 1.0.

## Acceptance criteria (testable)

- [ ] Measured first: shadow length of the same forest edge in the real cascades (camera near, < 975 m) vs the baked map (camera far, > 1500 m), at 2–3 stands of different tree heights; numbers in the notes.
- [ ] The baked shadow length of a forest edge is within ±15 % of the real-cascade length of the same edge (fix by the canopy share, a per-stand / per-texel caster height from the canopy data instead of one global share, and / or the soft-edge term – whichever the measurement points to); the GDScript reference and the shader keep matching (FAR_SHADOW_VERIFY 0 texels off).
- [ ] A reference test: a forest edge of known height on flat ground gives a shadow of `height / tan(elevation)` ± one texel.
- [ ] Screenshot pairs (frozen clouds) of the human's view and of a zoom through the 975–1500 m band: no visible jump in shadow length at the hand-over.
- [ ] `tools/perf.sh --suite --compare`: no regression.

## Playtest (for the human)

1. Suwałki `true`: the view from the TASK-234 playtest (fields with forest stands at a medium distance) – forest shadows look as long as near ones.
2. Zoom slowly from near to far over a forest edge – the shadow keeps its length through the hand-over.

## Player manual

none

## Implementation notes

**Measured** (no GPU readback of the cascades exists, so the real edge is modelled from the fill itself): a Monte Carlo of the fill's trees (370 /ha, height 24 m x scale 0.8–1.2 x (0.9–1.3 k), mean 1.05) along a straight stand edge at the 37.9° sun: the shadow tips reach **28.4 m** past the edge on average (p10 19.8, p50 29.2, p90 36.3). The bake had 1.3 x 24 m / tan = 40 m (38 m after the half soft ramp): **+34 %**, outside the ±15 % wanted. Screenshots at `at:5;17;0;2.5` / `4` did not show a stand edge on both sides of the 975–1500 m hand-over, so no pixel measurement was made.

**Fix**: `far_shadow_canopy_share` 1.3 → **1.05**, the fill's mean real tree height (SCALE_MIN + RANGE/2 = 1.0, times 0.9 + 0.3 x 0.5), now 30 m reach (soft ramp included): +7 % of the mean, inside the band. The shell (0.8) was lower than the cascades by 20 %, which is why 1.3 had been chosen by eye. SOFT_M stays (it shortens the half-shade point by 1.9 m). No shader change, the GPU/reference match is unaffected.

**Tests**: `test_far_shadow_map.test_the_canopy_caster_is_the_fills_mean_tree_height` (share = the fill's mean height scale; the reach 24–34 m); the existing `test_forest_edge_shadows_the_field_behind_it` pins height / tan(elevation) within a texel.

**Playtest**: Suwałki `true`, frozen clouds: look at the mid-distance view of the TASK-234 playtest; forest shadows beyond ~1 km should be about three quarters of their previous length. Zoom from near to far over a stand edge: the shadow should not jump at 975–1500 m. If the far ones now look short, raise the share towards 1.15.
