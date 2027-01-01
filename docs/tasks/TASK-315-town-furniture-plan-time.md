# TASK-315: Town furniture: chunk plan within 20 ms

- **Status**: done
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

1. Once the town is chosen ahead, no furniture chunk of `contact_battle` plans longer than 20 ms (`tools/town_plan_cost.sh`, 89 chunks with a town zone).
2. Choosing ahead never delays the streaming of chunks by more than one chunk's work: it runs only while every chunk layer is settled, one job at a time, at low priority.
3. Everything stands where it stood: the hash of all furniture plans is unchanged.
4. Leaving or rebuilding the battle ends the running job; `tools/memory_loop.sh` stays level.
5. The frame suite does not regress.

## Player manual

None.

## Out of scope

- The look and the rules of the items.

## Implementation notes

- **Where the time went** (`tools/town_plan_cost.sh`, new; main thread, one chunk at a time): cold 23.6 ms avg, worst 154.8, 29 of 89 chunks over 20 ms; warm 5.0 avg, worst 16.2. Nearly all of the cold part is the one bus shelter per village (18.2 ms avg, worst 128.5): a choice made once per map, paid by the first chunk near it.
- **`TownAhead`** (new, `src/presentation/town_ahead.gd`): after loading, while every chunk layer is settled, one low-priority job at a time chooses the town chunk nearest the camera - furniture, fences and supply (so this covers TASK-318 too). The results stay in the caches of `TownFurniture` and `TownFences`. Whole map: 793 chunks in 8.4 s on one thread, 14 MB. `TOWN_AHEAD=0` switches it off for measurements.
- **Shelters** also got cheaper in themselves: `_look_around` takes in only what stands about the places tried, not the whole village (avg 18.2 -> 14.4 ms, worst 128.5 -> 90.9).
- **After**: furniture 5.0 ms avg, worst 16.7, none over 20 ms. Hash 3438098658 before and after.
- **Limit**: a camera that reaches a far town within the first seconds after loading still pays the old price there.
- **Checks**: tools/check.sh passed (5446 tests, 0 failed); tools/memory_loop.sh level over four battles (1382 MB video, 655 to 657 MB RAM after each).
