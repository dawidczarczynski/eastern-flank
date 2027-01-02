# TASK-287: Auto-resolve recalibration against played vehicle-level battles

- **Status**: done
- **Layers**: core (simulation harness), data
- **Depends on**: TASK-282, TASK-284, TASK-286, TASK-295
- **Sections**: GDD "Battle hand-off and auto-resolve" (Vehicle-level battles and auto-resolve), "Units" → "Vehicle-level battle units"
- **Model**: opus
- **Topic**: Two-layer game / balance
- **Tags**: units, tactical-rules

## Goal

Choosing *Auto-resolve* instead of playing an expanded battle gives the same expected losses and winner, so the choice stays fair.

## Acceptance criteria (testable)

- [x] A harness plays the 5 cases (default battle, `contact_battle`, pairs (a) Abrams v 2 T-72B3, (b) 2 mech v 2 motor rifle, (c) Abrams + Homar-K v 2 motor rifle + Uragan) 200 seeds each, expanded AI v AI and auto-resolved, and prints mean strength loss per side and winner share.
- [ ] Targets: loss within ± 10 % relative, winner share within ± 5 points for every case; table before / after in Implementation notes. **Not met by any case after the balance pass (TASK-295); only the losses of `contact_battle` are in the band. Moved to TASK-364.**
- [x] Tuning only through `default_rounds` / `break_share` in `data/battle/auto_resolve.tres`; a new `loss_scale` field only if both cannot reach the band (recorded why).
- [x] Auto-resolve stays company-level and deterministic; `auto_mismatch` re-computation unchanged (existing tests green).

## Playtest (for the human)

None – numbers; the human compares a played and an auto-resolved contact once the flag is default (TASK-296).

## Player manual

Update the auto-resolve paragraph only if the rounds or break share change.

## Out of scope

- A vehicle-level auto-resolve (decision 7: stays company-level).

## Implementation notes

### Second run, after the AI and the balance pass (2027-01-02)

**Result: the target is not met by any of the 5 cases.** Shipped: `vehicle_loss_scale` 200 → **100**, `default_rounds` 12 and `break_share` 90 unchanged. Only the losses of `contact_battle` are within ± 10 %; its winner share is not.

P0 = Poland, P1 = Russia; loss = mean company strength lost per side ± standard error; played = expanded, AI v AI; 200 seeds per case, no battle cut by the harness.

Verification, seeds 10001–10200 (not used for tuning):

| Case | Resolver | Loss P0 (of) | Loss P1 (of) | Wins P0 / P1 / draw % | Loss gap P0 / P1 | Share gap |
|---|---|---|---|---|---|---|
| Default battle | played | 27.24 ± 0.37 (36) | 39.40 ± 0.12 (40) | 85.5 / 14.5 / 0.0 | – | – |
|  | auto before (200 %) | 35.01 ± 0.15 (36) | 26.93 ± 0.38 (40) | 6.5 / 88.0 / 5.5 | +29% / -32% | 79.0 |
|  | auto after (100 %) | 34.55 ± 0.09 (36) | 23.95 ± 0.31 (40) | 1.0 / 99.0 / 0.0 | +27% / -39% | 84.5 |
| `contact_battle` | played | 57.94 ± 0.35 (66) | 50.95 ± 0.26 (58) | 2.5 / 97.5 / 0.0 | – | – |
|  | auto before (200 %) | 49.00 ± 0.46 (66) | 57.30 ± 0.14 (58) | 92.0 / 4.0 / 4.0 | -15% / +12% | 93.5 |
|  | auto after (100 %) | 54.87 ± 0.56 (66) | 50.70 ± 0.45 (58) | 55.5 / 40.0 / 4.5 | -5% / -0% | 57.5 |
| (a) Abrams v 2 T-72B3 | played | 8.05 ± 0.12 (10) | 15.35 ± 0.10 (16) | 77.0 / 23.0 / 0.0 | – | – |
|  | auto before (200 %) | 9.84 ± 0.05 (10) | 7.31 ± 0.26 (16) | 6.0 / 93.5 / 0.5 | +22% / -52% | 71.0 |
|  | auto after (100 %) | 9.64 ± 0.04 (10) | 5.79 ± 0.20 (16) | 1.5 / 98.5 / 0.0 | +20% / -62% | 75.5 |
| (b) 2 mech v 2 motor rifle | played | 16.34 ± 0.21 (20) | 19.24 ± 0.11 (20) | 76.5 / 23.5 / 0.0 | – | – |
|  | auto before (200 %) | 14.78 ± 0.36 (20) | 14.52 ± 0.33 (20) | 45.5 / 50.0 / 4.5 | -10% / -25% | 31.0 |
|  | auto after (100 %) | 13.68 ± 0.28 (20) | 13.19 ± 0.28 (20) | 19.5 / 24.0 / 56.5 | -16% / -31% | 57.0 |
| (c) Abrams + Homar-K v 2 motor rifle + Uragan | played | 3.30 ± 0.08 (16) | 26.00 ± 0.00 (26) | 100.0 / 0.0 / 0.0 | – | – |
|  | auto before (200 %) | 13.47 ± 0.22 (16) | 21.19 ± 0.34 (26) | 52.0 / 45.0 / 3.0 | +308% / -18% | 48.0 |
|  | auto after (100 %) | 13.12 ± 0.19 (16) | 20.97 ± 0.31 (26) | 48.0 / 51.0 / 1.0 | +298% / -19% | 52.0 |

