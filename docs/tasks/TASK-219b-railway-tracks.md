# TASK-219b: Railways (2/3) – track bed, sleepers, rails, embankments, bridges, tunnels

- **Status**: done
- **Layers**: presentation (`RailwayPlanner` next to `FeatureRibbonPlanner`, `Railways` drawer, `assets/shaders/rail.gdshader`) + data (`data/` Resource with widths per class)
- **Depends on**: TASK-219a, TASK-134 (terrain LOD, exact surface), TASK-108c (bridge machinery); soft: TASK-202
- **Sections**: ARCHITECTURE "Terrain rendering" (ribbons), "River water and bridges"; code (grep CODEMAP): `FeatureRibbonPlanner`, `FeatureRibbons`, `bridge_sites.gd`, `bridges.gd`, `MapScale`
- **Model**: opus (smoothed gradient profile, cut / embankment geometry)
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Railway lines are drawn at real scale: a gravel ballast bed with sleepers and two steel rails (single or double track, sidings), running as flat as real railways do – on embankments over dips, in cuttings through rises – with bridges over rivers and roads and tunnel portals. `true` preset only; `balanced` / default unchanged.

## Decisions / assumptions

- **[ASSUMPTION]** Widths (metres, in `data/`): standard gauge 1.435 between rail heads, sleepers 2.6 m long every 0.6 m, ballast bed 4.2 m wide (6 m shoulder on main lines), double track 4.2 m centre spacing, siding / yard like single. Tram / light rail: embedded rails with a 3 m paved strip. Dismantled (class 7): only a grassy embankment strip, no rails.
- **[ASSUMPTION]** Profile: the centre line height is a low-pass smoothed terrain profile (window ~80 m, max gradient 2.5 % main / 4 % others, clamped to the terrain by ≤ 6 m of fill or cut). Embankment shoulders and cutting slopes (1:1.5) blend into the terrain over the verge; the terrain itself is not carved (the mesh covers the cut and the shoulder mesh hides the seam). Bridges (flag) reuse the span machinery; a line over a road or river keeps its smoothed height, and the road ribbon under it is unchanged. Tunnels (flag): ribbon and bed end in a concrete portal; underground part is not drawn.
- Rails and sleepers are drawn by shader on one ribbon (same approach as road ruts: a texture / procedural pattern in metres), not as per-sleeper geometry; rail head highlights only close up. One material per class family, no per-instance geometry; frame time within 0.3 ms.
- Crossing a road at grade: the road ribbon is lifted by the existing ROAD_LIFT step over the rails; the crossing panels (asphalt across) belong to 219c.

## Acceptance criteria (testable)

- [ ] `data/` Resource with widths per class; planner uses only those numbers (test changes a value, output follows).
- [ ] Planner on a main-line fixture: ballast width 4.2 m (single), double track centres 4.2 m apart, sleepers 0.6 m pitch, gauge 1.435 m, in metres via `MapScale`; a siding is single track with the narrower bed.
- [ ] Gradient: on a 15 % hillside fixture the centre line stays ≤ 2.5 % (main) / 4 % (others) and within 6 m of the terrain; on flat ground it equals the terrain height ± 0.05 m.
- [ ] Embankment and cutting: shoulder / slope geometry meets the terrain with no gap > 0.1 m and no vertex below the terrain edge (fixtures: fill 3 m, cut 3 m).
- [ ] Bridge flag over a river fixture: span and deck follow `bridges.gd`; `bridge_sites` / `bridges` output for river bridges identical before and after; a line crossing a road on a bridge leaves the road ribbon unchanged; at-grade crossing lifts the road by ROAD_LIFT with no coplanar overlap.
- [ ] Tunnel flag: bed ends in a portal at both ends, nothing drawn between.
- [ ] Dismantled class: embankment strip only; no rails.
- [ ] Determinism: same map twice -> identical output. `balanced` preset: planner output for a rail fixture is empty (test); maps without rail data unchanged.
- [ ] Budget on `true` at Suwałki: planning < 20 ms per chunk, ≤ 4 extra draw calls per chunk view, frame time within 0.3 ms of before, 60 FPS kept.
- [ ] Screenshots (Read) of a single line over fields, a cutting, an embankment, a bridge over a river at camera distance 0.4 / 1.2 / 5, compared with the look reference (TASK-190); deviations stated.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

The default Szurpily map has **no railway**; the rails show in battles cut from the theatre map.

1. `tools/run.sh --scene=staff_map --terrain-viewer`, click the hex of Suwałki (column 34, row 34): the bare terrain of that place. As a battle with units: `tools/run.sh --scene=staff_map --debug`, **F9** contact panel, attacker 34:34, defender 35:34. (Still image: `SCREENSHOT_CONTACT=34:34:35:34 SCREENSHOT_SHOTS="at:39.86;26.09;30;0.4" tools/screenshot.sh`.)
2. South-east of the town follow the double track: ballast, sleepers, two rails per track; a road underpass and a river bridge next to each other on one embankment; no gap at the foot of the slope, no flicker on the decks.
3. Follow the single line east out of the town: a level crossing (the road lies over the rails) and a deep cutting through a field. Turn and tilt the camera around the cutting: its near edge must hide the bed naturally, with no ground flickering over the track.
4. Zoom out to about 700 m: the line stays visible as a thin grey line without shimmering.
5. Same with hex 44:16 (contact 44:16 / 45:16): two tunnels with concrete portals.
6. `tools/run.sh --scenario=suwalki_battle`: no railways, everything as before.

