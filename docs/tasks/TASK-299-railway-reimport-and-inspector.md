# TASK-299: Real-scale look: railways (1b) – re-import Suwałki with `--railways`, rail line in the hex inspector

- **Status**: ready
- **Layers**: importer run (map data) + presentation (hex inspector line)
- **Depends on**: TASK-219a
- **Sections**: TASK-219a Implementation notes (data format, `RailStyle.describe`, `HexGrid.rail_links` / `rail_points`); docs/TOOLS.md (import_map, `--railways`)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-219a ([NIGHT DECISION] 2026-12-22): the railway importer and data path are done, but the machine had no OSM cache, so no shipped map carries rail yet, and the inspector line (presentation) was not built.

## Acceptance criteria (testable)

- [ ] Suwałki (battle map and its theatre layer) re-imported with `--railways` using the documented commands. The importer's `Rail: …` stats line is recorded in the notes: counts per class, stations, halts and level crossings. The road / river planes must not change unexpectedly: compare the diff against a re-import without `--railways` and explain any change.
- [ ] The hex inspector shows `RailStyle.describe(grid.rail_style(c))` when `grid.rail_links(c) != 0`, plus the name and kind of every rail point in the hex. Follow the existing inspector line look (no new design).
- [ ] Map load time is unchanged within noise (load stage timings before and after).

## Playtest (for the human)

Start a Suwałki battle and hover a hex on the railway: the inspector names the line class and its flags, and a station hex shows the station's name.

## Player manual

The hex inspector section mentions the railway line (game-designer).

## Out of scope

- Drawing the tracks (TASK-219b).

## Implementation notes

