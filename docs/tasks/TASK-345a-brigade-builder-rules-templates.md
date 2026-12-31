# TASK-345a: Brigade builder (1/6): slots, points and brigade rules

- **Status**: done
- **Layers**: core (rules, data, expansion)
- **Depends on**: TASK-281, TASK-285 (soft: TASK-295, TASK-296 – unit values may still move)
- **Sections**: GDD "Brigades (brigade builder, planned – TASK-345a to 345f)", GDD "Expansion: TO&E, platoons and the cap (TASK-254)", ARCHITECTURE "Two layers"
- **Model**: opus (battle setup serialization, deterministic expansion shared with replays)
- **Topic**: Two-layer game

## Goal

A brigade made of slots can be priced, checked against the rules and taken into a battle with exactly the vehicles and squads paid for.

## Context

Brigade builder: **345a (rules)** → 345b (saved templates, ready-made brigades) → 345c (builder screen) → 345d (Skirmish) → 345e (Campaign) → 345f (new brigades during the campaign). All numbers are in the GDD section "Brigades". The earlier rules (brigade types, companies bought by platoons) are dropped.

- New: `data/brigade/rules.tres` (`BrigadeRules`: budget, unit limit, rows with their slots, detachments with price) and a pure `Brigade` (faction, rows of slots, each empty or one detachment).
- Changed: `BattleSetup.Company` (a mark that it is one bought detachment), `CompanyExpansion`, `Scenario.from_setup`.

## Acceptance criteria (testable)

- [x] `BrigadeRules.shipped().problem()` is `""`: budget 350, limit 60 units, rows front line 12 and artillery 6, the 8 detachments of the GDD table; it rejects a price < 1, a size < 1 and a detachment without a row.
- [x] A detachment is one platoon of its unit: Rosomak and BTR-82A 3 vehicles + 3 squads, Abrams 4, T-72B3, K9, Homar-K, Msta-S and Uragan 3. No command vehicle is added.
- [x] `points()` and `units()`: 3 Rosomak + 3 Abrams + K9 + Homar-K = 249 points, 36 units.
- [x] `Brigade.validate(rules, budget)` returns `""` or the first code in this order: `unknown_faction` (only `poland`, `russia`), `bad_slot_count`, `unknown_detachment`, `wrong_faction`, `wrong_row`, `empty_brigade`, `too_many_units` (> 60), `over_budget`. `Brigade.problems()` returns all of them as `{code, row, slot}` (-1 for the whole brigade); empty exactly when `validate` is `""`.
- [x] Edges: 10 Rosomak (300 points, 60 units) is valid, one more K9 gives `too_many_units`; exactly 350 points is valid, 351 is not; there is no limit per type (12 T-72B3 = 252 points, 36 units is valid) and no compulsory type.
- [x] The place inside a row has no effect: two brigades with the same detachments in other slots give the same battle setup.
- [x] `Brigade.battle_companies(player, ref_prefix)`: one `BattleSetup.Company` per filled slot in a fixed order, ref `<prefix>/<n>`; max strength `max(1, round_half_up(max_hp × platoon slots / company slots))` = Rosomak 3, Abrams 3, K9 4, Homar-K 3, BTR-82A 3, T-72B3 2, Msta-S 4, Uragan 3.
- [x] `BattleSetup` JSON writes the detachment mark only when set (setups without brigades are byte-identical to before); `from_dict` returns null for a wrong type or the mark without `vehicle_level`.
- [x] A detachment is never scaled by the cap and forms one platoon; below max strength it fields proportionally fewer units, at least 1; the losses-back formula without losses returns the entry strength.
- [x] `from_setup` returns null when a detachment side is above `unit_cap` (`too_many_units`) or mixes detachments and whole companies (`mixed_company_sizes`).
- [x] A battle on `suwalki` with two 60-unit brigades fields all 120 units, gives the same state hash twice for the same seed, and `AutoResolve.resolve` accepts the setup.
- [x] Whole-company sides are unchanged (existing expansion tests pass).

## Playtest (for the human)

None – there is no screen yet (345c); the unit tests are the check.

## Player manual

