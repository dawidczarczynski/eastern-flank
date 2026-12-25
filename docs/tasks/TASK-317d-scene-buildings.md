# TASK-317d: Model scene (3/6) – buildings

- **Status**: blocked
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

- [ ] Blocks and towers of ≥ 4 storeys have balconies or loggias per storey, protruding ≤ 1.2 m, chosen from data and the building id **[ASSUMPTION]**.
- [ ] Windows have 0.15–0.25 m depth and glass that reflects the sky; 5–10 % are lit, the same windows on every run (test) **[ASSUMPTION]**.
- [ ] Prefab blocks show panel joints; every residential building has a 0.4–1.0 m plinth, gutters and downpipes, and ground-floor doors 1.9–2.2 m high.
- [ ] Roofs carry vents, chimneys and antennas; flat roofs are tar roofing with patches, pitched roofs look worn.
- [ ] Walls have stains and wear; ≥ 6 muted wall colours with HSV saturation ≤ 0.35 **[ASSUMPTION]**.
- [ ] Terraced houses get the same treatment (plinth, doors, gutters, chimneys, roof detail, wear).
- [ ] Wall texture is visible to ≥ 700 m: high-passed contrast of a marked wall crop at 700 m ≥ 1.5 × HIGH's **[ASSUMPTION]**.
- [ ] Footprints and heights from the map data are unchanged (test), no flicker or jump between LODs at 0.2 → 1.5 km.
- [ ] A building plan job stays ≤ 50 ms.
- [ ] ULTRA (1920x1080): every suite and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms (hard), no hitch worse than HIGH, ULTRA − HIGH ≤ 10.5 ms per view **[ASSUMPTION]**.
- [ ] Load time and video memory of `contact_battle` noted before / after, within the series limit (TASK-317b).
- [ ] HIGH unchanged in picture (same test as 317b) and cost; optimisation failing twice → numbers noted, new optimisation task, move on.
- [ ] Before / after pairs for every estate view (same camera, ULTRA, HUD off); wall and roof textures and details CC0 / CC-BY and in `credits.json`.
- [ ] Notes list what still falls short of the reference stills (never committed).
- [ ] Frame suite gate (HIGH budget of this part: 0 ms): `tools/perf.sh --suite --compare` exits 0 on the target GPU, is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes; the ULTRA run is recorded separately.

## Playtest (for the human)

1. `contact_battle` with `--quality=ultra`, estate: street level, then zoom out to 700 m and 1.5 km.
2. Balconies, windows, roofs and wear read; walls keep texture at 700 m; nothing flickers.

## Player manual

none (look only, ULTRA).

## Out of scope

- Landmark buildings (TASK-197), shop fronts and signs (TASK-273), damaged buildings (TASK-326), HIGH.

## Implementation notes

_Filled in by the agent when done._
