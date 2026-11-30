# TASK-229: Mouths – funnel bays, rounded shores, colour blend and marsh where a reach meets a lake

- **Status**: to playtest
- **Layers**: core (`WaterMouths`, `WaterNetwork.Mouth`, `WaterNetworkSettings`, `WaterTerrain.drawn_height_at`), presentation (`WaterField` mouth raster, `WaterSurfaces`, `water_surface.gdshader`, `terrain.gdshader`, `ShoreField`, `VegetationMasks`, forest mask, `TreeFeatures`, shrub rules), data (`water_network.tres`, `water_look.tres`)
- **Depends on**: TASK-223e, TASK-223h, TASK-223j, TASK-223k
- **Sections**: ADR 0034 (addendum 2026-11-30, mouths)
- **Model**: opus
- **Tags**: battle-look

## Goal

Playtest 2026-11-30 (terrain viewer 36, 35): where a narrow canal / stream enters a lake the water looked wrong – a straight dark strip with a hard end at the lake's shore, sharp corners, a different colour cut off at the shoreline. A mouth (into or out of a lake) gets its own rules: a funnel that widens towards the lake, a smooth rounded shoreline, a smooth colour transition, and marsh with reeds round it.

## Acceptance criteria (testable)

- [x] Every reach end on a lake (inflow and outflow) has a mouth on the network; the lake polygon gets a funnel bay along the reach's last `mouth_funnel_widths` widths (min `mouth_funnel_min_m`, at most `mouth_funnel_max_share` of the reach), as wide as the reach at its tip and widening like a trumpet to `mouth_share` x the width at the shore (test_water_mouths).
- [x] The corners between the bay and the shore are rounded (local morphological closing with radius `mouth_fillet_share` x the mouth half width); the shore away from the mouth is untouched; the lake stays one ring; deterministic (test_water_mouths).
- [x] The reach strip and the lake mesh blend their colour, sky and glint from the reach's to the lake's along the funnel (per-vertex share on the strip, `WaterField` mouth raster on the lake and the ground's painted water); the strip fades out into the lake from the funnel's middle, also at an outflow.
- [x] A narrow channel lifted to its surface on the near mesh is never lifted above the lake's level in a bay (test_water_carve).
- [x] Reeds stand in the bay's shallows but not in the reach's channel (ShoreField keeps the channel open).
- [x] Marsh round a mouth: wet sedge / mud ground (terrain shader), BANK habitat (reeds, bank scrub, no alder carr), no forest and no open-country trees in its open core.

## Playtest (for the human)

Terrain viewer, hex 36, 35 (the canal at the east shore of the big lake, the spot of the playtest screenshot), and any stream into a lake:
1. The canal widens into the lake like a funnel; both shore corners are rounded, no sharp angle.
2. The canal's water turns into the lake's colour along the funnel – no hard colour edge at the shoreline; no dark strip ending at the lake.
3. The canal's water stays visible through the reeds (an open channel), reeds line the bay's sides.
4. Round the mouth: olive-green / muddy marsh ground with reeds, the forest set back, no alders right at the water.
5. Elsewhere lakes, rivers and forests look as before.

## Player manual

none (look only)

## Out of scope

- Confluences of two reaches (a stream into a river): they keep the TASK-223j flare.
- Mouths into river-area polygons (no lake mesh there).

## Implementation notes

- Core: `src/core/water_mouths.gd` (`shape`, `lake_share`, `reach_lake_share`, `marsh_at` / `marsh_of`), `WaterNetwork.Mouth` + `mouths`, body index rebuilt after the bays; numbers in `WaterNetworkSettings` / `data/map/water_network.tres` (funnel 5 widths, min 18 m, max 40 % of the reach; mouth 3.5 x; fillet 1.6 x the mouth half width). Design note: the bay is cut into the lake polygon (Clipper merge + local closing), so every consumer of the lake follows it. Flattening the reach surface over the funnel broke `steep_water`; instead `WaterTerrain.drawn_height_at` caps a lifted narrow channel at the lake level inside a lake.
- Presentation: `WaterField` mouth raster (`mouth_image`, `mouth_at`), `WaterSurfaces` (per-vertex share in UV2.y, `mouth_fade`, outflow starts fade too), `water_surface.gdshader` (`blend_*_color`, `mouth_field`), `terrain.gdshader` (lake share of the painted water, marsh ground), `WaterLookSettings.marsh_color / marsh_strength`, `ShoreField._block_channels`, `VegetationMasks._paint_marsh` (BANK), forest mask `_keep_off_marsh`, `TreeFeatures` (no trees in open marsh), shrub rules (no carr on BANK), grass rules (marsh reeds by a lake are lake reeds: `ShoreField.MARSH_REED_ABOVE_M`).
- Tests: `tests/unit/test_water_mouths.gd` (10), updated `test_water_network` (funnel segments lie in the bay), `test_water_carve` (bay edges are lake bed), `test_shore_field` (constant twin).
- Checked in the terrain viewer 36, 35 (screenshots): the canal now widens into the lake with rounded corners, open channel through the reeds, marsh with reeds round the mouth, forest set back. The canal's own strip stays a little more teal than the lake until the funnel.
- Playtest 2 (terrain viewer 35, 40, a 53 m river into a lake): sharp dark-teal wedges and 8 m blocks round the mouth. Causes: an unbounded funnel for wide rivers (172 m long, 187 m mouth) whose raster painted river colour on the lake beside the funnel; and the coarse 36 m mesh standing above the lake in the bay's corners, where the ground's painted lake (no sky mirror) showed instead of the lake mesh. Fixes: `mouth_funnel_max_m` / `mouth_extra_max_m`, lake share 1 off the funnel (`funnel_half`), sky emission on the painted water (terrain.gdshader), low lake shore beside a river bank (`WaterTerrain._shape`). Two tests added (bounded funnel, lake colour beside the funnel).
- Playtest 3 (35, 40, low view from the lake): a glossy stepped block at the mouth and bare brown strips. Fixed by mechanism, not locally: the bay of lake 13 reached into a river area (level 1.3 m lower) and floated over it, so bays are clipped by every other body; `WaterTerrain._lake` decided inside / outside by the nearest edge of any body, so it is per body now (water of any body wins, lowest bed); river areas are painted as river water over their whole outline. Checked with a top-down diagnostic over every mouth of three cuts (35,40; 36,35; 30,30): no ground above a lake inside it, no bare carved bed. Tests: bay never in another lake, ground below the level inside touching / overlapping lakes (fails on the old `_lake`), river area painted beyond its reach.
- Playtest 4 (35, 40, a block in the middle of a lake, not a mouth) and the data question: (a) `WaterTerrain._lake` ignored the body a shore cell lies in when only another body's far edge was indexed there (bounding-box registration of long straight edges) – the ground stayed the raw DEM, 4 m above the lake; fixed (the cell's body always counts), test reproduces the 870-point block on the old code. (b) Water data normalisation `WaterNormalize` (src/core/water_normalize.gd, 6 tests) runs in every `WaterNetwork.build`: overlapping lakes merged, overlapping river areas merged, river areas cut by lakes. Full-cut scans (every 20 m in every lake, and every river area): 35,40 – 0 points of ground above a lake, 0 bare river-area bed.
- Follow-up: 23 self-crossing rings in the raw OSM data (theatre) – a safe resolver (not a Clipper offset, which exploded) and a validator rule.
- Follow-up candidate: the same funnel / fillet for a stream joining a wider river (confluence).
