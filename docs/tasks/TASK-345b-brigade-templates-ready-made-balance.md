# TASK-345b: Brigade builder (2/6): saved templates, ready-made brigades and balance

- **Status**: blocked
- **Layers**: core (template format, ready-made data), ai (simulation), presentation (template files on disk)
- **Depends on**: TASK-345a (soft: TASK-292, TASK-295 – re-measure after them)
- **Sections**: GDD "Brigades (brigade builder, planned – TASK-345a to 345f)", ARCHITECTURE "Two layers"
- **Model**: sonnet
- **Topic**: Two-layer game

## Goal

Brigades can be saved under a name, each faction has four ready-made ones for the AI and as a starting point, and simulation shows that none of them dominates.

## Context

Brigade builder: 345a (rules) → **345b (templates, balance)** → 345c (builder screen) → 345d (Skirmish) → 345e (Campaign) → 345f (new brigades during the campaign).

- Template JSON and validation are pure core; the files follow `src/presentation/campaign_saver.gd` (atomic write, problem codes, never a crash).
- `tools/simulate.sh` today knows only `--scenario=suwalki_battle|contact_battle` and `--factions=`; it needs brigades as input.

## Acceptance criteria (testable)

- [ ] Template JSON: `{"version": 1, "name", "faction", "rows": {"front": [12 × null or detachment id], "artillery": [6 × …]}}`; `to_dict` → `from_dict` round-trips; no emblem.
- [ ] `from_dict` rejects only structure (missing or wrong-typed field, wrong number of slots) as `corrupt`, another version as `unsupported_version`; the name is trimmed, 1–40 characters (`bad_name`).
- [ ] A template that breaks today's rules (unknown detachment, over budget) still loads unchanged, carries `Brigade.problems()` and is not playable; nothing is trimmed or rewritten.
- [ ] Store in `user://brigades/`: save, list (sorted by name), overwrite, delete; files `brigade_<n>.json` (lowest free n); another template with the same name (any case) is `name_taken`.
- [ ] Writes go to `<path>.tmp` then rename; a leftover `.tmp` is ignored; a corrupt file is listed with its code and left on disk; tests use a temporary folder.
- [ ] `data/brigades/` holds the 8 ready-made brigades of the GDD table (4 for Poland, 4 for Russia), each valid at 350 points, costing 320–350 with the points and units in that table.
- [ ] AI draw (pure): `draw(faction, budget, seed, player)` picks one of the faction's ready-made brigades that are valid at `budget`, from its own RNG seeded from seed and player; same input = same pick; over seeds 1..100 all 4 appear; none valid returns null.
- [ ] `tools/simulate.sh N --scenario=brigade_battle --brigades=pl_steel_wall,ru_tank_fist` plays the contact-battle map with the first brigade as attacker, vehicle-level on; unknown ids, not exactly two, or `--brigades` with another scenario (or with `--factions`) exit 2.
- [ ] Balance run: 16 Poland v Russia pairings × both attack orders × 15 seeds (480 matches), 0 errors, draws ≤ 15 %.
- [ ] Balance bands, over decided matches: each faction 40–60 %; each ready-made brigade 35–65 % over all its matches.
- [ ] No dominant extreme: one-sided brigades per faction (as many tanks, infantry or artillery as the rules allow, e.g. 12 T-72B3; this replaces a limit per type) (test fixtures, not shipped) win ≤ 65 % against the 4 enemy ready-made brigades (same seeds, both orders).
- [ ] Tuning changes only detachment prices, slots per row and ready-made compositions (not unit stats); after 3 rounds still outside a band → keep the best, record the tables and report to the human; GDD prices and table updated to what ships.

## Playtest (for the human)

No screen yet. Optional: `tools/simulate.sh 3 --scenario=brigade_battle --brigades=pl_long_reach,ru_fire_storm --verbose` – three results, 0 errors.

## Player manual

None – the player meets templates and ready-made brigades in 345c / 345d.

## Out of scope

- Builder screen, save / load UI, warnings on screen (345c).
- Ready-made brigades for other point limits, Skirmish setup (345d).
- Auto-resolve calibration for detachments (345e; this task measures played battles only).
- Unit stat changes (TASK-295).

## Decisions

- 2026-12-28 (human): the player saves own templates; a template broken by an update is kept with a warning and reason, unplayable until fixed; 4 ready-made per faction; the AI draws one of equal points from the game seed.
- 2026-12-28 **[ASSUMPTION]**: template = name, faction, slots; "equal points" = a ready-made brigade within 30 points under the 350 budget.
- 2026-12-28 **[ASSUMPTION]**: balance is measured with the current tactical AI and re-run by hand after TASK-292 / 295.

Open: none.

## Implementation notes

_Not started._