Tuning, seeds 1–200:

| Case | Resolver | Loss P0 (of) | Loss P1 (of) | Wins P0 / P1 / draw % | Loss gap P0 / P1 | Share gap |
|---|---|---|---|---|---|---|
| Default battle | played | 27.38 ± 0.37 (36) | 39.48 ± 0.12 (40) | 88.5 / 11.5 / 0.0 | – | – |
|  | auto before (200 %) | 35.04 ± 0.13 (36) | 27.17 ± 0.36 (40) | 6.5 / 90.0 / 3.5 | +28% / -31% | 82.0 |
|  | auto after (100 %) | 34.59 ± 0.09 (36) | 23.98 ± 0.31 (40) | 0.5 / 98.0 / 1.5 | +26% / -39% | 88.0 |
| `contact_battle` | played | 58.02 ± 0.36 (66) | 51.02 ± 0.25 (58) | 3.0 / 97.0 / 0.0 | – | – |
|  | auto before (200 %) | 48.18 ± 0.44 (66) | 57.50 ± 0.13 (58) | 95.5 / 2.5 / 2.0 | -17% / +13% | 94.5 |
|  | auto after (100 %) | 55.26 ± 0.49 (66) | 50.93 ± 0.41 (58) | 55.5 / 41.0 / 3.5 | -5% / -0% | 56.0 |
| (a) Abrams v 2 T-72B3 | played | 7.77 ± 0.12 (10) | 15.41 ± 0.10 (16) | 79.0 / 21.0 / 0.0 | – | – |
|  | auto before (200 %) | 9.87 ± 0.05 (10) | 7.75 ± 0.23 (16) | 3.5 / 95.5 / 1.0 | +27% / -50% | 75.5 |
|  | auto after (100 %) | 9.62 ± 0.05 (10) | 6.38 ± 0.19 (16) | 1.0 / 99.0 / 0.0 | +24% / -59% | 78.0 |
| (b) 2 mech v 2 motor rifle | played | 15.92 ± 0.22 (20) | 19.18 ± 0.12 (20) | 75.0 / 25.0 / 0.0 | – | – |
|  | auto before (200 %) | 14.72 ± 0.37 (20) | 14.14 ± 0.38 (20) | 46.0 / 51.5 / 2.5 | -8% / -26% | 29.0 |
|  | auto after (100 %) | 14.00 ± 0.28 (20) | 13.51 ± 0.28 (20) | 19.5 / 25.5 / 55.0 | -12% / -30% | 55.5 |
| (c) Abrams + Homar-K v 2 motor rifle + Uragan | played | 3.36 ± 0.07 (16) | 26.00 ± 0.00 (26) | 100.0 / 0.0 / 0.0 | – | – |
|  | auto before (200 %) | 14.12 ± 0.20 (16) | 20.41 ± 0.33 (26) | 39.5 / 55.5 / 5.0 | +320% / -21% | 60.5 |
|  | auto after (100 %) | 13.68 ± 0.17 (16) | 20.38 ± 0.33 (26) | 41.5 / 55.5 / 3.0 | +307% / -22% | 58.5 |

