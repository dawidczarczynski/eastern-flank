# TASK-254: Battle unit = one vehicle or squad (design study)

- **Status**: idea
- **Layers**: design (GDD, follow-up tasks); later core / ai / presentation
- **Depends on**: – (soft: TASK-208 continuous positions, TASK-209 tactical AI positions, TASK-210 view selection)
- **Sections**: GDD "Open questions" (Realistic scale – A unit is a company / How a company is drawn), GDD "Units", GDD "Operational layer"
- **Model**: opus (game-designer)
- **Tags**: units, tactical-rules, battle-look

## Goal

The human decided on 2026-12-05 to control **each vehicle and each squad separately** in battle instead of a company (reverses the 2026-11-10 Option A, goes past the platoon Option B). A company on the operational map expands into its real vehicles and squads when a battle starts. This study works out the rules and splits the work into tasks; it replaces TASK-136 (company drawn as a group of models).

## Questions to settle (game-designer, with the human via /refine-task)

- [ ] Expansion: how a company / formation of the operational layer becomes battle units (real TO&E per unit type: e.g. a tank company = 10–14 tanks, a mech company = BWP / BMP + squads; or a scaled-down count), and how losses flow back to the operational layer after the battle.
- [ ] Unit stats: HP / attack / defense per single vehicle and squad (the current `data/units/*.tres` values are company-level, HP 10 = strength); derivation rules ("Stat derivation rules") and the calibration points.
- [ ] Control at ~3–12× more units: multi-select, group orders (platoon / company as a selection group, formations, "follow the leader"), turn length, AI turn time, the "one unit per hex" rule replaced by a footprint in continuous space (TASK-208).
- [ ] Positions: a unit never stands inside a tree trunk, water or a building (forest, tree features TASK-199b / TASK-221, water TASK-223e, buildings TASK-195) – a rule of the navigation / placement (TASK-206 / TASK-208), not only a view fix.
- [ ] AI: tactical AI with many small units (TASK-209 builds on positions); cost of planning per turn.
- [ ] Performance: frame time at 46 / 24 / 7 / 1.0 on Suwałki and the default battle with the expanded armies ≤ 16.7 ms avg on the RX 580 (taken over from TASK-136 / TASK-138), using the instanced unit drawing of TASK-232 and the stress battle of TASK-230.
- [ ] Wrecks and damage: a destroyed vehicle leaves its wreck where it stood (TASK-065 rule), a squad casualties look.
- [ ] Output: GDD sections updated (Units, Open questions, Operational layer hand-over), ADR for the change of the tactical unit, follow-up tasks in BACKLOG with dependencies (core expansion, stats data, AI, selection UI, view).

## Playtest (for the human)

None – design study; the follow-up tasks carry the playtests.

## Player manual

None until the follow-up tasks land.

## Out of scope

- Implementation; the real-size effects (TASK-137) and the `true` default (TASK-138) go ahead independently.
