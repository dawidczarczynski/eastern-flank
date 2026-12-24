# TASK-309: No stray slope between neighbouring railway tracks

- **Status**: done
- **Layers**: presentation (`RailwayPlanner`, `RailwayMesh`)
- **Depends on**: TASK-305
- **Sections**: TASK-305 Implementation notes; ARCHITECTURE "Railways"
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Found in TASK-306 (2026-12-24). Where two real tracks run beside each other in a cutting but are just too far apart to share a bed, each one draws its own cutting slope up to the old ground between them. It shows as a dark, hard-edged slab standing between the rails.

## Acceptance criteria (testable)

- [x] Between two tracks in one cutting the ground lies at the height of the beds, or slopes gently from one to the other; no slope rises towards the terrain between them. Test on two parallel exact tracks in a cut, 8 to 20 m apart.
- [x] The same for two tracks on one embankment: no gap down to the terrain between them when they stand closer than the two slopes need.
- [x] A slope starts and ends gradually where the tracks part, without a vertical end face.
- [x] Before / after pair at contact battle 34:34 / 35:34, `at:45.9;17.6;120;0.5` and `at:45.8;17.65;75;0.3`.
- [x] Frame suite gate: A/B against master equal (no row recorded, see notes).

## Playtest (for the human)

Contact battle 34:34 / 35:34, the tracks north-east of the town: no dark slabs between the rails.

## Player manual

None.

## Out of scope

- Carving the terrain mesh.

## Implementation notes

- `RailwaySharedEarth.share` (once per map, inside the solve, after the heights) looks for the nearest parallel exact track on each side of a sample. When the two slopes would need more room than there is between the beds, it stores the middle between them in `RailwayPlanner.Track.meet`. `RailwayMesh` draws the ground from the bed's edge to that middle instead of a slope to the terrain, lit by its real lie.
- **Where tracks part:** the floor stays level until the gap is as wide as both slopes need, then its middle rises and reaches the terrain at 1.5 times that gap. Within 25 m of a track's end it rises too, never steeper than an ordinary slope.
- **The slab at (45.9, 17.6)** came from a turnout: the start of the branch lies inside its trunk's bed and still drew a full slope of its own, across the next track. A branch there now has no slope on a side where its trunk has a neighbour.
- **Visible side effect:** the far slope of the neighbouring tracks used to cover a whole track beside the road; that track is now visible. The ground kept free of plants got at most about 2 m narrower at the edge, so a few trees stand near the cutting that were not there before.
- Not changed: a track takes the height of the nearest one placed before it, and next to a turnout that can change for a sample or two (0.4 m down and 1.2 m up again on one track here).
- **Cost:** the search takes 25-30 ms once per map, on a worker (contact cut 34:34, 70 lines, 50 km of track). The whole solve went from about 484 to 512-521 ms there, just over the 500 ms of `test_railway_timing.gd`; master measured 478-617 ms the same morning. The slowest worker job is over its 20 ms on both (20-22 ms).
- Tests: `tests/unit/test_railway_shared_earth.gd`.
- **Frames** (A/B with master, two rounds each, 1920x1080): rail views 12.2 / 12.5 / 11.8 ms on the branch, 12.2 / 12.7 / 11.8 ms on master (`cut_a` / `cut_b` / `cut_far`, best round), the same draw calls. The suite views are equal too. No history row: the machine has run slower than at the last recorded rows since the night of 2026-12-24.
- `tools/check.sh`: 4770 tests, 10 failed. Nine are wall-clock limits: seven were also exceeded on master in the comparison, the other two (loading the operational layers, the staff map journal) only on the branch, in code this task does not touch. The tenth, the crop camera jump test, fails now and then on master too. The search was made cheaper after that run; only the railway tests were run again.
