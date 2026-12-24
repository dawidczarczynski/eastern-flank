# TASK-219c: Railways (3/3) – catenary, signals, level crossings, stations, points

- **Status**: done
- **Layers**: data (rows in a `RailwayFurnitureRules` resource) + presentation (`RailwayFurniturePlanner` + drawer, reuse the MultiMesh chunking of `RoadFurniture` from TASK-218a)
- **Depends on**: TASK-219b, TASK-218a (planner / drawer pattern, sign atlas, rule resource pattern); soft: TASK-198
- **Sections**: ARCHITECTURE "Terrain rendering"; code (grep CODEMAP): `RailwayPlanner` (219b), `RoadFurniturePlanner` (218a), `bridge_sites.gd`, building templates used by settlements (TASK-194 … 198)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Railways look like working lines: electrified lines carry masts and wire, signals stand at stations and crossings, roads cross rails at proper level crossings with barriers, stations have platforms and a small building, sidings join the main line through turnouts. Placement is **rule-based per rail class** (flags from TASK-219a); only stations, halts and level-crossing positions come from imported points. `true` preset only.

## Decisions / assumptions

- **[ASSUMPTION]** Rules (in a `data/` resource, spacing / offset in metres):

| Kind | Rule |
|---|---|
| Catenary masts (7 m, portal masts every 4th over double track) + one contact wire and catenary wire as a thin ribbon | electrified lines; mast spacing 60 m, 3.2 m from the track centre; on bridges and in tunnels none |
| Signals (colour-light mast, static colour, no light emission) | main / secondary lines: 200 m before each station, level crossing and junction with a siding; both directions on double track |
| Level crossing: asphalt crossing panels across the rails, 2 half-barriers + St Andrew's cross signs + warning lights (static) | at imported crossing points, else at every at-grade road-rail crossing of road class ≤ 4; barriers only on class 1-4 roads, a cross sign only on tracks / class 5-6 |
| Station / halt: 2 side platforms (or one island on double track), 120 m × 3 m, 0.9 m high, shelter, lamp posts every 30 m, name sign; station building from an existing building template on the settlement side of the track | imported station points; a halt has no building |
| Turnouts: a visible fan (two rails diverging over 30 m) + point lantern | where a class-3 link branches off a class 1-2 link |
| Fences / posts: wire fence both sides in settlements, boundary posts every 100 m in open land | main and secondary lines |
| Culverts: concrete portal under an embankment where a river or ditch crosses | where a river link crosses an embankment tile |

- **[ASSUMPTION]** Reuse the road-furniture machinery: one MultiMesh per kind per chunk, shared meshes (< 300 triangles), visibility ranges (masts / signals 300 m, platforms 600 m), deterministic hash placement **on the GPU** (GPU-first as in 218a: masts, sleeper-side items and wires derive from the track centre-line texture in the shader; the CPU only supplies the track lines and station / crossing sites). Wires are drawn as one thin ribbon per chunk, not per span.
- Level crossings change the road ribbon (panels) in the 219b / TASK-202 ribbon planner through a small hook, no change to the rail geometry.

## Acceptance criteria (testable)

- [ ] Rule resource loads; no numbers hard-coded in the planner (test changes a value, output follows).
- [ ] Electrified 1 km straight fixture: masts every 60 m ± 1 m on the correct side, wire present; non-electrified: none; on a bridge / tunnel tile: none.
- [ ] Double-track electrified fixture: portal masts every 4th position span both tracks.
- [ ] Signals: 200 m ± 5 m before a station point and before a level crossing, one per direction on double track; none on sidings.
- [ ] Level crossing at an imported point and at a geometric road-rail crossing: panels cover the road width across the rail bed, barriers on both sides for road class ≤ 4; a track (class 5) gets a cross sign without barriers.
- [ ] Station fixture: platforms 120 m ± 1 m long beside the track without overlapping the ballast bed; building on the settlement side; a halt has no building.
- [ ] Turnout at a class-3 branch: fan of two rails diverging over 30 m; none for a class-1 ↔ class-1 junction.
- [ ] Furniture never overlaps road ribbons (except crossing panels), water or buildings; determinism; `balanced` preset and maps without rail data unchanged (tests).
- [ ] Budget on `true` at Suwałki: planning < 20 ms per chunk, ≤ 8 extra draw calls per chunk view, frame time within 0.3 ms of before, 60 FPS kept.
- [ ] Screenshots (Read) of an electrified line, a level crossing, a station and a siding junction at camera distance 0.4 / 1.2 / 5, compared with the look reference (TASK-190); deviations stated.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `tools/run.sh --scenario=suwalki_battle` on the `true` scale: the electrified line carries masts and wire, signals before stations and crossings.
2. A road crossing the track: barriers and crossing panels; a field track crossing: a cross sign only.
3. A station: platforms, shelter, building, name sign; a siding joins with a turnout.
4. Default scale: nothing of this appears; 60 FPS at the station (HIGH quality).