None – the player cannot reach brigades until 345c / 345d.

## Out of scope

- Template names, files, ready-made brigades, AI draw, balance (345b). Screen (345c), Skirmish (345d).
- Brigades on the staff map, auto-resolve recalibration (345e). Today's formations keep the cap scaling.
- The Support row and its units (TASK-347a to 347c); BMP-3 as its own detachment; Lithuania and Belarus.

## Decisions

- 2026-12-28 (human): slots per category filled by drag and drop; one slot = one detachment; at most 60 units; the player fields exactly what was bought; prices set by hand in data.
- 2026-12-28 (human, accepted with the design): limits are only slots, points and 60 units; no limit per type. Balance is checked by simulation (TASK-345g).
- 2026-12-28 **[ASSUMPTION]**: detachment strength follows its share of the real company, so the operational layer and auto-resolve need no new fields.

## Implementation notes

**Parts**

- Data: `data/brigade/rules.tres` with `BrigadeRules`, `BrigadeRow`, `BrigadeDetachment` (`src/core/data/`). `size` = vehicles or squad + carrier pairs; `problem()` also requires it to equal the TO&E platoon size, because the expansion reads the TO&E, not the price list.
- `Brigade` (`src/core/brigade.gd`): `create`, `points`, `units`, `problems`, `validate`, `battle_companies`.
- `BattleSetup.Company.detachment` (JSON key `detachment`, written only when set). `CompanyExpansion.max_strength(company, definition)` is the strength limit used by `Scenario.from_setup` and `AutoResolve`. Plan errors `too_many_units`, `mixed_company_sizes`.
- Tests: `tests/unit/test_brigade.gd`, `tests/unit/test_brigade_battle.gd` (one played AI turn per side is a slow test, about 13 s).

**Decisions**

- Factions with brigades are those that own a detachment in the rules (today `poland`, `russia`); there is no separate list.
- `problems()`: row and slot are indices into `Brigade.rows` (order of `BrigadeRules.rows`); a wrong slot count names its row, a wrong number of rows is -1. With an unknown faction no slot is reported as `wrong_faction`. Unknown detachments cost 0 points and 0 units.
- `too_many_units` in a battle counts the units really fielded, so a weakened brigade counts less. A mixed side is reported before too many units. The other side may be made of whole companies; its cap factor ignores the detachments.
- `from_setup` also refuses a detachment without `vehicle_level` and one above its max strength.
- The order of `battle_companies` is the order of `BrigadeRules.detachments`.

**For 345b / 345c / 345d**

- Detachment ids: `rosomak`, `m1a2_sepv3`, `k9_thunder`, `homar_k`, `btr_82a`, `t72b3`, `2s19_msta_s`, `bm27_uragan`; row ids `front`, `artillery`. The mechanised ids differ from their `unit_type` (`pl_mech_infantry`, `ru_motor_rifle`).
- The caller of `battle_companies` sets the positions (or `ContactMap.build`), `vehicle_level = true` and `unit_cap = BrigadeRules.unit_limit`: with `unit_cap` 0 the scenario cap of 32 applies and a bigger brigade is refused.
- `Brigade.rows` is a plain array of slot arrays; the screen changes it directly and asks `problems()`.

**Open for TASK-345e (found in review)**: a detachment's strength has only 2 to 4 steps while it has 3 to 6 units, so carrying it from battle to battle rounds: a full Rosomak detachment that loses one vehicle comes back at strength 3 and fields 6 units again; a T-72B3 detachment of 2 tanks that loses one fields 2 again; an Abrams detachment at strength 2 that loses 1 of 3 fields 1. This follows the GDD formula. It has no effect in a single battle; before brigades fight several battles in a campaign, count strength in units (or in finer steps).

**Checks**: `tools/check.sh --full`: 5418 tests, 3 failed, all time budgets in code this task does not touch, on a loaded computer (`test_operational_routes`, `test_building_mass`, `test_real_scale_suwalki`). On a quiet computer, merged with 346f: `tools/check.sh` green, 5384 tests, 0 failed, and `test_real_scale_suwalki` passes alone. The test of every strength of every detachment was added after that run.
