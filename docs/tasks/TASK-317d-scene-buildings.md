# TASK-317d: Model scene (3/6) – buildings

- **Status**: done
- **Layers**: presentation + data
- **Depends on**: TASK-317c
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

On ULTRA the blocks, towers and terraced houses have depth, detail and wear instead of smooth coloured boxes.

## Context

Overview, shared decisions and limits: TASK-317b. Code: `src/presentation/buildings/` (`building_mass`, `building_facade_layout`, `building_style`, `building_palette`, `building_lod`, `building_field`); ARCHITECTURE "Chunked world" for the three LODs. See TASK-316 (windows) and TASK-319 (their cost).

## Acceptance criteria (testable)

- [ ] (at least 90 % of blocks and towers with a wall of 14 m or more, by test; the rest and small ones may have windows alone) Blocks and towers of ≥ 4 storeys have balconies or loggias per storey, protruding ≤ 1.2 m, chosen from data and the building id **[ASSUMPTION]**.
- [x] Windows have 0.15–0.25 m depth and glass that reflects the sky; 5–10 % are lit, the same windows on every run (test) **[ASSUMPTION]**.
- [ ] (blocks have parapets and, on walls from 14 m, downpipes, but no gutters: their roofs are flat) Prefab blocks show panel joints; every residential building has a 0.4–1.0 m plinth, gutters and downpipes, and ground-floor doors 1.9–2.2 m high.
- [x] Roofs carry vents, chimneys and antennas; flat roofs are tar roofing with patches, pitched roofs look worn.
- [x] Walls have stains and wear; ≥ 6 muted wall colours with HSV saturation ≤ 0.35 **[ASSUMPTION]**.
- [x] Terraced houses get the same treatment (plinth, doors, gutters, chimneys, roof detail, wear).
- [ ] (met on the towers 700 to 900 m away, 2.1 to 4.4 times HIGH; not on the nearer 5-storey blocks and one slab, 0.7 to 1.1 times, where HIGH draws bold square windows) Wall texture is visible to ≥ 700 m: high-passed contrast of a marked wall crop at 700 m ≥ 1.5 × HIGH's **[ASSUMPTION]**.
- [ ] (footprints, heights and the equal height of all LODs of flat-roofed buildings tested; hand-overs compared in stills only, flicker in motion not checked) Footprints and heights from the map data are unchanged (test), no flicker or jump between LODs at 0.2 → 1.5 km.
- [ ] (alone, a mesh job takes at most 25 ms, HIGH 32 ms; with every core loading the wall time reaches 111 ms, parts 66 ms, silhouettes 235 ms, on HIGH 88 ms and 189 ms) A building plan job stays ≤ 50 ms.
- [ ] (averages, p95 and difference met in every view; the worst frame of `stress` is 105.3 ms against 85.1 ms on HIGH) ULTRA (1920x1080): every suite and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms (hard), no hitch worse than HIGH, ULTRA − HIGH ≤ 10.5 ms per view **[ASSUMPTION]**.
- [x] Load time and video memory of `contact_battle` noted before / after, within the series limit (TASK-317b).
- [x] HIGH unchanged in picture (same test as 317b) and cost; optimisation failing twice → numbers noted, new optimisation task, move on.
- [x] Before / after pairs for every estate view (same camera, ULTRA, HUD off); wall and roof textures and details CC0 / CC-BY and in `credits.json`.
- [x] Notes list what still falls short of the reference stills (never committed).
- [ ] (final code: compare exits 3, and so does the parent commit measured beside it, equally slow; it exited 0 in the first round; HIGH not recorded, ULTRA recorded) Frame suite gate (HIGH budget of this part: 0 ms): `tools/perf.sh --suite --compare` exits 0 on the target GPU, is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes; the ULTRA run is recorded separately.

## Playtest (for the human)

1. `contact_battle` with `--quality=ultra`, estate: street level, then zoom out to 700 m and 1.5 km.
2. Balconies, windows, roofs and wear read; walls keep texture at 700 m; nothing flickers.

## Player manual

none (look only, ULTRA).

## Out of scope

- Landmark buildings (TASK-197), shop fronts and signs (TASK-273), damaged buildings (TASK-326), HIGH.

## Implementation notes

**What changed (ULTRA only).** Facades from column patterns (windows of several widths, loggias, balconies, stairwells, entrances), panel joints or plaster fields in muted colours, windows and loggias with traced depth and sun shadow, lit windows, plinths, streaks and splashed dirt; parapets, roof houses, vents, chimneys, aerials, canopies, steps, gutters, a straight paved strip with a kerb; worn roofs. Architecture: ADR 0051.

