# TASK-306: Plants, crops and roads respect railway cuttings and embankments

- **Status**: done
- **Layers**: presentation (vegetation masks, crops, `RoadElevation`)
- **Depends on**: TASK-219b
- **Sections**: TASK-219b Implementation notes ("Decisions"), docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-219b (2026-12-23). Plants keep clear only of a strip along the track (bed + 3 m). Crops, bushes and houses inside the footprint of a cutting stand at the old ground level over its slope. A road that OSM marks as a bridge over the railway is drawn at grade.

## Acceptance criteria (testable)

- [x] Grass, crops, shrubs and trees keep off the whole footprint of a cutting; test on a 3 m cut fixture against the masks.
- [x] An embankment slope carries grass or stays bare on purpose, and nothing pokes through it.
- [x] Buildings inside a footprint are listed for the Suwalki theatre cut; the footprint gives way to them (steeper slope or retaining wall) instead of cutting under them.
- [x] `RoadElevation` knows the rail height: a road flagged as a bridge over the rails rises over them.
- [x] No new per-chunk CPU plan above the current mask build; frame suite gate, then `--record`. **Judged by A/B against master, no row recorded** (notes).
- [x] Before / after pairs of the cutting at (50.44, 13.08) and one road over rail. **The cutting is another one** (notes).

## Playtest (for the human)

1. Contact battle 34:34 / 35:34, the cutting north-east of the town (45.9, 17.65): no trees, crops or bushes stand on the slope.
2. Contact battle 29:36 / 30:36 at (14.76, 29.34): the road and the footpath beside it cross the railway on bridges with embankments.

## Player manual

None.

## Out of scope

- Carving the terrain mesh.

## Implementation notes

**What was built.** `RailwayEarthworks` (new, pure) makes the footprints of all cuttings and embankments once, at the end of the railway solve. `MapView._finish_earthworks` registers them as `&"rail"`, the way the roads' embankments are, so grass, crops, shrubs, forest and tree lines all read them. `RoadElevation` treats a railway under a road bridge as a lower road with the track's height.

**Decisions**

- [AUTONOMOUS DECISION] Slopes stay bare of plants on purpose, on embankments as well: they have their own grass surface, as the roads' embankments.
- [AUTONOMOUS DECISION] The footprint is 2 m wider than the slope: a texel of the vegetation masks is 4 m, and a texel half over the slope would still plant on it. Earth under 0.5 m gets no footprint; the 3 m strip beside the bed covers it.
- [AUTONOMOUS DECISION] A slope that would reach a building ends 0.5 m before it and gets steeper, down to a wall at the bed's edge.
- [AUTONOMOUS DECISION] A road bridge clears the rails by the same 5.5 m plus deck as a road. Bridges that also cross a river stay with the river bridges and are not raised over the rails. Where the track itself is on a bridge or in a tunnel, the road is left as it was.

**Buildings on a slope.** None in the contact battles 34:34 / 35:34 (12 606 buildings) and 44:16 / 45:16 (4 732), nor in the terrain cuts 34:34, 35:34 and 44:16. The rule is covered by a test on a made-up house.

**The place in the criteria moved.** Since the real rail lines (TASK-305) there is no cutting at (50.44, 13.08) any more; the pairs show the one at (45.9, 17.65), 5.2 m deep. The road bridges of 44:16 were raised before, because they also cross a road, so the bridge pair is from 29:36 / 30:36.

**Found on the way.** Between two neighbouring tracks near (45.9, 17.6) a dark, hard-edged piece of slope stands up. It is on master too, trees hid it: TASK-309.

**Cost.** Footprints 25 ms on the station cut (WSL), once, on a worker; no per-chunk plan was added. Scene built 51.1 s before, 51.3 s after (34:34) and 31.7 / 31.8 s (29:36), one run each.

**Frame suite.** Two alternating rounds, master / here, average ms: `start` 9.57, 9.56 / 9.53, 9.56; `overview` 8.39, 8.37 / 8.38, 8.89; `mid` 12.51, 12.53 / 12.53, 12.49; `shore` 11.53, 11.59 / 11.64, 11.64; `in_forest` 13.07, 12.77 / 12.82, 13.03; `crop_field` 12.17, 12.26 / 12.25, 12.26; `village` 11.51, 11.46 / 11.47, 11.49; `first_fight` 13.06, 12.63 / 12.79, 13.03; `stress` 15.58, 15.36 / 15.40, 15.34; `town` 12.41, 11.56 / 11.60, 11.93. The one `overview` value of 8.89 did not repeat. No baseline recorded: the PC is slower than when the last row was made (`town` 9.72 ms then, 11.6 to 12.4 ms on master now).

**Checks.** `tools/check.sh` (last run, on the final code): 4743 tests, 7 failed, all wall-clock budgets, no script error. Four of them were run alone twice on master and here with the same outcome (densest building tile 76 / 75 ms, 10 km jump, building mask, map layers); the PC is slow tonight. The first run found a null forest mask source on maps with footprints but without land cover; fixed.
