# TASK-365: No trees in front of a unit in a forest when the camera is close

- **Status**: to playtest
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