**How it was tuned** (tuning seeds only). `default_rounds` 6–24 × `break_share` 60–100 × `vehicle_loss_scale` 50–300, 32 combinations: none puts a case in the band. The contact battle was decisive, because an operation auto-resolves only contacts. There 12 : 90 : 100 keeps both losses within 5 % with a share gap of 56 points; the best gap of any combination is 48.5 points, with losses 30 % off.

**What 100 costs.** The share gap of the default battle and the pairs (a) and (c) grows by 4–6 points and of (b) by 26 points (more draws) against 200. These battles are never auto-resolved from an operation; (b) is the price.

**Why the winner differs.** Played, the contact defender wins 97.5 %: 191 of 200 battles end at the turn limit, which the defender wins. Auto-resolve compares company stats only. Side-symmetric numbers cannot close that.

- [NIGHT DECISION] The scale that TASK-287 tuned before the balance pass (200) is dropped: it made the contact's winner gap 93.5 points instead of 57.5.
- [NIGHT DECISION] Closed as `done` with the target criterion unticked: the harness, the measurement and the tuning allowed by this task are finished, the rest needs a rule change. It is TASK-364 (idea). TASK-296 is not held back by it.
- At 100 % a vehicle-level setup auto-resolves like a company-level one, so the operation balance measured in TASK-295 (43.2 % NATO of the decided ones) still applies; not simulated again.

docs/MANUAL.md: unchanged (rounds and break share did not change).

### First run, before the balance pass (2026-12-23, outdated numbers)

**Result: only `contact_battle` reaches the target; the other four cases do not.** Shipped: `default_rounds` 12 and `break_share` 90 unchanged, new `vehicle_loss_scale` 200 (percent), read only when the setup is vehicle-level.

P0 = Poland, P1 = Russia; loss = mean company strength lost per side ± standard error; played = expanded, AI v AI, at most 50 turns (1 of 2,000 battles was cut there). "Before" = scale 100 = the old rules. Sampling error of a winner share near 50 % at 200 seeds is about 3.5 points (about 1.4 at 96 %), so a share gap near ± 5 is not resolved sharply: the contact battle's 4.0 points may really be slightly above 5.

Verification, seeds 10001–10200 (not used for tuning):

