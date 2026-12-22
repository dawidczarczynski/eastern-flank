# TASK-282: Combat per weapon: shots, hit-chance table, damage states

- **Status**: blocked
- **Layers**: core, data, ai (forecast)
- **Depends on**: TASK-283
- **Sections**: GDD "Stat derivation rules" → "Single-unit rules", "Combat" → "Per-element rolls", "Units" → "Vehicle-level battle units" (Damage states, Worked matchups)
- **Model**: opus
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules

## Goal

With the flag on, a vehicle or squad fires its weapon's shots with a hit chance from the margin, loses 1 HP per hit and gets weaker when damaged – so single units fight like today's companies on average.

## Acceptance criteria (testable)

- [ ] Hit table as data (margins ≤ 0 … ≥ 5: 19 / 20 / 40 / 55 / 75 / 85 %); `hit_on = round_half_up(p × range factor)`; one `randi_range(1, 100)` per shot, hit if ≤ `hit_on`.
- [ ] Shots = the unit's `element_shots` (2), 1 when damaged for tanks / MLRS / SP guns / squads; IFVs keep 2 and get move −1 (min 1).
- [ ] Damaged at `hp ≤ max_hp / 2` (4 HP → ≤ 2; 2 and 3 HP → 1); lasts the battle.
- [ ] Determinism: attacker draws exactly `shots` times (also after the target died), counter draws the defender's current shots after the hit; replay test.
- [ ] Forecast matches the GDD worked matchups ± 0.01: Abrams → T-72B3 1.10, destroy 0, counter 0.68; T-72B3 → Abrams 0.80 / 1.01; squad → T-72B3 0.38 / 1.08; Abrams → squad 1.50 / 0.27; Homar-K → Uragan 1.70, destroy 0.7225, counter 0.26; T-72B3 → Rosomak destroy 0.5625.
- [ ] Margin shifts work as today: Dig in +2 defence, Blind fire −1, Ambush +1, tile bonus.
- [ ] Fire support with the flag on (interim until the area salvo of TASK-297): the aimed unit only takes 2 shots at attack 4 on the hit table (shots per unit in `data/battle/conditions.tres`); v T-72B3 expected 0.38 hits, v MLRS 1.10.
- [ ] Flag off: company rolls unchanged (existing tests green).

## Playtest (for the human)

1. Flag on, Suwałki battle: hover a T-72B3 with an Abrams selected – the forecast shows about 1.1 expected hits, 0 % destroy.
2. Hit a tank twice: after the second hit (HP ≤ half) it fires one shot (forecast drops).

## Player manual

None while behind the flag (TASK-296: hit chance, shots, damage states).

## Out of scope

- The unit values themselves (TASK-283); the HUD forecast layout.

## Implementation notes

_Filled in by the agent when done._
