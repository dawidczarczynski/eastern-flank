# ADR 0046: Tactical unit = vehicle / squad

- **Status**: accepted (decisions by the human 2026-12-05; numbers by the design study 2026-12-22, reviewed by the human 2026-12-22). The cap factor k is per side (decided by the simulation in TASK-295, 2027-01-02). One point stayed open on purpose: one marker per platoon vs per unit when zoomed out – decided with the human in the multi-select view task TASK-290.
- **Date**: 2026-12-22
- **Task**: TASK-254 (design study); built by TASK-281 … TASK-297

## Context

Since the vision decisions of 2026-10-30 a battle unit was a **company**: HP = strength, one model representing it; on 2026-11-10 (Option A) the human kept the company and planned to draw it as a group of 3–4 real-size models (TASK-136), rejecting Option B (platoons as units). With real-size visuals (ADR 0021, TASK-110 / 111) one model standing for 10–14 vehicles reads wrong, and the human wants to command the vehicles themselves. On 2026-12-05 (interview, TASK-254) the human went past Option B to the single vehicle / squad.

## Decision

- **A battle unit is one vehicle or one squad.** An operational company expands into them when a battle starts: real TO&E per company type (data), scaled per side by `k = min(1, unit_cap / Σ real counts)`, `unit_cap` 60 for contact battles and 32 for scenario battles, at least one unit per company part; squads are paired with their IFV / APC, which is its own unit (Rosomak; BTR-82A for the Russian motor rifle company, BMP-3 later as a separate TO&E variant); an Uragan battery has 6 launchers. A per-battle k (one factor for both sides) stays a data variant that is not used: TASK-295 measured both and the criterion picked per side.
- **Platoons exist as data** from the expansion (`<company key>/p<n>`); they are the unit of command points: every order costs one point per platoon it commands, **with no free follow-up orders** (a second order to the same platoon in the same turn costs again); a group order without enough points is rejected whole; N per turn is scaled by platoons / companies.
- **Small HP and shots per weapon**: element HP 2–4 (squads 4), 2 shots per unit (1 when damaged), hit chance per shot from a margin table (19 / 20 / 40 / 55 / 75 / 85 %), 1 HP per hit; calibrated so a unit does the same share of damage as a company does today (four reference matchups within ± 2 %, the rest within ± 10 %). Move, attack, defense and range keep their company values.
- **Damage states**: HP ≤ max / 2 → shots halved (tanks, MLRS, guns, squads) or move −1 (IFVs).
- **Fire support becomes an area salvo**: every unit (friendly units too, an assumption) within a radius of the aimed unit (tube artillery 100 m, MLRS 150 m) takes 2 shots at attack 4 on the normal hit table (TASK-297).
- **The operational layer stays company-level**: company stats stay in the unit data; a played battle returns company strengths by `max(1, round_half_up(s_in × Σ w_i·hp_i / max_hp_i / Σ w_i))` with weight 2 for a squad and 1 for its IFV / APC and every other unit, 0 when all are destroyed; auto-resolve keeps its company rounds and is recalibrated against played expanded battles. TASK-095's contract (strengths only) is unchanged.
- **Rollout behind a dev flag**: expansion, combat and stats on hexes first; group orders, placement with footprint radii, the platoon-level AI and multi-select after the continuous-space cutover (TASK-208 / 209 / 210); the flag goes when the balance pass and the frame-suite gate pass (TASK-296).

Numbers: GDD "Units" → "Vehicle-level battle units" and "Stat derivation rules" → "Single-unit rules".

## Consequences

- 4–10× more units per battle (25–35 per side in scenario battles, up to 60 in contact battles): AI budget ≤ 2 s per turn (platoon then unit planning), frame budget ≤ 16.7 ms on the RX 580 with the expanded armies, unit draws per unit no worse than TASK-232.
- New unit class `ifv` with three new units (data, catalog entries, procedural models).
- Per-side k equalises unit counts between a "mass" side and a "quality" side; both reached the balance band once the compositions were tuned for them (TASK-295), so per side stays and the compositions carry the balance.
- Without free orders a platoon that moves and fires spends 2 command points; the scaled N buys fewer platoon actions than a company's activation did (watched by TASK-295 when a setup sets N).
- Fire support needs continuous positions for its circle (TASK-208) and introduces the first friendly-fire case.
- Combat forecast, AI target scoring and command points change their inputs (shots, platoons), not their form; replays recorded before the flag is on stay valid because the flag is off in them.
- "One unit per hex" ends with footprint radii (TASK-208 / 291); wrecks are visual only until then.

## Superseded

- Vision decision 2026-10-30 "a tactical unit is a company" (GDD "Vision decisions" → Unit scale).
- 2026-11-10 Option A (company drawn as a group of 3–4 models) and TASK-136 (dropped, merged into TASK-254).
- Option B (platoon as the tactical unit), never adopted.