| Case | Resolver | Loss P0 (of) | Loss P1 (of) | Wins P0 / P1 / draw % | Loss gap P0 / P1 | Share gap | In band |
|---|---|---|---|---|---|---|---|
| Default battle | played | 11.82 ± 0.21 (36) | 54.00 ± 0.00 (54) | 100.0 / 0.0 / 0.0 | – | – | – |
|  | auto before | 34.17 ± 0.12 (36) | 28.15 ± 0.47 (54) | 0.5 / 95.5 / 4.0 | +189% / -48% | 99.5 | no |
|  | auto after | 34.77 ± 0.18 (36) | 31.89 ± 0.67 (54) | 5.0 / 94.0 / 1.0 | +194% / -41% | 95.0 | no |
| `contact_battle` | played | 46.13 ± 0.35 (66) | 59.23 ± 0.08 (60) | 100.0 / 0.0 / 0.0 | – | – | – |
|  | auto before | 49.76 ± 0.54 (66) | 56.24 ± 0.31 (60) | 84.5 / 13.0 / 2.5 | +8% / -5% | 15.5 | no |
|  | auto after | 43.58 ± 0.57 (66) | 59.00 ± 0.14 (60) | 96.0 / 1.0 / 3.0 | -6% / -0% | 4.0 | yes |
| (a) Abrams v 2 T-72B3 | played | 5.40 ± 0.09 (10) | 16.00 ± 0.00 (16) | 100.0 / 0.0 / 0.0 | – | – | – |
|  | auto before | 9.64 ± 0.04 (10) | 5.79 ± 0.20 (16) | 1.5 / 98.5 / 0.0 | +79% / -64% | 98.5 | no |
|  | auto after | 9.84 ± 0.05 (10) | 7.31 ± 0.26 (16) | 6.0 / 93.5 / 0.5 | +82% / -54% | 94.0 | no |
| (b) 2 mech v 2 motor rifle | played | 17.49 ± 0.19 (20) | 19.12 ± 0.10 (20) | 66.0 / 34.0 / 0.0 | – | – | – |
|  | auto before | 13.68 ± 0.28 (20) | 13.19 ± 0.28 (20) | 19.5 / 24.0 / 56.5 | -22% / -31% | 46.5 | no |
|  | auto after | 14.78 ± 0.36 (20) | 14.52 ± 0.33 (20) | 45.5 / 50.0 / 4.5 | -15% / -24% | 20.5 | no |
| (c) Abrams + Homar-K v 2 motor rifle + Uragan | played | 2.19 ± 0.06 (16) | 26.00 ± 0.00 (26) | 100.0 / 0.0 / 0.0 | – | – | – |
|  | auto before | 13.12 ± 0.19 (16) | 20.97 ± 0.31 (26) | 48.0 / 51.0 / 1.0 | +498% / -19% | 52.0 | no |
|  | auto after | 13.47 ± 0.22 (16) | 21.19 ± 0.34 (26) | 52.0 / 45.0 / 3.0 | +514% / -18% | 48.0 | no |

Tuning, seeds 1–200:

| Case | Resolver | Loss P0 (of) | Loss P1 (of) | Wins P0 / P1 / draw % | Loss gap P0 / P1 | Share gap | In band |
|---|---|---|---|---|---|---|---|
| Default battle | played | 11.79 ± 0.19 (36) | 54.00 ± 0.00 (54) | 100.0 / 0.0 / 0.0 | – | – | – |
|  | auto before | 33.88 ± 0.15 (36) | 28.82 ± 0.52 (54) | 1.5 / 94.0 / 4.5 | +187% / -47% | 98.5 | no |
|  | auto after | 34.49 ± 0.21 (36) | 31.48 ± 0.65 (54) | 8.0 / 91.5 / 0.5 | +192% / -42% | 92.0 | no |
| `contact_battle` | played | 46.28 ± 0.37 (66) | 59.30 ± 0.08 (60) | 100.0 / 0.0 / 0.0 | – | – | – |
|  | auto before | 49.30 ± 0.52 (66) | 56.35 ± 0.24 (60) | 86.0 / 11.0 / 3.0 | +7% / -5% | 14.0 | no |
|  | auto after | 43.27 ± 0.53 (66) | 59.08 ± 0.13 (60) | 98.0 / 0.5 / 1.5 | -7% / -0% | 2.0 | yes |
| (a) Abrams v 2 T-72B3 | played | 5.41 ± 0.10 (10) | 16.00 ± 0.00 (16) | 99.5 / 0.5 / 0.0 | – | – | – |
|  | auto before | 9.62 ± 0.05 (10) | 6.38 ± 0.19 (16) | 1.0 / 99.0 / 0.0 | +78% / -60% | 98.5 | no |
|  | auto after | 9.87 ± 0.05 (10) | 7.75 ± 0.23 (16) | 3.5 / 95.5 / 1.0 | +82% / -52% | 96.0 | no |
| (b) 2 mech v 2 motor rifle | played | 17.22 ± 0.20 (20) | 19.07 ± 0.11 (20) | 64.5 / 35.0 / 0.5 | – | – | – |
|  | auto before | 14.00 ± 0.28 (20) | 13.51 ± 0.28 (20) | 19.5 / 25.5 / 55.0 | -19% / -29% | 45.0 | no |
|  | auto after | 14.72 ± 0.37 (20) | 14.14 ± 0.38 (20) | 46.0 / 51.5 / 2.5 | -15% / -26% | 18.5 | no |
| (c) Abrams + Homar-K v 2 motor rifle + Uragan | played | 2.21 ± 0.06 (16) | 26.00 ± 0.00 (26) | 100.0 / 0.0 / 0.0 | – | – | – |
|  | auto before | 13.68 ± 0.17 (16) | 20.38 ± 0.33 (26) | 41.5 / 55.5 / 3.0 | +519% / -22% | 58.5 | no |
|  | auto after | 14.12 ± 0.20 (16) | 20.41 ± 0.33 (26) | 39.5 / 55.5 / 5.0 | +539% / -21% | 60.5 | no |

