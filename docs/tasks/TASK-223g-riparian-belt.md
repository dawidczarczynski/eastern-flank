# TASK-223g: Water network (7/7): riparian belt – willows, alders, scrub and reeds along the water, GPU-placed

- **Status**: in progress
- **Layers**: presentation (GPU vegetation layer, masks)
- **Depends on**: TASK-223e
- **Sections**: ADR 0034 decision 4; ADR 0033; docs/GPU_SCATTER_PATTERNS.md
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Rivers are lined by a dark belt of trees and scrub like real lowland rivers, so from the gameplay camera the river course reads even where the water itself is narrow.

## Acceptance criteria (testable)

- [ ] A riparian habitat in `VegetationMasks` from `WaterNetwork`: width by river class (stream 5–10 m, river 15–40 m, lake shore 10–25 m) and land cover (none through built-up land, narrower along fields); fields, meadows and buildings stop at its outer edge.
- [ ] Species mix in the belt (willow, alder, hazel scrub, reeds on flat wet banks) as GPU-placed layers on ADR 0033's framework; no CPU per-chunk plan.
- [ ] GDScript reference of the rules with tests (habitat width, species shares, nothing on the water or the bridges).
- [ ] 60 FPS on HIGH kept; screenshots at default and close camera Read and described in the notes.
- [ ] Belt edge without stair steps: the field / belt boundary follows a smooth, noise-jittered line (distance to the water, e.g. from the 223e distance field), no field strips or notches inside the belt.
- [ ] Lake shores carry the belt visibly (alder / willow gallery where the cover is not forest), screenshot at `lake31_inlet` (28.6,1.6,200,1.5) shows it.
- [ ] Reeds visible on at least one flat lake shore and one stream bank in a close screenshot (named in the notes).

## Playtest (for the human)

1. Battle on Suwałki: rivers lined with willows and alders, reeds on flat shores; fields end before the belt.

## Player manual

None.

## Out of scope

- Forest stands crossing rivers (unchanged).

## Playtest findings (2026-11-29, agent playtest with screenshots)

Screenshots: `.screenshots/pt/*.png` (Windows GPU, HIGH, `suwalki_battle`, `SCREENSHOT_FOCUS` per shot named below).
- Streams: a belt of alders, willows and hazel follows the stream through the fields (holds), but mostly without visible water (223e) - a tree line with a green carpet and no river reads oddly.
- Belt edge: hard rectangular steps far coarser-looking than 4 m, and tan field strips / notches inside the belt (`confl_pond`, `stream_close`): `VegetationMasks.clear_parcels` erases ParcelMap pixels per texel rectangle with no soft edge.
- Lakes: the belt is a few single trees; ploughed fields and roads run to the water (`lake31_inlet`, `confl_b` 28.13,0.12,200,0.45). No reeds seen in any shot.
- Reeds standing in the water, water lilies and lake-shore carr are TASK-223k.

## Implementation notes

Implemented 2026-11-29; status left `in progress` until the human playtests.

