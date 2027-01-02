# TASK-364: Auto-resolve that agrees with the played vehicle-level battle

- **Status**: idea
- **Layers**: core + ai
- **Depends on**: TASK-287, TASK-295
- **Sections**: GDD "Battle hand-off and auto-resolve"
- **Model**: opus
- **Topic**: Two-layer game / balance
- **Tags**: units, tactical-rules

## Goal

Playing a contact battle and auto-resolving it give the same expected winner and losses.

## Context

TASK-287 measured both (200 fresh seeds per case, AI against AI). The losses of the contact battle agree (−5 % / 0 %), the winner does not: played, the defender wins 97.5 % (191 of 200 battles end at the turn limit); auto-resolved, the attacker wins 55.5 %. In the default battle and the pair "Abrams v 2 T-72B3" auto-resolve picks the other side as the winner. `default_rounds`, `break_share` and `vehicle_loss_scale` treat both sides alike and cannot change that.

Two causes are mixed:

1. Auto-resolve reads company stats, the played battle the weapons and armour of single vehicles.
2. The attacking AI seldom takes the objective within the 12 turns of a contact (TASK-295, "Open").

## Open questions (for /refine-task)

1. Order: first the attacking AI / the turn limit, then auto-resolve? Claude's proposal: yes, else auto-resolve copies a weakness of the AI.
2. Input per side: firepower of a company computed from its expanded vehicles, or a table of company against company measured in played battles? Claude's proposal: computed from the vehicles.
3. Should running out of turns count as a win of the defender in auto-resolve, as it does in the played battle?