**What changed.**
- `AutoResolveCalibration` (`src/ai/auto_resolve_calibration.gd`): the 5 cases, played / auto rows, CSV, summary, gaps. `tools/calibrate_auto_resolve.sh --expanded` runs it (seed range, resumable `--out`, `--from` to compare other rules with recorded battles; docs/TOOLS.md).
- `AutoResolveRules.vehicle_loss_scale` (class default 100): `AutoResolve` multiplies the damage a company takes in a round, rounded half up, when `setup.vehicle_level`. It also covers fire-support damage and `resolve_from`. Flag off: the field is never read (tested), results unchanged.

**How it was tuned** (tuning seeds only). 132 pairs (`default_rounds` 2–60 × `break_share` 10–100): none puts any case in the band. Smallest share gap reachable per case: default 95.5, (a) 93.5, (b) 20, (c) 56 points; contact reaches a small share gap only with losses far outside the band. Then `vehicle_loss_scale` 100–300 × `break_share` 80–100 at 12 rounds: the contact battle is in the band at 175, 200 and 225 with `break_share` 90; 200 is the middle. No scale brings another case in.

**Why the other cases miss.** Auto-resolve picks the other winner: with company stats Russia wins the default battle and (a) in over 90 % of seeds, in the played expanded battle Poland wins 99.5–100 %. In (c) Poland always wins played, with 2 of 16 strength lost, and about half the time in auto-resolve. In (b) the companies have identical stats, so auto-resolve is even, while Poland wins 65 % played. Rounds, break share and a loss scale treat both sides alike, so they cannot move the advantage. Which part of the expanded battle (vehicle stats, hit table, ranges, cap factor, AI) causes it was not separated here.

- [AUTONOMOUS DECISION] `loss_scale` is added although it saves one case only: contacts are the only battles an operation auto-resolves. It is named and scoped `vehicle_…` so shipped company-level battles do not change.
- [AUTONOMOUS DECISION] `default_rounds` stays 12 although more rounds narrow (b): a pending contact has no turn limit, so auto-resolve uses `default_rounds`, while the played contact is limited to 12 turns (`contact.tres`).
- [AUTONOMOUS DECISION] The pair cases use the default battle's map, deployment columns and objectives (no attacker, no posture), Poland as player 0.
- [AUTONOMOUS DECISION] No target loosened, no case special-cased; the target criterion stays unticked.

**Open.**
- TASK-292 (vehicle-level AI) and TASK-295 (balance, k mode) change the played side: re-run the harness after them. Closing the other cases needs a side-dependent input (e.g. company firepower derived from the expansion), which is a rule change outside this task.
- Not measured: contacts with postures, defensive terrain, fire support or damaged companies; `contact_battle` has two full battalions and none of these.
- Dev-flag campaign records with an auto-resolved vehicle-level battle saved before this change no longer verify (`battle_diverged`); flag-off records are unaffected.

docs/MANUAL.md: unchanged (rounds and break share did not change; the scale works only behind the dev flag).
