# TASK-310: Railways – stations sized by their real importance: platform canopies, longer platforms, station buildings

- **Status**: idea
- **Layers**: importer / data (OSM `railway=platform`, `railway=station` tags, `building=train_station`), presentation (`RailwayFurniturePlanner` / mesh, buildings)
- **Depends on**: TASK-219c (done)
- **Sections**: ARCHITECTURE "Railway furniture"; TASK-219c Implementation notes; docs/GPU_SCATTER_PATTERNS.md (if anything repeats)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

A town station looks like a town station: Suwałki gets longer platforms with roofed canopies and a proper station building, while a village halt stays small.

## Context

The human's review of TASK-219c (2026-12-24): "Stacja Suwałki nie powinna być większa? nie ma jakichś wiat nad peronami itp? Wydaje mi się, że w większych miastach takie rzeczy występują wszędzie. Dodatkowo – co z budynkami dworców?" (Shouldn't Suwałki station be bigger? Are there no canopies over the platforms? In bigger towns these are everywhere. And what about station buildings?)

What exists (TASK-219c): every station / halt gets the same fixture – 2 side platforms (or one island) of 120 m × 3 m × 0.9 m, a small shelter, lamp posts every 30 m and a name sign. No station building is generated, because the OSM buildings are drawn already (a second one would stand inside them). In a big station there is often no room for a 3 m platform between the tracks, so platforms move beside the outer sidings.

## Decisions so far (2026-12-24)

- From the human's review: bigger towns need bigger stations with platform canopies, and station buildings must be visible.

## Open questions (for /refine-task)

1. Where does the station size come from: OSM platform polygons / lines (`railway=platform`, real length and position), the station's tags (`railway=station` vs `halt`, `public_transport`), the number of tracks, or the town size?
2. Platform canopies: a full-length roof on posts over the island / side platforms of a station, or only over part of it? Which mesh (open asset first, ADR 0039)? Halts keep the small shelter?
3. Station buildings: does OSM have `building=train_station` at Suwałki, so the drawn building just needs a station look (roof, facade, clock, canopy on the track side)? Or is it missing / a plain block, so a template building is needed where OSM has none?
4. Underpasses / footbridges between platforms at big stations: in or out of scope?
5. Are there more reference stations than Suwałki (Bruzgi 44:48, a Vilnius station) to verify against?
6. Plan cost: still a CPU plan per chunk (TASK-219c justified it: a few dozen items a chunk); budget ≤ 20 ms per job.
7. Frame suite: is a view at Suwałki station needed in `tools/perf_views.json`?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

Likely one line in docs/MANUAL.md "Roads and rivers" (stations sized by importance; purely visual).

## Out of scope

- Trains and rolling stock; rail movement or supply rules.

## Implementation notes

_Idea only._
