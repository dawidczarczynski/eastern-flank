# TASK-223j: River shape: width growing downstream, natural width variation, bends, confluence and lake mouths

- **Status**: to playtest
- **Layers**: core (`WaterNetwork` widths) + presentation (reach mesh)
- **Depends on**: TASK-223e, TASK-223h
- **Sections**: ADR 0034 decisions 1-2, 4
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Rivers stop looking like a ribbon of constant width: small at the source, wider after every tributary, wider in bends and flared where they meet another river or a lake.

## Acceptance criteria (testable)

- [x] Width where OSM has no measured width: from the upstream length of the network (Hack's-law style, data table in `WaterNetworkSettings`), never narrower downstream, clamped by class; a measured / tagged width always wins (tests).
- [x] Natural variation ±15 % along the reach from a deterministic noise, never moving the centre line; outer bank of a bend up to +20 % (point bar side) (tests).
- [x] Confluence: the tributary flares over its last 2 widths and ends at the main river's bank, not its centre line; no double-alpha overlap (test: one water layer over every point of the junction).
- [x] Lake mouth (INFLOW / OUTFLOW from 223h): the reach flares over its last 3 widths into the lake.
- [x] Validator rules (`width_jump` etc.) still 0 on Suwałki.
- [x] Ditches (unnamed 2 m reaches kept by 223h, e.g. ids 4, 9, 15, 16 near world 13.6,6.45 that end inside fields): drawn at their real width (not widened to the 3 m stamp / 1.5 px minimum near the camera), their dead ends taper / fade in both the reach mesh and the terrain ground paint (no blunt cap), seen in `.screenshots/pt4/stream_bend.png`.

## Playtest (for the human)

1. Battle on Suwałki: the Szeszupa is visibly narrower near its source than downstream; a tributary joins with a widened mouth.

## Player manual

"Roads and rivers": river width follows the real river (small streams narrow, big rivers wide).

## Out of scope

- Crossing rules by width (223f).

## Implementation notes

Core: new `WaterWidths` (src/core/water_widths.gd), run in `WaterNetwork.build` after `WaterProfile.solve` and before `WaterBanks` (bed depth / banks / current read the new widths); `Reach.width_source` (per vertex, kept through `WaterJoins` splits / extensions) tells measured from class-default widths. Numbers are in `WaterNetworkSettings` / data/map/water_network.tres. ADR 0034 addendum "river shape".

- **Width**: Hack table of the upstream length (reach so far + chain predecessor + every tributary above it, entering over 60 m; lake outflow starts at 4 km): 0 m 2 m, 1.5 km 3, 6 km 5, 20 km 9, 60 km 15, 150 km 22; clamped by class (stream 2-6, ditch 2-2, river 4-30, canal 6-14); measured (TAG / POLYGON) vertices untouched. Tests: monotone, class clamp, measured wins, tributary widens the main reach below the join, continuation carries its length.
- **Variation**: hash value noise, +-15 %, 180 m wavelength, deterministic per reach id and distance; bend up to +20 % (curvature / `cut_bank_curvature`). Deviation: the bend widening is symmetric (a width per vertex, the centre line must not move), so the outer-bank-only point-bar asymmetry is not modelled. Variation / bend apply to computed vertices only (measured wins); ditches get neither.
- **Confluence**: the tributary end moves back to the main reach's bank (flared end cross-section clear of the main water, at most `join_m` - 0.5 from its line so `orphan_end` holds; a wide main river (> 29 m) therefore still overlaps a little) and flares to 1.4 x over its last 2 widths (a vertex is inserted at the flare start); junction position follows; surface of the trimmed end keeps the junction level. Test: no point lies in two reach channels around a 20 m / 6 m junction. Chain continuations are not trimmed.
- **Lake mouth**: INFLOW / OUTFLOW of a lake or pond flare to 1.4 x over 3 widths (existing 2.5-width fade into the lake unchanged). Ditches do not flare.
- **Ditches** (render only, so `width_jump` stays 0): `WaterSurfaces.reach_plan(reach, settings, taper_start, taper_end)` tapers a source start and a dead end (`ends_dead`: no junction at the end) to 20 % over 3 widths, `fade_at` fades a dead end out; `WaterField` reads the same plan, stamp minimum half width 1.5 -> 1.1 m (just over half a 2 m texel) and vertices narrower than 0.9 m half width are stamped as they are, so the ground paint of a 2 m ditch is 2.2 m (was 3 m) and its end has no cap. test_water_field samples skip the tapering tip. No shader change (the 1.5 px minimum only acts at distance).
- **Review follow-ups**: dead-end taper / fade only for stream / ditch reaches and not within 12 m of the water area edge (`ends_dead` / `tapers_start` take the area; a river leaving the map no longer pinches); the noise is keyed by chain root id + cumulative distance, so a continuation has no width seam (test: ratio < 1.1); a reach ending at the start of an already continued reach counts as a tributary for both upstream length and the trim / flare; computed widths are re-clamped by class after noise and bend; the field stamp ramps smoothly from 0.9 to 1.1 m half width; the confluence test keeps the junction level, the join distance and runs WaterValidator.
- **Validator** on Suwałki (`tools/water_report.sh`) and `--map=suwalki_theatre --region=47:45`: every rule 0 (surface_rises, junction_step, lake_step, dry_bed, flooded_bank, shallow, width_jump, bridge_short, steep_water, orphan_end). Riparian belt tests pass unchanged (no expectation changes needed).
- **Numbers on Suwałki**: Szeszupa-class river reach (id 18, 11 km, lake outflow) 6.1 -> 7.5 m, stream reach 19 1.7 -> 6.0 m over 5.8 km; ditches 2 m constant. Build time unchanged within noise. Reach mesh got a few more vertices (flare insertions); no FPS measurement (headless).
- **Screenshots** (.screenshots/pt5/): stream_bend.png (vs pt4: the stream varies in width and is wider in the bend; the dead-end ditch at lower left now narrows to a point instead of a blunt 3 m cap; the belt is unchanged), confl_pond.png (same look as pt4, the pond is out of frame). lake_mouth.png (27.9,1.7) and confluence.png (28.1,0.1) have the water behind trees / outside the frame, so the flare itself is not judged from them. Open: a close look at a flared confluence and lake mouth by the human.
