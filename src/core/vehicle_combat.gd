class_name VehicleCombat
extends RefCounted
## Combat numbers of a vehicle-level battle (TASK-282, ADR 0046, GDD "Single-unit rules" and
## "Damage states"), used by AttackCommand, CombatForecast and FireSupportCommand while
## GameState.vehicle_level is on. A unit fires its weapon's `element_shots` per strike; each shot
## hits on randi_range(1, DIE) <= hit_on, hit_on = round_half_up(HitTable chance of the margin x
## the range factor); a hit takes 1 HP. A unit is damaged at HP <= element HP / 2 (for the
## battle): EFFECT_SHOTS_HALVED fires ceil(shots / 2), EFFECT_MOVE_MINUS_1 moves 1 less (min 1).
## Pure: no rng.

## Faces of a shot's roll (percent).
const DIE := 100


## Whether `unit` is damaged: hp <= element_hp / 2 (4 HP: <= 2; 2 and 3 HP: 1).
static func is_damaged(unit: Unit) -> bool:
	return is_damaged_at(unit.definition, unit.hp)


## Whether a unit of `definition` at `hp` is damaged.
static func is_damaged_at(definition: UnitDefinition, hp: int) -> bool:
	return hp * 2 <= definition.element_hp


## Shots of a unit of `definition` at `hp`: element_shots, halved (rounded up) when damaged with
## EFFECT_SHOTS_HALVED.
@warning_ignore("integer_division")
static func shots_at(definition: UnitDefinition, hp: int) -> int:
	var shots := definition.element_shots
	if (
		is_damaged_at(definition, hp)
		and definition.damaged_effect == UnitDefinition.EFFECT_SHOTS_HALVED
	):
		return (shots + 1) / 2
	return shots


## Move points `unit` gets at the start of its owner's turn: the definition's, 1 less (min 1) for
## a damaged unit with EFFECT_MOVE_MINUS_1 in a vehicle-level battle.
static func move_points(state: GameState, unit: Unit) -> int:
	var points := unit.definition.move_points
	if (
		state.vehicle_level
		and is_damaged(unit)
		and unit.definition.damaged_effect == UnitDefinition.EFFECT_MOVE_MINUS_1
	):
		return maxi(1, points - 1)
	return points


## Raw attack margin (no minimum): attack + modifier - (AttackCommand.defence of the victim).
static func margin(state: GameState, striker: Unit, victim: Unit, modifier: int = 0) -> int:
	return striker.definition.attack + modifier - AttackCommand.defence(state, victim)


## A d100 roll at or below this hits: round_half_up(HitTable chance x range factor), the factor
## 1 up to the effective range and 0.5 at the maximum (span / over as in AttackCommand.hit_faces).
## Integer maths only.
@warning_ignore("integer_division")
static func hit_on(chance: int, span: int, over: int) -> int:
	if span <= 0 or over <= 0:
		return chance
	# round_half_up(chance * (2 span - over) / (2 span)) = floor((2 chance (2 span - over) +
	# 2 span) / (4 span)).
	return clampi((2 * chance * (2 * span - over) + 2 * span) / (4 * span), 0, DIE)
