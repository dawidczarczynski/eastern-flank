# TASK-315: Town furniture: chunk plan within 20 ms

- **Status**: idea
- **Layers**: presentation (`TownFurniturePlanner`, `TownFurnitureYards`)
- **Depends on**: – (soft: TASK-274f, TASK-313)
- **Sections**: Implementation notes of TASK-274d ("CPU plan time")
- **Model**: opus

## Goal

Street furniture appears without delay when the camera pans fast over a town, and costs less loading time.

## Context

- Human, 2026-12-24: going over a budget does not stop the town series; the optimisation becomes its own task.
- Measured in TASK-274d on `contact_battle` (headless, the 40 chunks with most items, on top of a 13.9 ms base plan; limit 20 ms): 35 ms warm (worst 83), 125 ms cold (worst 466). In game the worst `furniture` chunk went from 109-123 to 141-176 ms, the layer's worker time from 1.05 to 2.0 s.
- Warm stages (ms): racks and benches 8.6, road index 6.6, bollards 6.4, lamps 4.5, bins 4.4, plan over the margin 1.6. The cold part is mostly the yard cells and village sites, 19 s of worker time over the whole map.
- The load growth was not proven either way: +0.12 s on average with a spread of 0.9 s.

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None.

## Out of scope

- The look and the rules of the items.

## Implementation notes

_Idea only._
