# TASK-305: Real railway lines from the importer instead of courses rebuilt from hex links

- **Status**: ready
- **Layers**: tools (importer), core (map data), presentation (`RailLines`)
- **Depends on**: TASK-219b
- **Sections**: TASK-219b Implementation notes ("Data limit"), TASK-299 Implementation notes (rail import), ARCHITECTURE "Terrain rendering" bullet "Railways"
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-219b (2026-12-23). The map data stores railways as links between hexes, so the drawn course is rebuilt. Against OSM the main-line error is 8.9 m median, 34 m at p90 and 61 m at p99: a track can run through a building or beside its real bridge, yards are one or two tracks, and a 30 m underpass can become a 250-480 m tunnel. The raw OSM data is already in the local cache, so no download is needed.

## Acceptance criteria (testable)

- [ ] The importer stores rail polylines (simplified, tolerance about 1 m) per chunk with class, track count and bridge / tunnel spans, in the same way as the real road polylines; the hex links stay for the game rules and the terrain panel.
- [ ] `RailLines` uses the polylines where a map has them and the rebuilt course otherwise; `RailProfile`, `RailwayPlanner` and `Railways` keep their interfaces.
- [ ] Against the OSM lines the drawn centre line is within 2 m at p99 (same comparison as TASK-219b).
- [ ] Bridges and tunnels are as long as their OSM spans; no main line crosses a building footprint in the Suwalki theatre cut, or each case is listed with its reason.
- [ ] Line planning costs no more than TASK-219b's (40 ms once per map, 9 ms a chunk on average).
- [ ] Before / after pairs of the station, a bridge and a tunnel; frame suite gate, then `--record`.

## Playtest (for the human)

Contact battle 34:34 / 35:34: the tracks run between the buildings of the Suwalki station, not through them.

## Player manual

None.

## Out of scope

- Turnouts with points, catenary, trains.

## Implementation notes

_Filled in by the agent when done._
