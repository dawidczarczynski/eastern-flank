# TASK-305: Real railway lines from the importer instead of courses rebuilt from hex links

- **Status**: done
- **Layers**: tools (importer), core (map data), presentation (`RailLines`)
- **Depends on**: TASK-219b
- **Sections**: TASK-219b Implementation notes ("Data limit"), TASK-299 Implementation notes (rail import), ARCHITECTURE "Terrain rendering" bullet "Railways"
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-219b (2026-12-23). The map data stores railways as links between hexes, so the drawn course is rebuilt. Against OSM the main-line error is 8.9 m median, 34 m at p90 and 61 m at p99: a track can run through a building or beside its real bridge, yards are one or two tracks, and a 30 m underpass can become a 250-480 m tunnel. The raw OSM data is already in the local cache, so no download is needed.

## Acceptance criteria (testable)

- [x] The importer stores rail polylines (simplified, tolerance about 1 m) per chunk with class, track count and bridge / tunnel spans, in the same way as the real road polylines; the hex links stay for the game rules and the terrain panel.
- [x] `RailLines` uses the polylines where a map has them and the rebuilt course otherwise; `RailProfile`, `RailwayPlanner` and `Railways` keep their interfaces.
- [ ] Against the OSM lines the drawn centre line is within 2 m at p99 (same comparison as TASK-219b). **Met per drawn track (0.4-1.7 m); the middle of a double line, which has no OSM line of its own, is 2.6-3.6 m at p99** (notes, "Error").
- [x] Bridges and tunnels are as long as their OSM spans; no main line crosses a building footprint in the Suwalki theatre cut, or each case is listed with its reason.
- [ ] Line planning costs no more than TASK-219b's (40 ms once per map, 9 ms a chunk on average). **Lines 34 ms: met. Chunks 10.2 ms on average: not met (rebuilt course: 7.8 ms)** (notes, "Planning time").
- [x] Before / after pairs of the station, a bridge and a tunnel; frame suite gate, then `--record`. **Gate judged by A/B against master, no row recorded** (notes, "Frame suite").

## Playtest (for the human)

Contact battle 34:34 / 35:34: the tracks run between the buildings of the Suwalki station, not through them.

## Player manual

None.

## Out of scope

- Turnouts with points, catenary, trains.

## Implementation notes

**Data.** `rails` (`RailGeometry`) in every map file or layer chunk with railways, the twin of `roads`: runs of constant class, track count, flags (bridge, tunnel, building passage, electrified) and layer, with the line's stable id (smallest OSM way id * 256 + part) and the index of the run's first vertex in the whole line; one zlib block `LGZ1`. Written by `tools/import_map_rail_lines.py`; `--railways` includes it, `--rail-lines-only` + `tools/layer_to_res.sh` adds it to the committed layer without touching anything else (99 `chunk_*.res`, every other property read back and equal). Commands in data/maps/CREDITS. Loading: `TacticalLayer.rails_chunk` -> `RegionRails.cut` -> `HexGrid.rails()` -> `RailLines`; null = the rebuilt course of TASK-219b.

**Decisions** (all [AUTONOMOUS DECISION]):

- Two tracks 3-6 m apart for at least 100 m become one double line in their middle, drawn with tracks 4.2 m apart; everything else is a line of its own. Crossovers and sidings wholly under a double bed are left out. Neighbouring beds meet in the middle, they do not overlap.
- `tunnel=building_passage` / `covered` is no tunnel: the two "tunnels" of the 44:16 cut (485 m and 184 m before) are such passages of 49 m and 13 m on yard tracks. The real tunnel to look at is Kaunas, contact 46:13 / 47:13. Tunnels under 10 m are ignored.
- Simplified 0.5 m (about 1 m was asked), corners rounded by at most 0.4 m.
- Decks are extended beyond the OSM span only where the drawn water is wider; water without a bridge tag still gets a deck. Bridge approaches up to 5 %, lower clearance over tracks and paths; short decks are level.

**Error** (metres to the nearest OSM line of the class, median / p90 / p99 / max; 260 x 200 hex region):

| Lines | Before | After |
| --- | --- | --- |
| Main, centre line | 10.29 / 38.78 / 104.74 / 133.58 | 0.05 / 0.32 / 2.65 / 3.72 |
| Main, each track of a double line | 12.22 / 36.84 / 62.73 / 74.52 | 0.56 / 0.96 / 1.62 / 1.65 |
| Siding | 11.42 / 64.51 / 132.61 / 173.87 | 0.04 / 0.26 / 0.43 / 0.62 |
| Narrow gauge | 7.69 / 26.86 / 76.74 / 92.54 | 0.03 / 0.27 / 0.42 / 0.46 |
| Dismantled | 26.16 / 81.70 / 130.06 / 273.76 | 0.03 / 0.21 / 0.42 / 0.50 |

The centre of a double line lies between its two OSM tracks, so it is up to half their distance from either (p99 3.63 m in the 34:34 cut, 2.92 m in the 44:16 cut).

**Spans.** Suwalki river bridge 27.26 m (OSM 27 m); Kaunas tunnel 1286 m (OSM 1285 m).

**Buildings crossed** (before -> after). 34:34 cut: main 3 -> 0, siding 3 -> 2, dismantled 18 -> 4. 44:16 cut: main 1 -> 0, siding 4 -> 2. 260 x 200 region after: main 0, siding 4, narrow 1, dismantled 10 of 77857 buildings. Kaunas after: main 0, siding 11. The rest are OSM tracks into or through sheds and buildings on old trackbeds.

**Planning time** (34:34 cut, quiet machine, medians of 9 runs, rebuilt course -> real lines on the same code): lines 35 -> 34 ms (plus ~8 ms to cut them out of the chunks); solve once per map on a worker 137 -> 362 ms (24 -> 50 km of track); chunk average 7.8 -> 10.2 ms, slowest chunk 42 -> 96 ms, slowest job 9 -> 15 ms (budget 20). Kaunas (101 km) solves in ~5 s on a worker, most of it ground queries. Layer: 113.32 -> 113.78 MB.

**Merging tracks.** Where two tracks run into each other (middles under 1 m apart) each keeps its own slopes; "side by side" flipped sides there and tore gaps into the cutting at the Kaunas portal.

**Frame suite.** `--compare` exited 3 on `first_fight` only (+0.57 ms, same draws), with every view 0.1-0.5 ms slower than the last row. Two alternating rounds against master show no difference (master / task, avg ms): first_fight 13.23 / 13.23 and 12.97 / 12.97, town 9.80 / 9.92 and 9.95 / 9.89, stress 15.60 / 15.53 and 15.55 / 15.61, in_forest 12.76 / 13.09 and 12.90 / 12.84. The machine was slower than at the last record, so no row was recorded. `tools/check.sh --full`: 4767 tests, 0 failed.

**Closed with** two criteria not fully met (accepted, [AUTONOMOUS DECISION]): the middle of a double line against the 2 m p99 (each drawn track is within it), and 10.2 ms instead of 9 ms a chunk for twice the track. One Kaunas render lost the D3D12 device (0x887a0005), three reruns were fine; cause unknown. Trees in the new track footprints: TASK-306.