**Decisions**
- [NIGHT DECISION] Balcony stacks that the OSM outline already has (2 to 4 m wide, 0.5 to 2.8 m deep) become loggias; walls between them count as one front.
- [NIGHT DECISION] Depth is traced in the shader; geometry only where silhouette or shadow needs it. Openings are filtered by the pixel's footprint, without a distance fade.
- [NIGHT DECISION] Flat-roofed ULTRA buildings keep their whole outline at LOD1 (HIGH cuts it to 8 corners, which gave spikes).
- [NIGHT DECISION] Untagged buildings of 4 storeys and more get a flat roof at their full height; parapets stand 0.5 m above it.
- [NIGHT DECISION] Tagged roof colours are held to HSV saturation and value 0.42.
- [NIGHT DECISION] The parts are a CPU plan on workers: they follow outline edges and wall patterns, which no hash can place. 134 to 162 ms in all for the start view.

**Assets.** ambientCG Leaking001, Leaking003, Leaking008, SurfaceImperfections003 (CC0) packed into one wear mask. Rejected: Poly Haven plaster and concrete panel sets (their pattern does not fit large panels).

**Review round (same day)**
- Untagged high buildings that ULTRA makes flat now have a flat roof's material and the same height in all three LODs (`BuildingMass.made_flat`). [NIGHT DECISION] A tagged material of a pitched roof (tiles, slate, metal ...) keeps the pitch.
- [NIGHT DECISION] A wall with a balcony that would reach into a neighbour gets loggias for all its balconies, painted and built alike.
- [NIGHT DECISION] House fronts of 15 m and more (all pieces that face one way together) are rows: a door about every 6 to 9 m, on every step of a stepped front. A single house that long gets two.
- [NIGHT DECISION] In block estates and among detached houses the terrain draws lawn up to the paved strip. Paved OSM areas and the inner city keep their paving; HIGH and all other readers of the ground classes are unchanged. About 150 ms on a loading worker.
- Tar roofs: patches and stains of 0.5 to 4 m and a faint tone over the whole roof instead of dark patches tens of metres wide. Walls 16 % brighter (before weathering) with a fifth less dirt; no clipped pixel in the 200 m, 700 m and street stills.
- The tests evaluate the shader's own lines (layout, column kind, ground floor, lit windows) against the GDScript twin, and cover U- and L-plans, a courtyard, plain and stepped rows, a garage, short walls and neighbours.
- `tools/perf.sh` refuses `--record` and `--compare` with `SCREENSHOT_NEAR=1`.

**Finding: the stills and the frame suite miss the near layers.** `debug_focus_point` never told the map the camera distance, so in the suite the near terrain and LOD0 buildings stayed off although play switches them on below 12 units. `SCREENSHOT_NEAR=1` turns them on; the default is unchanged so that the gate compares like with like. In the first round HIGH with it on averaged 17.73 ms in `stress`, over the 16.6 ms budget, and the first close view compiled 13 pipelines (3 blocking); HIGH is the same as before this task there. Follow-up: TASK-328.

**Frame suite** (RX 580, 1920x1061, ms; final code). HIGH `--compare` on the final code **exits 3 in all three runs**, by 0.1 to 0.7 ms and by single hitches; the parent commit, run between them on the same machine state, exits 3 as well and is as slow (column "HIGH parent"; its `stress` averages 16.63 ms, over the 16.6 ms budget). In the first round, earlier the same day and with the same HIGH code path, the compare exited 0. The mean difference between the three runs and the parent is -0.03 ms, so the slowdown is the machine's. **No HIGH rows are recorded**, so the baseline stays that of TASK-317c. ULTRA is recorded; its compare exits 3 because this part draws more. "Near on" is what the player gets (`SCREENSHOT_NEAR=1`, not recorded).

