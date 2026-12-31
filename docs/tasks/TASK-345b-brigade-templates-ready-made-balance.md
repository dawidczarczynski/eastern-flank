# TASK-345b: Brigade builder (2/6): saved templates and ready-made brigades

- **Status**: done
- **Layers**: core (template format, ready-made data), presentation (template files on disk)
- **Depends on**: TASK-345a
- **Sections**: GDD "Brigades (brigade builder, planned – TASK-345a to 345f)", ARCHITECTURE "Two layers"
- **Model**: sonnet
- **Topic**: Two-layer game

## Goal

Brigades can be saved under a name, each faction has four ready-made ones for the AI and as a starting point.

## Context

Brigade builder: 345a (rules) → **345b (templates)** → 345c (builder screen) → 345d (Skirmish) → 345e (Campaign) → 345f (new brigades during the campaign).

- Template JSON and validation are pure core; the files follow `src/presentation/campaign_saver.gd` (atomic write, problem codes, never a crash).

## Acceptance criteria (testable)

- [x] Template JSON: `{"version": 1, "name", "faction", "rows": {"front": [12 × null or detachment id], "artillery": [6 × …]}}`; `to_dict` → `from_dict` round-trips; no emblem.
- [x] `from_dict` rejects only structure (missing or wrong-typed field, wrong number of slots) as `corrupt`, another version as `unsupported_version`; the name is trimmed, 1–40 characters (`bad_name`).
- [x] A template that breaks today's rules (unknown detachment, over budget) still loads unchanged, carries `Brigade.problems()` and is not playable; nothing is trimmed or rewritten.
- [x] Store in `user://brigades/`: save, list (sorted by name), overwrite, delete; files `brigade_<n>.json` (lowest free n); another template with the same name (any case) is `name_taken`.
- [x] Writes go to `<path>.tmp` then rename; a leftover `.tmp` is ignored; a corrupt file is listed with its code and left on disk; tests use a temporary folder.
- [x] `data/brigades/` holds the 8 ready-made brigades of the GDD table (4 for Poland, 4 for Russia), each valid at 350 points, costing 320–350 with the points and units in that table.
- [x] AI draw (pure): `draw(faction, budget, seed, player)` picks one of the faction's ready-made brigades that are valid at `budget`, from its own RNG seeded from seed and player; same input = same pick; over seeds 1..100 all 4 appear; none valid returns null.

## Playtest (for the human)

None – there is no screen yet (345c); the unit tests are the check.

## Player manual

None – the player meets templates and ready-made brigades in 345c / 345d.

## Out of scope

- Builder screen, save / load UI, warnings on screen (345c).
- Ready-made brigades for other point limits, Skirmish setup (345d).
- Auto-resolve calibration for detachments (345e).
- Balance: simulation of brigade battles, bands, tuning (TASK-345g).
- Unit stat changes (TASK-295).

## Decisions

- 2026-12-31 (human): balance is done completely separately, in TASK-345g; the ready-made brigades ship with the numbers of the GDD table.
- 2026-12-28 (human): the player saves own templates; a template broken by an update is kept with a warning and reason, unplayable until fixed; 4 ready-made per faction; the AI draws one of equal points from the game seed.
- 2026-12-28 **[ASSUMPTION]**: template = name, faction, slots; "equal points" = a ready-made brigade within 30 points under the 350 budget.

Open: none.

## Implementation notes

**Parts**

- `BrigadeTemplate` (`src/core/brigade_template.gd`): `create(name, brigade)`, `name_problem(name)`, `from_dict(data, rules)` → `{template, error}`, `to_dict()`, `problems(rules, budget)`, `playable(rules, budget)`; budget -1 = the budget of the rules.
- `BrigadeStore` (`src/presentation/brigade_store.gd`, static, `dir` injectable): `list_all(dir)` → `[{path, template, error}]`, `save(template, dir)` → `{error, path}`, `overwrite(path, template)` → error, `delete(path)`, `name_taken(name, dir, except_path)`.
- `ReadyBrigades` / `ReadyBrigade` (`src/core/data/`), data in `data/brigades/ready.tres`; `BrigadeDraw.draw` (`src/ai/brigade_draw.gd`).
- Tests: `tests/unit/test_brigade_template.gd`, `test_brigade_store.gd`, `test_ready_brigades.gd`.

**Decisions**

- A slot holding `""` is `corrupt`: reading it as empty would rewrite the file. Extra top-level keys are ignored (and dropped by an overwrite); an extra or missing row is `corrupt`.
- Errors beyond the criteria: `list_all` `unreadable`; `overwrite` `missing`; `save` / `overwrite` `bad_name`, `write_failed`. Broken files are listed after the loaded ones and do not take a name, but keep their number.
- The ready-made brigades have a `display_name` (Steel Wall, Town Fighters, Long Reach, Balanced, Tank Fist, Wave, Fire Storm, Balanced); the GDD table gives ids only, so 345c / 345d may rename them.
- `draw` picks any ready-made brigade valid at `budget`; the "within 30 points" assumption holds at 350 and is not checked as a separate filter.

**For 345c**: `Brigade` is changed in place (`brigade.rows`); `ReadyBrigade.brigade()` returns a new one each time. A template is judged with `problems(rules, budget)`, not at load.

**For 345g**: if tuning changes the slots per row, templates saved before stop loading (`corrupt`, by the criterion).

**After the review**: a failed write (full disk) no longer replaces the old file, also for campaign saves (`campaign_saver.gd`); two files with the same name can each be saved again; a folder named like a template file is passed over. For 345c: do not keep a file path across a delete, numbers are reused; `BrigadeTemplate.create` keeps the caller's `Brigade`, so copy it before editing on.
