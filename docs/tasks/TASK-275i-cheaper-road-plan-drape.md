# TASK-275i: Terrain load time – a cheaper road ribbon plan and drape per km

- **Status**: idea
- **Layers**: presentation (`RoadRibbonChunks`, `RoadRibbons`, `RoadJunctions`, `LatticeDrape`, `RoadRibbonField`)
- **Depends on**: TASK-275b
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering" (bullet "Roads and rivers"); Implementation notes of TASK-266 and TASK-275b
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Idea

Since TASK-275b the road ribbons are a chunk layer: only the start view's chunks within the start
radius are built behind the loading screen, the rest of the ring streams in play on one worker
thread. How fast it streams, and how much the loading screen still waits for, is set by the CPU
cost per km of road: measured in TASK-275b (headless Linux, single thread, Suwalki 47:45, 1 424 km
of road course, 88 cells of 8 units) about **35 ms of CPU per km** – plan ~23 ms/km (junctions
around the cell 6.5 s, strips 12.0 s of which interval ownership 2.9 s, junction patches 6.2 s,
end-node table 0.8 s) and the exact drape ~11 ms/km (15.2 s; `TerrainSurface.ground_height`
~25 us per near-lattice vertex under a road). On Windows (i5-2500K) the thread time is about 1.3x
that and more when the pool is busy. Vilnius 64:17 has ~2 660 km of road course, so its whole cut
is over a minute of one-thread work.

Ideas to measure first (the look must stay 1:1, the union of chunks the whole-cut mesh):
- junction patches and verge bands: fewer temporary arrays / dictionaries per patch;
- strips: compute the section data only once per run when a run crosses several cells (shared
  per-run cache within a chunk's parts);
- the drape: a cheaper exact height per near-lattice vertex (a cached DEM / water term per
  lattice block), or sharing the heights with the near terrain (TerrainNear) where both exist;
- the junction margin overhead of small parts (4-unit parts cost +24 % over 16-unit chunks).

## Acceptance criteria

To be refined (/refine-task): a target ms/km on the RX 580 machine, the view ring time it buys on
the three reference hexes, identity tests as TASK-275b.
