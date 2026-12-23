# TASK-138: Wire MapScale into the battle and make `true` the default scale preset

- **Status**: done
- **Layers**: presentation (`MapScale.apply_map_id`, `VisualScale` default, `DevTunables`, tests)
- **Depends on**: TASK-111, TASK-134, TASK-135 (TASK-136 / TASK-137 no longer block it – re-scoped 2026-12-05, see below; TASK-136 was then dropped for TASK-254)
- **Sections**: GDD "Open questions" (Realistic scale); ADR 0021
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

The battle scene uses real scale by default on every map: `MapScale.apply_map_id` runs when a battle is built, and `true` replaces `balanced` as the default preset.

**Re-scoped 2026-12-05.** The game already plays at `true`: `DevTunables.true_size` defaults to `true` since commit c854585, so `BattleController._ready` applies `VisualScale.TRUE_PRESET` in every battle, while `VisualScale.DEFAULT_PRESET` is still `&"balanced"`. Since then every "Real-scale look" task (battle-look tag) is built and checked for `true` only, and the `balanced` / `current` paths are no longer looked at. This task makes the code say what the game does, so the look tasks stop piling up `true`-only branches against an unseen default. The frame budget of the larger armies moved to TASK-254 (vehicle-level units, which replaced TASK-136), the effects' budget stays in TASK-137.

## Acceptance criteria (testable)

- [ ] `MapScale.apply_map_id` is called on battle start; metres per unit = 144.34 (± 0.01) for `suwalki_battle` and for generated maps.
- [ ] `VisualScale.DEFAULT_PRESET` is `true`; `DevTunables.true_size` no longer decides the default (it stays only as the devtools switch, or is removed); `balanced` and `current` remain selectable for dev use (devtools switch, `SCREENSHOT_SCALE_PRESET`).
- [ ] Decision recorded (ADR 0021 amendment or a new ADR): `balanced` / `current` are dev-only presets; new look tasks are written and verified for `true` only and need not keep the other presets looking right, only working (no crash, no test failure).
- [ ] Inventory in Implementation notes: the `true`-only branches in `src/presentation/` (grep `TRUE_PRESET` / `is_true`); each one whose `else` path is dead under the new default is listed, and those that are trivial to collapse are collapsed (no visual change at `true`).
- [ ] Tests that assumed the old default are updated; core tests, replays and `tools/simulate.sh` results are unchanged (presentation only).
- [ ] The battle scene at `true` draws the same as before (screenshot of the default battle before / after Read and compared); `tools/readme_screenshot.sh` re-run only if the image changes.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Start the default battle and Suwałki: the look is unchanged from today (it already ran at `true`).
2. Devtools: the scale switch still offers `balanced` and the battle still starts with it.

## Player manual

§10 "Screen": units and terrain are drawn at their real size; use the markers to find units when zoomed out (TASK-111 text).

## Out of scope

- Rule changes; platoon-level units.

## Implementation notes

**Finding.** TASK-268 (2026-12-13) already removed the presets: `VisualScale` is real size only, computed from `MapScale`, with no `DEFAULT_PRESET`, `balanced`, `current` or `DevTunables.true_size` left (ADR 0021 amendment records that `balanced` / `current` are gone, which supersedes the "dev-only presets" criterion). The only thing still missing was the wiring: nothing in `src/` called `MapScale.apply_map_id`, so a battle always ran at `DEFAULT_METRES_PER_UNIT` (144.34, correct for Suwalki and generated maps, wrong for any map of another scale).

**Changed.**
- `src/presentation/battle_controller.gd`: `_ready` calls `MapScale.apply_map_id(setup.map_id)` right after the initial state is built (empty id for scenario-named battles -> default), before the map, trees, units are sized.
- `tests/unit/test_map_scale.gd`: generated map (`&""`) and `suwalki_battle` give 144.34 through `apply_map_id`; a source check that the controller applies the scale at start.

**`true`-only inventory.** `grep TRUE_PRESET|is_true|true_size` in `src/`, `scenes/`, `tools/`, `tests/` finds nothing (all collapsed by TASK-268); only the stale comment in `tests/unit/test_infantry_fire.gd` mentions `DevTunables.true_size`.

**Screenshot.** Default battle (`tools/screenshot.sh`) Read: renders normally, unchanged look (no visual change, so README screenshot not re-run).

[NIGHT DECISION] Criteria about `DEFAULT_PRESET` / `balanced` selectable in devtools are void (removed by TASK-268, human-approved); not reintroduced.
[NIGHT DECISION] No ADR added; the TASK-268 amendment already covers it.
[NIGHT DECISION] README screenshot skipped: no visible change.

**Frame suite** (`--compare` exit 0, then `--record`; deltas vs last row, draws +0 everywhere, 0 compiles): start 9.36 ms (+0.00), overview 8.20 (+0.00), mid 12.30 (-0.10), shore 11.45 (-0.07), in_forest 12.87 (+0.07), crop_field 12.11 (-0.03), village 11.36 (+0.00), first_fight 12.99 (+0.19), stress 14.51 (-0.08), town 9.60 (-0.03). Expected: the scale value is unchanged (144.34).

**Playtest.** 1. Start the default battle and Suwalki: look unchanged. 2. Start a generated-map battle: same sizes of units and trees as before.

