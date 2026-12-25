# TASK-313: Town green: cut its load time to 0.5 s

- **Status**: idea
- **Layers**: presentation
- **Depends on**: – (soft: TASK-274f)
- **Sections**: Implementation notes of TASK-274c ("Load")
- **Model**: opus

## Goal

A battle in or near a town starts as fast as before the town plants of TASK-274c.

## Context

- Human, 2026-12-24: going over a budget does not stop the town series; the optimisation becomes its own task.
- Measured in TASK-274c ("scene built", RX 580, three alternating pairs with `TOWN_GREEN_OFF`): `contact_battle` +1.4 s, `suwalki_battle` +0.7 s; the budget is 0.5 s.
- Known parts on `contact_battle`: ~0.45 s waiting for the byte maps, 0.3 s in `tree_lines`, 0.1 s joining, 0.43 s setting up the places layer (mostly one compute shader compile). The rest is not explained.
- Related: the older compacted layers (forest, area trees, tree lines, shrubs, grass, crops) free their GPU buffers only on a map rebuild, not when the battle scene is left.
- TASK-314 (steady street width) adds 0.5-1.9 s to a warm `contact_battle` load (two runs each, noisy; limit was 0.2 s): the looks of the town streets cost 1.0 s more worker time (3.7 -> 4.7 s, twice the cross sections along tapers, the bicycles) and the shrub masks queue behind them (+0.4 s).
- `suwalki_battle` stopped while loading in two early runs of TASK-274c; 10 of 10 later loads finished, the cause was not found. A stall warning naming the stage in `MapView` would catch a recurrence.

## Acceptance criteria (testable)

To be written in /refine-task (measure again after TASK-274d and TASK-274f, which add layers of their own).

## Player manual

None.

## Out of scope

- The look of the town plants.

## Implementation notes

_Idea only._