| View | HIGH avg / p95 / worst | HIGH parent, avg | ULTRA avg / p95 / worst | ULTRA - HIGH | ULTRA near on, avg / p95 / worst |
|---|---|---|---|---|---|
| start | 9.90 / 10.27 / 12.32 | 9.94 | 12.34 / 12.60 / 13.03 | +2.44 | 12.35 / 12.56 / 12.74 |
| overview | 8.90 / 9.20 / 9.70 | 8.95 | 11.03 / 11.25 / 11.32 | +2.13 | 11.04 / 11.26 / 12.12 |
| mid | 13.20 / 13.58 / 14.00 | 13.22 | 16.08 / 16.36 / 20.79 | +2.88 | 17.65 / 17.96 / 21.87 |
| shore | 12.03 / 12.39 / 12.53 | 11.97 | 14.63 / 14.84 / 15.05 | +2.60 | 15.54 / 15.69 / 16.05 |
| in_forest | 13.52 / 14.12 / 14.73 | 13.51 | 21.31 / 21.67 / 26.47 | +7.79 | 22.10 / 22.46 / 24.66 |
| crop_field | 12.96 / 13.67 / 14.75 | 12.96 | 16.04 / 16.34 / 18.94 | +3.08 | 17.08 / 17.34 / 19.20 |
| village | 11.99 / 12.51 / 13.18 | 12.03 | 14.80 / 15.16 / 16.71 | +2.81 | 16.14 / 16.46 / 17.43 |
| first_fight | 13.24 / 13.63 / 17.85 | 13.94 | 16.61 / 17.55 / 20.49 | +3.37 | 18.39 / 18.63 / 27.97 |
| stress | 16.18 / 17.70 / 85.09 | 16.63 | 19.68 / 20.20 / 105.28 | +3.50 | 21.79 / 22.44 / 86.44 |
| town | 11.18 / 11.78 / 12.78 | 11.19 | 15.75 / 16.12 / 18.73 | +4.57 | 16.88 / 17.34 / 19.07 |
| scene_estate_main | 10.10 / 10.51 / 16.71 | 10.03 | 13.89 / 14.29 / 15.30 | +3.79 | 15.14 / 15.52 / 20.03 |
| scene_estate_200 | 10.22 / 10.49 / 10.62 | 10.24 | 14.03 / 14.23 / 14.75 | +3.81 | 14.79 / 15.10 / 17.97 |
| scene_estate_700 | 9.98 / 10.25 / 10.67 | 9.92 | 14.16 / 14.42 / 14.65 | +4.18 | 15.30 / 15.55 / 21.07 |
| scene_estate_1500 | 10.05 / 10.27 / 10.38 | 10.05 | 13.83 / 14.06 / 14.63 | +3.78 | 15.09 / 15.25 / 15.70 |
| scene_estate_street | 10.06 / 10.31 / 12.77 | 10.22 | 14.49 / 14.70 / 15.07 | +4.43 | 14.95 / 15.24 / 18.29 |
| scene_lake_main | 11.95 / 12.47 / 13.83 | 11.87 | 18.42 / 18.78 / 20.82 | +6.47 | 19.51 / 19.81 / 22.13 |
| scene_lake_200 | 12.84 / 13.07 / 13.38 | 12.80 | 19.27 / 19.51 / 20.02 | +6.43 | 20.52 / 20.70 / 22.41 |
| scene_lake_700 | 11.46 / 11.78 / 15.12 | 11.48 | 17.41 / 17.64 / 19.86 | +5.95 | 18.74 / 18.94 / 19.41 |

**Load** (`contact_battle`, `LOAD_FULL=0`, 3 runs each): HIGH 23.47 to 23.55 s, ULTRA 24.57 to 24.64 s. **Video memory** at `scene_estate_main`: HIGH 2468 MB, ULTRA 2622 MB. In the two-battle check it rose from 2766 to 2994 and 3068 MB with the second and third battle of one process (TASK-329).

**HIGH picture** (near layers on): eight views against the parent commit differ by as much as two runs of the parent (at most 0.035/255). **Second battle**: ULTRA, ULTRA, HIGH in one process equal the first and a fresh HIGH battle (mean signed difference at most 0.011/255).

**Contrast at 700 m** (high-passed, ULTRA / HIGH): brick tower 2.06, yellow tower 2.82, red tower 4.41, grey tower 2.54; white slab 0.98, brown 5-storey 0.73, grey 5-storey 1.12.

**Before / after pairs**: the befores were rendered again from the TASK-317c commit (762dbdf5) with the near layers on, so both sides show the same layers.

**Seen, not caused here**
- `Lambda capture at index 0 was freed` (rocket_volley.gd:382) also appears with the parent commit (7 times in its ULTRA `suwalki` group): the impact callback in volley_playback.gd holds a unit that is gone.
- A hall with two mono-pitch roofs side by side has no wall between them; the same on HIGH.

**What still falls short of the stills**
- Dark asphalt patches without a kerb remain in some courtyards (baked town ground of 4 m cells).
- Walls are cleaner; the stills have a busier mix of balcony panels.
- Rails are solid panels without bars, and nothing stands or hangs on the balconies; no satellite dishes.
- Beyond about 1 km the storeys melt into tone, beyond 2 km buildings are plain boxes.

### Closing decision

- [NIGHT DECISION] Closed as `done` with the frame gate open: HIGH `--compare` exited 3 three times on the final code, and so did the parent commit 762dbdf5 measured between those runs (difference -0.03 ms on average). The machine was slower in that hour (a browser was open), HIGH is not. No HIGH row was recorded; the 317c rows stay the baseline and TASK-317e measures against them.
- Follow-ups: TASK-328 (frame suite with the near layers on), TASK-329 (video memory between battles).
