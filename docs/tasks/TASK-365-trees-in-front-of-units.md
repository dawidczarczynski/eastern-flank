# TASK-365: No trees in front of a unit in a forest when the camera is close

- **Status**: done
- **Layers**: presentation
- **Depends on**: –
- **Sections**: ARCHITECTURE "Trees"
- **Model**: opus
- **Topic**: Battle view
- **Tags**: battle, camera, forest

## Goal

Human, 2027-01-02: when the camera zooms in on a unit that stands in a forest, the foreground trees are not drawn, so the unit can be seen.

## Acceptance criteria

- [x] Camera within 300 m: trees and shrubs between the camera and the unit that rise over the line of sight are gone; fading out to 420 m.
- [x] Trees behind and beside the unit stay; low stumps mark the hidden trees (human, 2027-01-02).
- [x] Less shadow on the unit: 90 % of the trees between it and the sun cast none.
- [x] Up to four units nearest to the point the camera looks at; units the player does not see are never opened.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded. **Waived by the human 2027-01-02, nothing recorded** (see notes).

## Playtest (for the human)

1. Move a unit into a forest and zoom in on it: below about 400 m the trees in front of it dissolve and the unit is visible.
2. Turn the camera round it: the gap follows, trees behind the unit stand.
3. Zoom out or look elsewhere: the trees are back.

## Player manual

"Units in a forest" in the description of the battle map.

## Implementation notes

- `TreeCutaway`, `tree_cutaway.gdshaderinc`; numbers (gap width, distances, fade) are constants of `TreeCutaway`.
- Rules (cover, line of sight, `TreeTrunks`) are not touched.
- Frame suite 2027-01-02: exit 3, +0.4 to +5.6 ms against f0785053 in every view, also in views with hardly any trees. Chrome with YouTube ran during the run, so the numbers say nothing about this task; the human chose not to measure again. Not known: the cost of this change and of an opened gap (one run in the same conditions: 24.5 ms avg at 36 m from a unit in the wood). Measure on an idle machine before the next `--record`.
- **Cost found and removed (2027-01-02, later).** The +5 ms of the run above was the AMD driver's shader cache, not this task and not Chrome (docs/TOOLS.md, `perf.sh --suite`). In the healthy state this task did cost +0.3 to +1 ms in most views, in_forest +1.5 to +2.3 ms, and 20 to 110 draws, with no gap open. Causes: `TIME` in the fragment shaders (now the global `tree_cutaway_grain`, moved each drawn frame only while a unit is open) and three more `varying float` (now packed into `plant` / `picture`). Same look: the gap rendered before and after at 0.25 and 0.8 units.

| View (avg ms) | before this task (cda354ad) | with it (acdab6c4) | now |
|---|---|---|---|
| in_forest | 19.8 - 20.3 | 21.8 - 22.1 | 19.7 - 20.0 |
| mid | 17.1 | 17.6 - 18.0 | 16.7 - 17.0 |
| stress | 20.5 - 20.7 | 21.3 - 21.5 | 20.3 - 20.5 |
| rural_200 | 13.9 | 14.1 - 14.4 | 13.7 - 13.8 |

- Suite against f0785053: -0.13 to +0.51 ms, **still exit 3**: scene_estate_street +0.51 ms (limit 0.5), rural_700 one worst frame of 19.9 ms (average +0.27; the spike was there before, see TASK-294), v_stress 22.27 ms (limit 22.2; new view of TASK-294, no earlier row). Not recorded, the human decides. Not measured: PERFORMANCE, and the cost of an opened gap.