- **Rules** (`RiparianBelt`, pure): belt width in metres beyond the water edge by class - stream 5-10 m, river 15-40 m (by the water width, +-15 % by a 150 m value noise), lake / pond / river area 10-25 m, canal = stream, ditch none; half as wide where the cover is FIELD; none through built-up land (those texels are keep-off). Three zones by the share of the width from the water: NEAR (< 30 %), MID (< 70 %), OUTER.
- **Habitat** (`VegetationMasks`, `inputs["water"]` = `WaterNetwork`, built from `lattice.water().network` in `RealScaleVegetation.prepare`, i.e. on the worker with the rest of the base masks): new habitat codes `RIPARIAN_OUTER / MID / NEAR` = 5 / 6 / 7 (nearest wins by `max`). Painted by `_paint_water`: reach segments (capsule, per-segment belt from the noise at its midpoint), polygon shores (ring edges) and bodies filled by scan line (even-odd, so islands stay land), data bridges (keep-off disc of half their length + 3 m). Water texels are keep-off with a pad of half a texel diagonal (0.71 texel) so that no point of a texel that touches the water is left to the plants (a shrub test over the whole fixture found shrubs on the 15 m channel edge without it). The belt starts beyond that pad. The hex-line `rivers` input is dropped when a network is given (the legacy BANK habitat stays for marsh cover).
- **Species** (GPU layers of ADR 0033, no new layer, no CPU plan): the shrub layer got three habitats (`RIPARIAN_*` shrub habitats, chance 0.2 / 0.2 / 0.18 per 2.5 m cell) and two kinds, `ALDER` (7-12 m) and `TALL_WILLOW` (5-9 m), both drawn with the `alder` tree model (LOD0 mesh to 60 m, impostor atlas row beyond, the existing hand-over band) tinted dark green / silvery. Shares per zone: NEAR 55 % tall willow, 20 % willow scrub, 15 % alder, 10 % hazel / low bush; MID 50 % alder, 20 % tall willow, 15 % hazel, 10 % willow scrub; OUTER 45 % hazel, 20 % alder, 20 % low bush, 15 % willow scrub. `pick_kind` takes a second share table (`TREE_SHARES`, kinds 4 and 5), uniforms are `kind_shares[10]`, `tree_shares[10]`, `kind_heights[6]`, `kind_source[6]`, `source_sizes[12]`. The alder model's surface is added to a near chunk's shared mesh only where the chunk has riparian texels (as the juniper only on heath), so the 3 sources x every cell trap does not apply elsewhere. Reeds are the grass layer's `REED` card in the NEAR zone only, where the lattice slope is <= tan 10 degrees (`REED_MAX_SLOPE`), `bank_reeds` chance; they show within the grass ring (40 m), as every grass clump.
- **Fields stop at the belt** (`VegetationMasks.clear_parcels`, called from `MapView` through `RealScaleVegetation.clip_parcels` right after the parcels are baked): the ParcelMap pixels under belt texels are erased (only texels whose cover can carry a parcel, only blocks of 16 texels that hold belt). Cost on Suwalki: ~1.1 s for the whole mask build on the worker (was ~0.8 s), the clip itself a few ms. The CPU planners that read the hex-line index (`FeatureRibbonPlanner.clearance_index`: legacy trees / rocks / grass on balanced) were left alone: under `true` the shrubs, grass and forest are the GPU layers, and the belt does not need them.
- **GDScript reference and tests** (`tests/unit/test_riparian_belt.gd`, 14): width ranges by class and noise, field halving, zone limits, stream belt 5-10 m (+ pad + texel) and zone order outward, river belt 15-40 m, field side narrower than the open side and no belt over built-up land, lake keep-off / island land / island shore belt, data bridge keep-off, determinism, parcels erased exactly under belt texels, species shares per zone and heights in metres, nothing on water / bridge over every shrub of the fixture (cross-checked with `WaterNetwork.surface_at`), reeds only in NEAR and on flat ground. `test_vegetation_hash` / `test_grass_rules` check the new shader constants against the GDScript ones; `test_real_scale_suwalki` checks the belt on the real map (all three zones present, fewer than 3 % of belt texels still read a parcel - the sliver is ParcelMap's exact real-edge lookup 1.5 px beyond an edge line) and that the threaded mask build equals `from_map` with the network.
- **Screenshots** (Windows GPU, Radeon RX 580, HIGH, `suwalki_battle`, `true` preset). Default camera (`.screenshots/g_default.png`): lakes read blue as before; the belt around them is a thin dark rim, the streams (3 m wide, the only reaches inside the map: the 40 m-class river lies outside it) are not visible from this height - they are 3 m wide and their 5-10 m belt is below a pixel. Mid camera on a stream (`SCREENSHOT_FOCUS=13.6,6.45,0,1.2`, `g_stream_mid.png`): a belt of alders and willows with a green meadow strip winds through the fields; the yellow / brown fields end at its stair-stepped outer edge (4 m texels). Close camera (`...,30,0.3`, `g_stream_close.png`): tall dark alders and silvery willows 5-12 m high stand in a 10-20 m band with hazel scrub and low bushes at its foot, reeds are not visible there (the stream sits under the trees, grass kinds are rolled per cell); some narrow tan strips of field cover remain inside the green belt ground (the terrain shader draws the cover colour where a parcel was erased).
- **FPS** (`SCREENSHOT_MEASURE_FRAMES=300`, uncapped, HIGH): default view 8.79 ms avg (114 FPS, GPU 8.29 ms, 1413 draws, 1078 k tris; the 223e figure was 8.99 ms) - the shrub layers are off at that height. Worst case, camera at 0.5 units on the stream belt: 14.13 ms (71 FPS, 7.1 M tris) with the belt against 12.48 ms (80 FPS, 5.7 M tris) without it (the same run with the network switched off): +1.65 ms, 60 FPS kept.
- **Deviations / limits**: (1) Buildings are not moved: the belt stops at built-up cover (keep-off), but OSM buildings that stand on non-urban cover next to the water are not pushed back (they are map data placed by their own planner). (2) The belt edge and zones are 4 m texel steps (`VegetationMasks.TEXEL_M`), visible as a stair-stepped field edge from close up; a finer distance texture would need a second mask. (3) Reeds only within the grass ring (40 m) and only as the existing REED card. (4) Reeds on "wet" banks use slope, not the bank splat (`WaterBankLook` is per terrain vertex and not readable by the grass shader). (5) The class-2 river of the data lies almost entirely outside the Suwalki map, so the 15-40 m belt is covered by the synthetic test only; the playtest sees stream and lake belts. (6) Alder model LOD0 sits in every near chunk with belt: the close-camera cost above includes it.
