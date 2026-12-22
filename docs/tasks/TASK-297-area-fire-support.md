# TASK-297: Vehicle-level units: area fire support – a salvo on every unit within a radius

- **Status**: blocked
- **Layers**: core, data, ai
- **Depends on**: TASK-282, TASK-208
- **Sections**: GDD "Stat derivation rules" → "Single-unit rules" (Area fire support), "Battle hand-off and auto-resolve" (Battle conditions → Fire support in a played battle), "Units" → "Vehicle-level battle units" (Placement and deployment)
- **Model**: opus
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules, continuous-space

## Goal

With the flag on, a fire-support mission is a big salvo (human 2026-12-22): every unit inside a circle around the aimed enemy takes several shots, so artillery hits a platoon, not one vehicle.

## Acceptance criteria (testable)

- [ ] Data in `data/battle/conditions.tres`: per support type radius and shots per unit – `tube` r 100 m, 2 shots; `mlrs` r 150 m, 2 shots; attack 4; side's type in `Conditions` (`fire_support_type`, default `tube`).
- [ ] Aim = a known, living enemy unit's position; a unit is inside when its centre is ≤ r from it (99.9 m inside, 100.1 m outside; footprint ignored).
- [ ] Every living unit inside takes the shots, **own units too**; margin = 4 − (defense + tile bonus + Dig in), hit table of TASK-282, no range factor, 1 HP per hit, damage states.
- [ ] Determinism: units inside in ascending id order, exactly `shots` `randi_range(1, 100)` draws each (also after one dies); replay test.
- [ ] Existing rules unchanged: missions per battle, 1 per turn, no command point, no counter; rejections as today (`no_fire_support`, `fire_support_used_this_turn`, `not_your_turn`, target unseen / dead / friendly); one `fire_support_used` event plus per-unit hit events.
- [ ] Forecast helper (pure): expected HP lost per unit inside; tests against GDD calibration: T-72B3 platoon of 3 → 1.14 hits, company share 6.3 %; mech platoon (3 squads + 3 Rosomak) → company share 12 %; Uragan platoon of 2 → 27.5 %.
- [ ] AI aims at the enemy unit whose circle gives the highest expected enemy HP lost minus 2 × own HP lost (ties: lowest id); never fires when that score ≤ 0.
- [ ] Flag off: today's company mission (6 shots, d10) unchanged; auto-resolve unchanged.

## Playtest (for the human)

1. Flag on, a battle with fire support (operation contact): call a mission on a T-72B3 platoon – all tanks within about 100 m report hits, the platoon further off none.
2. Call it next to your own unit standing close to the enemy – your unit can be hit too.

## Player manual

None while behind the flag (TASK-296 writes: fire support hits every unit within 100 m – 150 m for rocket salvos – of the aimed enemy, own units included).

## Out of scope

- Aim scatter (open point in the GDD), the source of MLRS salvos (open point), the salvo's visual effect and an aiming circle in the view (later presentation task).

## Implementation notes

_Filled in by the agent when done._