## Player manual

docs/MANUAL.md "Roads and rivers": on the true-size scale railways are drawn as lines with ballast, sleepers and rails; purely visual.

## GDD

No rule changes.

## Out of scope

- Infrastructure (TASK-219c); trains and rolling stock; carving the terrain; yards as detailed layouts; rail movement / supply rules.

## Implementation notes

**What was built.** `RailLines` (courses), `RailProfile` (heights), `RailwayPlanner` (decks, tunnels, crossings, joins), `RailwayMesh` (arrays) and the chunk layer `Railways` in `src/presentation/`; `assets/shaders/rail.gdshader`; numbers in `data/visuals/rail_styles.tres` (`RailStyles`, `RailClassStyle`). Structure: ARCHITECTURE "Terrain rendering", bullet "Railways".

**Data limit.** The map data has no rail polylines, only links between hexes (250 m) plus exact points for stations and level crossings. The course is rebuilt from them as the smoothest line through the shared hex sides and the crossings. Compared with the OSM lines (local cache, 260 x 200 tiles):

| class | median error | p90 | p99 |
| --- | --- | --- | --- |
| main line | 8.9 m | 34 m | 61 m |
| siding / yard | 10.6 m | 60 m | 130 m |
| narrow gauge | 7.4 m | 26 m | 77 m |
| dismantled | 18 m | 65 m | 128 m |

So a line can run through a building or beside its real bridge, a yard is one or two tracks, not a fan, and a tunnel is as long as its flagged hexes (a 30 m underpass can become 250-480 m). **Proposed follow-up:** the importer stores the real rail polylines with bridge / tunnel spans (the raw OSM is already cached, no download); only `RailLines` would change.

**Decisions**

- [AUTONOMOUS DECISION] Course rebuilt from the hex links, see above, instead of a new import.
- [AUTONOMOUS DECISION] Over a road in a bridge tile the track rises on a ramp to 6 m (the spec: keeps its smoothed height); otherwise the road would pass through the track. The road ribbon is unchanged.
- [AUTONOMOUS DECISION] River decks are built with `RoadStructures` and the abutment and clearance numbers of `BridgeSites` / `Bridges`, not with `bridges.gd` itself: its output for road bridges stays as it was. Any water of 1.5 m or more gets a deck, flagged or not.
- [AUTONOMOUS DECISION] A road that is itself flagged as a bridge over the rails is treated as at grade. Follow-up: feed the rail into `RoadElevation`.
- [AUTONOMOUS DECISION] Where ±6 m and the class gradient cannot both hold, the ±6 m win (the line is steeper there). Station cut: the hill at (51, 13).
- [AUTONOMOUS DECISION] A cutting is drawn by moving its vertices along the view ray to the surface; the terrain is not carved (as the spec asks).
- [AUTONOMOUS DECISION] The `balanced` preset no longer exists (TASK-268: only `true`), so its criterion has no test; maps without rail data build no layer (tested).
- [AUTONOMOUS DECISION] Plants are kept off a strip along the track (bed + 3 m), not off the whole footprint of an embankment or cutting. Crops, bushes and houses standing in the footprint of a cutting stay at ground level over its slope. Follow-up: footprint in the masks.

**Found on the way.** Off the map the terrain answers 0 m; the gradient limit carried that inland and pinned kilometres of track 6 m deep. Samples off the map now take the nearest height on it and are not drawn (`test_the_end_of_the_map_does_not_bend_the_profile`).

**Slopes take the ground's colour** (after the coordinator's review of the screenshots). `rail_bank.gdshader` (embankments) and the rim of a cutting in `rail.gdshader` read the terrain's own baked albedo through `macro_ground.gdshaderinc`; `TerrainMacro.follow()` hands them the bake's parameters. No CPU work per chunk, no extra draw. Near the camera the bake's patches are stronger than what the terrain draws, so there the mean of four neighbours is taken, except on crop parcels. The foot is dithered over 1-2 m, a bank that meets a deck ends in concrete wing walls.

**Cost of the layer, measured before the slope colour was added** (`tools/perf.sh --only=railways`, new profiler row: the same view with and without the rail nodes; RX 580, 1920x1061, HIGH; other agents were using the CPU, load average 2.5-12):

