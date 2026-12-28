# TASK-345a: Brigade builder (1/6): slots, points and brigade rules

- **Status**: ready
- **Layers**: core (rules, data, expansion)
- **Depends on**: TASK-281, TASK-285 (soft: TASK-295, TASK-296 – unit values may still move)
- **Sections**: GDD "Brigades (brigade builder, planned – TASK-345a to 345f)", GDD "Expansion: TO&E, platoons and the cap (TASK-254)", ARCHITECTURE "Two layers"
- **Model**: opus (battle setup serialization, deterministic expansion shared with replays)
- **Topic**: Two-layer game

## Goal

A brigade made of slots can be priced, checked against the rules and taken into a battle with exactly the vehicles and squads paid for.

## Context

Brigade builder: **345a (rules)** → 345b (templates, balance) → 345c (builder screen) → 345d (Skirmish) → 345e (Campaign) → 345f (new brigades during the campaign). All numbers are in the GDD section "Brigades". The earlier rules (brigade types, companies bought by platoons) are dropped.

- New: `data/brigade/rules.tres` (`BrigadeRules`: budget, unit limit, rows with their slots, detachments with price) and a pure `Brigade` (faction, rows of slots, each empty or one detachment).
- Changed: `BattleSetup.Company` (a mark that it is one bought detachment), `CompanyExpansion`, `Scenario.from_setup`.

## Acceptance criteria (testable)

- [ ] `BrigadeRules.shipped().problem()` is `""`: budget 350, limit 60 units, rows front line 12 and artillery 6, the 8 detachments of the GDD table; it rejects a price < 1, a size < 1 and a detachment without a row.
- [ ] A detachment is one platoon of its unit: Rosomak and BTR-82A 3 vehicles + 3 squads, Abrams 4, T-72B3, K9, Homar-K, Msta-S and Uragan 3. No command vehicle is added.
- [ ] `points()` and `units()`: 3 Rosomak + 3 Abrams + K9 + Homar-K = 249 points, 36 units.
- [ ] `Brigade.validate(rules, budget)` returns `""` or the first code in this order: `unknown_faction` (only `poland`, `russia`), `bad_slot_count`, `unknown_detachment`, `wrong_faction`, `wrong_row`, `empty_brigade`, `too_many_units` (> 60), `over_budget`. `Brigade.problems()` returns all of them as `{code, row, slot}` (-1 for the whole brigade); empty exactly when `validate` is `""`.
- [ ] Edges: 10 Rosomak (300 points, 60 units) is valid, one more K9 gives `too_many_units`; exactly 350 points is valid, 351 is not; there is no limit per type (12 T-72B3 = 252 points, 36 units is valid) and no compulsory type.
- [ ] The place inside a row has no effect: two brigades with the same detachments in other slots give the same battle setup.
- [ ] `Brigade.battle_companies(player, ref_prefix)`: one `BattleSetup.Company` per filled slot in a fixed order, ref `<prefix>/<n>`; max strength `max(1, round_half_up(max_hp × platoon slots / company slots))` = Rosomak 3, Abrams 3, K9 4, Homar-K 3, BTR-82A 3, T-72B3 2, Msta-S 4, Uragan 3.
- [ ] `BattleSetup` JSON writes the detachment mark only when set (setups without brigades are byte-identical to before); `from_dict` returns null for a wrong type or the mark without `vehicle_level`.
- [ ] A detachment is never scaled by the cap and forms one platoon; below max strength it fields proportionally fewer units, at least 1; the losses-back formula without losses returns the entry strength.
- [ ] `from_setup` returns null when a detachment side is above `unit_cap` (`too_many_units`) or mixes detachments and whole companies (`mixed_company_sizes`).
- [ ] A battle on `suwalki` with two 60-unit brigades fields all 120 units, gives the same state hash twice for the same seed, and `AutoResolve.resolve` accepts the setup.
- [ ] Whole-company sides are unchanged (existing expansion tests pass).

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
- 2026-12-28 (human, accepted with the design): limits are only slots, points and 60 units; no limit per type. Balance is checked by simulation (345b).
- 2026-12-28 **[ASSUMPTION]**: detachment strength follows its share of the real company, so the operational layer and auto-resolve need no new fields.

## Implementation notes

_Not started._
