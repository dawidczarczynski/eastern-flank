# TASK-296: Vehicle-level battle units on by default, flag removed

- **Status**: blocked
- **Layers**: core, presentation, docs
- **Depends on**: TASK-290, TASK-294, TASK-295, TASK-297, TASK-287
- **Sections**: GDD "Units" → "Vehicle-level battle units"; ADR 0046
- **Model**: sonnet
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules

## Goal

Every battle is fought with single vehicles and squads; the company-unit battle code path goes away.

## Acceptance criteria (testable)

- [ ] The dev flag is gone; expansion, per-weapon combat, platoon command points and footprints always apply in battles.
- [ ] Company-level combat rolls remain only in auto-resolve; dead battle code and tests removed or rewritten.
- [ ] Replay fixtures regenerated; `MatchRecord` / `CampaignRecord` version bumped if old records no longer replay (documented).
- [ ] `tools/readme_screenshot.sh` re-run, `docs/images/gameplay.png` checked.
- [ ] ADR 0046 (accepted 2026-12-22) gets an "Implemented" note; GDD "Vehicle-level battle units" marked implemented.

## Playtest (for the human)

1. Start the Suwałki battle without any flag: about 30 units per side, platoons, IFVs next to squads.
2. Play an operation contact, play it out and auto-resolve another: strengths come back sensibly.

## Player manual

Rewrite the battle chapters in docs/MANUAL.md (by `game-designer`): companies split into vehicles / squads and platoons, the single-unit stat table, hit chance per shot, damage states, wrecks, multi-select and group orders, command points per platoon (every order costs, no free follow-ups), area fire support (radius, own units hit too), how losses return to the operation (a squad counts twice its carrier).

## Out of scope

- Mount / dismount, Ctrl groups, platoon hotkeys, follow-the-leader.

## Implementation notes

_Filled in by the agent when done._
