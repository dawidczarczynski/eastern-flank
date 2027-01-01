# TASK-313: Town green: cut its load time to 0.5 s

- **Status**: done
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

- [x] A battle loads no slower than before the town plants (TASK-274c, "scene built" without them: `contact_battle` 32.2-32.8 s, `suwalki_battle` 20.5-20.9 s).
- [x] `suwalki_battle`: the town plants add 0.5 s or less.
- [ ] `contact_battle` (a whole town in the start view): the town plants add 0.5 s or less. _Not met: +2.3 s; the time left is pure worker work, see notes._
- [x] No shader is translated for the card twice: the second start takes it from disk; a changed shader, driver or engine version makes it anew (`test_compute_shaders.gd`).
- [x] The picture does not change.

## Player manual

None.

## Out of scope

- The look of the town plants.

## Implementation notes

Done 2027-01-01 (autonomous run, criteria written there). "Scene built", RX 580, `LOAD_FULL=0`, runs alternating with `TOWN_GREEN_OFF=1`, seconds:

| | before, with plants | after, with plants | after, without |
|---|---|---|---|
| `contact_battle` | 39.0 / 38.0 | 27.7 / 27.9 | 25.5 / 25.4 |
| `suwalki_battle` | 23.6 / 24.5 (queue fix already in) | 17.8 / 17.8 | 17.6 / 17.6 |

The "before" runs of `contact_battle` packed the ground textures anew (about 8 s: another working copy had replaced the cache file), so its gain is smaller than the table shows; the stages below are not touched by that.

- **A queue, not work:** the street group held all four threads, so the 0.7 s job of the shrub masks, which the build waits for, started 3 s late (`shrubs` 4.1 s → 1.3 s). The group now spares two threads (`TownGreen.SPARED_THREADS`; one gives the same total).
- **Compute shaders translated on every load:** `shader_create_from_spirv` takes 0.1-1.2 s per shader on D3D12 on the thread the loading waits for, 3.9 s for all thirteen. `ComputeShaders` keeps the translated programs in `user://cache/shaders` (240 KB); making one from there takes 0.2 ms. This helps every battle, with or without towns: `shrubs` 1.3 → 0.2 s, `area_trees` 0.8 → 0.2, `grass` 0.8 → 0.3, `town_places` 0.6 → 0.06.
- **Foot ways apart:** their looks are warmed for the road chunks and nothing of the build needs them; they run in a low-priority group of their own.

What is left on `contact_battle`: the places and streets of the whole town (about 9 s of thread time), 1.4 s of it waited for at the end. To cut more, the streets need a cheaper plan or a part at import.
