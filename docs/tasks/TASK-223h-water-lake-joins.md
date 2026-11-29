# TASK-223h: Water network (8): rivers join lakes – inflows / outflows in the data and the network, orphan-end validator

- **Status**: to playtest
- **Layers**: tools (importer) + core (`WaterProfile`, `WaterValidator`)
- **Depends on**: TASK-223c
- **Sections**: ADR 0034 decisions 1-2; docs/TOOLS.md `import_map.py --water`
- **Model**: opus
- **Tags**: battle-look

## Goal

Rivers flow into and out of lakes the way they do on the ground, at the lake's level, so the water reads as one system and 223d / 223e can shape and draw the mouths.

## Acceptance criteria (testable)

- [x] Importer keeps every `stream` / `ditch` way (named or not) that touches or comes within 30 m of a kept water polygon or a kept reach (lake outlets are usually unnamed); Python test on a fixture.
- [x] A reach end within `lake_snap_m` (data, ~100 m) of a still body, with no reach join, is extended along its direction (or the shortest path) to the shore and gets an INFLOW / OUTFLOW junction pinned to the lake level; `WaterNetworkSettings` value, unit test.
- [x] A reach that runs through a lake in OSM (line across the polygon) is split at the shores: no surface inside the lake other than its level (test).
- [x] New `WaterValidator` rule `orphan_end`: a reach end within `lake_snap_m` of a lake but not joined, or more than 1 m above / below the lake level there; listed by `tools/water_report.sh` and the Water errors overlay.
- [x] Suwalki (`suwalki` and `suwalki_theatre --region=47:45`): `orphan_end` 0, all other rules still 0, the count of INFLOW / OUTFLOW junctions written in the notes (today 0); Czarna Hancza's start no longer 16 m above lake 0.
- [x] Re-import of `data/maps/suwalki.tres` (and the layer chunks if the importer changed) with the commands in data/maps/CREDITS.

## Playtest (for the human)

1. Devtools → Water errors on, battle on Suwałki and terrain viewer 47,45: no pillars.
2. Find a lake with an outlet stream (named in the notes): the stream leaves the lake at the lake's level, no step.

## Player manual

None.

## Out of scope

- How the mouth is drawn (223e: fade into the lake; 223j: mouth flare).

## Implementation notes

Implemented 2026-11-29 (not committed; status left to the caller).

**Cause found**: the gaps of 175-300 m between reach ends and lakes on Suwałki were not only unnamed outlets: `tunnel=culvert` ways were dropped, so every road over a stream cut the reach in two and the piece next to the lake disappeared or stood alone (Czarna Hańcza leaves Lake Hańcza through two culverts; the Udziejek outlet into the Jacznówka has one; the Jacznówka itself ends on the Szeszupa, a confluence, not a lake).

**Importer** (`tools/import_map_water.py`):
- an unnamed stream / ditch is kept when within `KEEP_NEAR_WATER_M` 30 m of a kept water polygon or a kept named / wide / river way (one pass, not transitive);
- deviation: a `tunnel=culvert` way up to `CULVERT_MAX_M` 50 m stays part of its waterway (longer culverts and other tunnels still dropped);
- deviation: a reach is trimmed to its first / last vertex within `TRIM_MARGIN_M` 2 km of the map (joined through culverts the Czarna Hańcza ran 111 km; 2 km so it still starts at Lake Hańcza, 1.8 km off the map);
- deviation: chord widths come from river-area polygons only (a vertex on a lake shore took the lake's chord, 1 m, and gave a width_jump).
- Python tests in `WaterTest` (fixture ways 9, 10, 12-17); fixtures re-made.

**Network** (new `WaterJoins`, run in `WaterNetwork.build` before the profile; `WaterNetwork.nearest_body`):
- split at shores: every shore crossing gets a vertex, the parts inside lakes go, pieces under 1 m dropped (under 20 m when they leave and re-enter the same lake: a notch);
- snap: an end with no reach within `join_m` and a lake within `lake_snap_m` 100 m (data) is extended straight ahead if that hits the lake no farther than twice the shortest way, else the shortest way, onto the shore; `WaterProfile._lake_near` now finds a lake whose shore the end lies on (0.5 m);
- `max_lake_raise_m` 8 m (data): a lake whose outflow the solve forces above the lake (the water it drains into lies higher; the DEM shore level is rough) is raised to it and the surface solved again (up to 8 rounds; counted in `adjusted_lakes`). Needed for Udziejek (lake 31): importer level 154.4 m, its outlet joins the Jacznówka at 159.75 m; HexDem along its shore is 157-164 m, so the raised 159.75 m fits the game's ground better.
- `WaterValidator` rule `orphan_end` (`LAKE_SNAP_M` 100, `ORPHAN_SHORE_M` 1, `ORPHAN_STEP_M` 1) at both ends, confluences excluded; `WaterSample.lake_near` filled by `WaterNetwork.to_sample`. `tools/water_report.sh` lists it (loops over RULES). The Water errors overlay draws it generically but `WaterErrorOverlay.COLOURS` has no entry, so its pillars are white (like bridge_short) - presentation-engineer to add a colour.
- Two profile fixes the denser Suwałki network needed (test_water_surfaces' junction seam test failed on the new data): (1) `_start_source` no longer makes a reach "leave" another when a third reach ends at its start (it continues that one: a 6 m ditch-class piece of the Szeszupa was a side arm of the next piece); (2) `link_step_m` 0.08 m (data): a link between two reaches whose end would lie higher than its start (DEM noise, a 44 m ditch between two Szeszupa ditches 0.155 m apart) ends up to 0.08 m below the reach it joins, so the step left at its start is smaller (0.075 m) - before, all of it stayed at the start, which no rule checks.
- An existing test changed: the short link between two lakes is now 265 m shore to shore (was 350 m vertex to vertex).

**Numbers** (tools/water_report.sh, all rules incl. orphan_end 0 on both):
- `suwalki`: 24 reaches (was 10), 21 confluences, **3 INFLOW, 5 OUTFLOW** (was 0 / 0). Czarna Hańcza now leaves Lake Hańcza as an outflow at 229.0 m (was a free start at 245.27 m, 16 m above). Lake with an outlet for the playtest: Udziejek (world ~27.9, 1.7): its unnamed outlet runs west through a culvert into the Jacznówka at 159.75 m.
- `suwalki_theatre --region=47:45`: 8 reaches, 2 confluences, **1 INFLOW, 1 OUTFLOW** (a 47 m OSM canal that leaves and re-enters lake 3 along its shore).

**Re-imports** (commands in data/maps/CREDITS, offline): `suwalki.tres` (24 reaches, 30.7 km), `suwalki_theatre.tres` (275 reaches, was 230: culverts), the tactical layer (~40 min with --colour; 1858 reaches, was 3297; only the water of 119 chunks changed).
