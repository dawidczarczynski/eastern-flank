# TASK-345g: Brigade builder: balance of detachment prices and ready-made brigades

- **Status**: idea
- **Layers**: ai (simulation), data
- **Depends on**: TASK-345b (soft: TASK-292, TASK-295)
- **Sections**: GDD "Brigades (brigade builder, planned – TASK-345a to 345f)"
- **Model**: sonnet
- **Topic**: Two-layer game

## Goal

Simulation shows that no ready-made brigade and no extreme composition dominates.

## Context

Split from TASK-345b by the human (2026-12-31): balance is done completely separately, not as part of the builder series. Not to be started without the human asking for it. Battles of about 120 units with the tactical AI are slow; measure the time of one match first (TASK-292 aims at 2 s or less per AI turn).

## Acceptance criteria (testable)

- [ ] `tools/simulate.sh N --scenario=brigade_battle --brigades=pl_steel_wall,ru_tank_fist` plays the contact-battle map with the first brigade as attacker, vehicle-level on; unknown ids, not exactly two, or `--brigades` with another scenario (or with `--factions`) exit 2.
- [ ] Balance run: 16 Poland v Russia pairings × both attack orders × 15 seeds (480 matches), 0 errors, draws ≤ 15 %.
- [ ] Balance bands, over decided matches: each faction 40–60 %; each ready-made brigade 35–65 % over all its matches.
- [ ] No dominant extreme: one-sided brigades per faction (as many tanks, infantry or artillery as the rules allow, e.g. 12 T-72B3; this replaces a limit per type) (test fixtures, not shipped) win ≤ 65 % against the 4 enemy ready-made brigades (same seeds, both orders).
- [ ] Tuning changes only detachment prices, slots per row and ready-made compositions (not unit stats); after 3 rounds still outside a band → keep the best, record the tables and report to the human; GDD prices and table updated to what ships.

## Playtest (for the human)

Optional: `tools/simulate.sh 3 --scenario=brigade_battle --brigades=pl_long_reach,ru_fire_storm --verbose` – three results, 0 errors.

## Player manual

None, unless prices change.

## Out of scope

- Unit stat changes (TASK-295). Auto-resolve calibration for detachments (TASK-345e).

## Implementation notes

_Not started._