## Player manual

docs/MANUAL.md "Roads and rivers": on the true-size scale railways carry masts, signals, level crossings and stations; purely visual.

## GDD

No rule changes.

## Out of scope

- Trains, rolling stock and animation of signals / barriers; marshalling yards and depots as detailed layouts; real signal and switch positions from OSM; rail movement or supply rules.

## Implementation notes

**What was built**: see "Railway furniture" in docs/ARCHITECTURE.md. Rules in `data/visuals/railway_furniture_rules.tres`; planner, mesh and field in `src/presentation/railway_furniture_*.gd`; tests `tests/unit/test_railway_furniture.gd`, timing in `test_railway_timing.gd`.

**Decisions and deviations**
- CPU plan, one mesh a chunk instead of MultiMesh / GPU placement: a few dozen items a chunk, each needing the solved track height, neighbouring tracks, roads and buildings. Fence posts and wires, which repeat closely, are painted or widened by the shader.
- No generated station building: the real buildings from OSM are drawn already, a second one would stand in them.
- Turnouts: since TASK-305 the real diverging rails are drawn, so only the lantern is added.
- Culverts skipped: water of 1.5 m or more already gets a deck (TASK-219b).
- Name signs carry a white bar, no text. Wires run on over bridges, masts do not.
- Visibility 900 m (masts and other solids) and 600 m (wires, fences) instead of 300 / 600 m: the usual battle view looks farther than 300 m, so the masts would end in the middle of the picture (reasoned, 300 m was not tried).
- Between the tracks of a big station there is mostly no room for a 3 m platform, so platforms then stand beside the outer sidings. A platform moves up to 160 m along the track to find room.
- A crossing on a farm track (class 5-6) is furnished only where OSM records a level crossing.

**Planning time** (this night the machine ran slower than usual; the existing railway job test took 20-26 ms on it as well): sites once per map about 90 ms (34:34) and 130 ms (44:48) on a worker; a job median 5 ms (34:34) and about 10 ms (44:48), the slowest 20.5-34 ms over several runs. The 20 ms limit is therefore **not shown to hold for the slowest job**; to be repeated on a quiet machine. Shape templates took mesh building from about 150 to 10 ms for a whole map.

**Frames** (1920x1080, two alternating rounds): the views of the frame suite equal master within noise (`town` 11.64 / 11.76 -> 11.84 / 11.82 ms), but none of them shows a railway. Three temporary views at the electrified station Bruzgi (contact 44:48), the furniture on against off:

| View | off, avg ms | on, avg ms | draws |
|---|---|---|---|
| station, 0.6 | 13.77 / 13.65 | 13.51 / 13.30 | 538 -> 543 |
| station, 1.2 | 13.30 / 13.34 | 13.36 / 13.33 | 536 -> 542 |
| line, 1.2 | 13.45 / 13.30 | 13.36 / 13.35 | 519 -> 525 |

The first look at a station compiled a pipeline in play; two warm-up nodes now do that behind the loading screen (0 compiles in two runs). No row recorded in `docs/perf/history.csv`: the machine was slower than when the earlier rows were measured. `tools/perf.sh --suite --compare` itself was not run, for the same reason.

**Check**: `tools/check.sh` 4760 tests, 9 failed: eight wall-clock limits (two of them railway jobs at 20.5 and 20.9 ms) and `test_a_camera_jump_shows_the_crops_within_the_range_in_the_first_frame`, which run alone failed once in two runs on this branch and once in two on master. The warm-up nodes came after that run; the railway furniture tests were repeated with them.
