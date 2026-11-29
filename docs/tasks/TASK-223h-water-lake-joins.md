# TASK-223h: Water network (8): rivers join lakes – inflows / outflows in the data and the network, orphan-end validator

- **Status**: ready
- **Layers**: tools (importer) + core (`WaterProfile`, `WaterValidator`)
- **Depends on**: TASK-223c
- **Sections**: ADR 0034 decisions 1-2; docs/TOOLS.md `import_map.py --water`
- **Model**: opus
- **Tags**: battle-look

## Goal

Rivers flow into and out of lakes the way they do on the ground, at the lake's level, so the water reads as one system and 223d / 223e can shape and draw the mouths.

## Acceptance criteria (testable)

- [ ] Importer keeps every `stream` / `ditch` way (named or not) that touches or comes within 30 m of a kept water polygon or a kept reach (lake outlets are usually unnamed); Python test on a fixture.
- [ ] A reach end within `lake_snap_m` (data, ~100 m) of a still body, with no reach join, is extended along its direction (or the shortest path) to the shore and gets an INFLOW / OUTFLOW junction pinned to the lake level; `WaterNetworkSettings` value, unit test.
- [ ] A reach that runs through a lake in OSM (line across the polygon) is split at the shores: no surface inside the lake other than its level (test).
- [ ] New `WaterValidator` rule `orphan_end`: a reach end within `lake_snap_m` of a lake but not joined, or more than 1 m above / below the lake level there; listed by `tools/water_report.sh` and the Water errors overlay.
- [ ] Suwalki (`suwalki` and `suwalki_theatre --region=47:45`): `orphan_end` 0, all other rules still 0, the count of INFLOW / OUTFLOW junctions written in the notes (today 0); Czarna Hancza's start no longer 16 m above lake 0.
- [ ] Re-import of `data/maps/suwalki.tres` (and the layer chunks if the importer changed) with the commands in data/maps/CREDITS.

## Playtest (for the human)

1. Devtools → Water errors on, battle on Suwałki and terrain viewer 47,45: no pillars.
2. Find a lake with an outlet stream (named in the notes): the stream leaves the lake at the lake's level, no step.

## Player manual

None.

## Out of scope

- How the mouth is drawn (223e: fade into the lake; 223j: mouth flare).

## Implementation notes

_Filled in by the agent when done._