| view | with | without | difference | draws | triangles |
| --- | --- | --- | --- | --- | --- |
| town (suite view), run 1 / 2 | 9.69 / 9.78 ms | 9.68 / 9.86 ms | 0.01 / -0.08 ms | 15 | 3 k |
| station, embankment and bridges (distance 2), run 1 / 2 / 3 | 9.96 / 9.16 / 9.11 ms | 9.59 / 9.23 / 9.14 ms | 0.37 / -0.07 / -0.03 ms | 20 | 7 k |
| river bridge (0.6) | 10.16 ms | 10.30 ms | -0.14 ms | 14 | 4 k |
| cutting (0.6) | 13.14 ms | 13.01 ms | 0.12 ms | 19 | 7 k |
| town from 722 m (5), run 2 / 3 | 10.05 / 10.02 ms | 9.94 / 10.05 ms | 0.11 / -0.03 ms | 11 | 4 k |

With the slope colour in the shaders, one run each: embankment and bridges (39.5, 27.18, distance 1.2) 9.21 ms with, 9.30 without, 19 draws; cutting (50.44, 13.08, 0.6) 12.93 with, 13.05 without, 17 draws. No measurable cost.

The first run of the last view is left out: its baseline fell from 38.8 to 20.2 ms within the run (another program on the GPU), so its "8.81 ms" says nothing. At most three nodes a chunk; the whole view has 11-20 draws because several chunks are in it.

**Frame suite: NOT passed, nothing recorded.** `--suite --compare` exited 3 in all four runs of this branch, and also in both runs of the parent commit 8d2c6a20 made in between. Flagged are worst single frames of changing views, once the stress average (+0.53 ms). No blocking compiles, every view under 16.6 ms.

| view | last record | parent (2 runs) | this task (4 runs) |
| --- | --- | --- | --- |
| first_fight, avg ms | 12.97 | 13.29 / 12.85 | 12.71 / 13.18 / 13.16 / 13.33 |
| first_fight, worst frame ms | 15.3 | 32.9 / 29.0 | 18.9 / 25.9 / 57.7 / 16.6 |
| stress, avg ms | 15.12 | 15.82 / 15.52 | 15.58 / 15.49 / 15.81 / 15.65 |
| stress, worst frame ms | 81.6 | 95.5 / 102.3 | 100.8 / 101.0 / 104.0 / 85.5 |
| town, avg ms | 9.65 | 9.93 / 10.03 | 10.00 / 10.19 / 10.45 / 9.89 |
| town, draws | 691 | 691 | 704-706 |

The gate has to be repeated on an idle PC, then `--record`.

**Last `tools/check.sh`** (before the slope colour, not repeated on the coordinator's instruction): 4597 tests, 2 failed. `test_railway_timing.gd:test_a_chunk_of_the_suwalki_station_cut_plans_within_the_budget` (a job 30.4 ms, limit 20; 20.7 ms in a later run on its own, passed in the run before it; 13-16 ms on a quieter PC) and `test_real_scale_suwalki.gd:test_a_camera_jump_shows_the_crops_within_the_range_in_the_first_frame` (14 crop chunks after one frame; cause not established).

**Planning.** Station cut (34:34), 28 chunks with rail: lines 40 ms and heights 120-200 ms, once per map on a worker; a chunk 9 ms on average, the slowest worker job 13-16 ms. **Three chunks around the station take more than the 20 ms of the criterion in total: 41-45, 20-24 and 18-20 ms**, spread over 4 to 16 jobs. Justification for planning on the CPU: the geometry needs the exact ground, roads and water, it is a few hundred vertices a chunk and is built once.

**Criteria not met or only partly:** planning under 20 ms per chunk (see above; every job is), the frame suite gate (see above). Gradient: 2.5 % / 4 % hold wherever ±6 m allow it.

**Look compared with the references** (docs/design/look_references.md has no railway): bed, sleepers and rails read at 58 m, the line stays visible at 722 m. Deviations: an embankment has the meadow's mean colour, so it is more even and slightly more olive than the meadow; up close its dithered foot shows as grain; a turnout is two overlapping beds without points; crossing panels come with TASK-219c.

**Mirror.** All numbers and final screenshots come from this worktree's own Windows mirror (`WINDOWS_MIRROR=.../eastern-flank-mirror-task-219b`); the default mirror is shared by all worktrees and mixes their files.


### Final verification (2026-12-23, after merging master)

- `tools/check.sh`: 4690 tests, 2 failed, both on the timing list. The crop test after a camera jump (`test_real_scale_suwalki.gd`) was checked on its own: it also fails now and then on clean master and passed twice here.
- Frame suite: `--compare` exits 3 only for single long frames in crop_field (16.1 ms, was 12.7) and first_fight (15.9, was 13.0), both on a map without rail; averages within +0.32 ms, town +0.25 ms and 15 more draws (706). Not recorded.
- Five alternating rounds against master, each tree on its own mirror: stress 15.30 / 15.38 / 15.50 / 15.43 / 15.72 ms on master and 16.58 / 16.16 / 15.36 / 15.39 / 15.62 here (the first two were not repeated in the next three); first_fight 12.63-13.10 and 12.64-13.07; town (two rounds) 9.77 / 9.80 and 9.86 / 9.99.
- Follow-ups: TASK-305 (real rail lines from the importer), TASK-306 (masks and roads at cuttings and embankments).
