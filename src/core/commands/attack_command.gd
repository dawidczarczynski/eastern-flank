class_name AttackCommand
extends Command
## Attack on an enemy within range. Vehicle-level battles (GameState.vehicle_level, TASK-282):
## the striker fires its element shots (VehicleCombat) on a d100 against the hit table instead of
## the company rolls below; everything else (range, counter, determinism) is the same.
## Per-element rolls (TASK-089a, GDD "Combat"): each strength
## point (HP) of the striker rolls a die with max_hp faces on GameState.rng and hits on a roll
## <= hit_on(); damage = the number of hits (0 is possible). Range (TASK-131a): a shot is legal
## at min_hexes <= distance <= max_hexes and, for direct fire, with LineOfSight (fire_problem);
## beyond the effective range the hit chance falls linearly to 50 % at the maximum range
## (hit_faces). A full-strength company within its effective range therefore deals
## compute_damage() on average.
## Attacking is allowed once per turn and ends the attacker's movement.
## A surviving target that can fire back at the attacker (fire_problem) counters once with the
## HP it has left (see apply()) – unless the strike already ended the battle. Each strike is
## followed by BattleRules.after_strike. forecast() gives the exact odds without touching the rng.

## Slack of the metre range rules in centimetres: positions snapped to 1 cm put hex centres up to
## about 1 cm further apart (or closer) than whole tile pitches.
const _RANGE_TOLERANCE_CM := 1

var attacker_id: int
var target_id: int


func _init(p_attacker_id: int, p_target_id: int) -> void:
	attacker_id = p_attacker_id
	target_id = p_target_id


## Ids of living units the attacker can attack right now, ascending.
## Built on validate(), so every attack rule applies automatically.
static func valid_targets(state: GameState, attacker_id: int) -> Array[int]:
	var result: Array[int] = []
	for unit: Unit in state.units.values():
		if unit.is_alive() and AttackCommand.new(attacker_id, unit.id).validate(state) == "":
			result.append(unit.id)
	result.sort()
	return result


## Every grid coordinate the unit could hit from where it stands (fire_problem is ""), own tile
## excluded.
static func tiles_in_range(state: GameState, unit: Unit) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for c in state.grid.coords():
		if c != unit.coord and fire_problem(state, unit.definition, unit.coord, c) == "":
			result.append(c)
	return result


## Why a unit of `definition` standing on `from` cannot fire at the hex `to`: "out_of_range"
## (distance > max_hexes), "too_close" (distance < min_hexes) or "no_line_of_sight" (direct
## fire, LineOfSight); "" when it can.
static func fire_problem(
	state: GameState, definition: UnitDefinition, from: Vector2i, to: Vector2i
) -> String:
	var d := Hex.distance(from, to)
	if d > definition.max_hexes():
		return "out_of_range"
	if d < definition.min_hexes():
		return "too_close"
	if not definition.is_indirect() and not state.has_line_of_sight(from, to):
		return "no_line_of_sight"
	return ""


## fire_problem at a distance of `distance_m` metres (TASK-207; the hex version stays until
## TASK-208): "out_of_range" (beyond max_range_m), "too_close" (within min_range_m), both compared
## in whole centimetres with _RANGE_TOLERANCE_CM,
## or "no_line_of_sight" (direct fire without `line_of_sight`); "" when it can fire. At
## TacticalSpace.hexes_to_m(n) it gives fire_problem's verdict for n hexes.
static func fire_problem_m(
	definition: UnitDefinition, distance_m: float, line_of_sight: bool
) -> String:
	var cm := roundi(distance_m * 100.0)
	if cm > definition.max_range_m * 100 + _RANGE_TOLERANCE_CM:
		return "out_of_range"
	if cm < definition.min_range_m * 100 - _RANGE_TOLERANCE_CM:
		return "too_close"
	if not definition.is_indirect() and not line_of_sight:
		return "no_line_of_sight"
	return ""


## Faces of a d(max_hp) that hit: the rolls with roll * 2 * span <= base * (2 * span - over),
## span = max_hexes - effective_hexes, over = max(0, distance - effective_hexes) (full chance
## up to the effective range, half at the maximum). span 0 = no falloff: rolls <= base.
## Integer maths only, capped to 0 … max_hp.
@warning_ignore("integer_division")
static func hit_faces(base: int, max_hp: int, span: int, over: int) -> int:
	if span <= 0 or over <= 0:
		return clampi(base, 0, max_hp)
	return clampi(base * (2 * span - over) / (2 * span), 0, max_hp)


## Share of the full hit chance left at hex distance `distance` (1.0 up to the effective range,
## 0.5 at the maximum) – what hit_faces applies before rounding down.
static func range_factor(definition: UnitDefinition, distance: int) -> float:
	var span := definition.max_hexes() - definition.effective_hexes()
	var over := maxi(0, distance - definition.effective_hexes())
	if span <= 0 or over <= 0:
		return 1.0
	return float(2 * span - over) / (2 * span)


## range_factor at `distance_m` metres (TASK-207): 1.0 up to effective_range_m, falling linearly
## to 0.5 at max_range_m – continuous, so between ranges that are not whole hexes it differs from
## the hex version (which floors both ranges to hexes); equal at whole-hex ranges.
static func range_factor_m(definition: UnitDefinition, distance_m: float) -> float:
	var span := _span_cm(definition)
	var over := _over_cm(definition, distance_m)
	if span <= 0 or over <= 0:
		return 1.0
	return float(2 * span - over) / (2 * span)


## max_range_m - effective_range_m in centimetres: the falloff span of the metre overloads.
static func _span_cm(definition: UnitDefinition) -> int:
	return (definition.max_range_m - definition.effective_range_m) * 100


## How far `distance_m` lies beyond the effective range, in whole centimetres (positions are
## snapped to 1 cm, TacticalSpace.snap); 0 within it.
static func _over_cm(definition: UnitDefinition, distance_m: float) -> int:
	return maxi(0, roundi(distance_m * 100.0) - definition.effective_range_m * 100)


## Attack margin max(1, attack - (defense + defender's position bonus + terrain defense bonus of
## the defender's tile, + Dig in)): the average damage of a full-strength attacker. The
## attacker's own tile is ignored.
## `modifier` adds to the attacker's attack (Blind fire -1).
static func compute_damage(
	state: GameState, attacker: Unit, defender: Unit, modifier: int = 0
) -> int:
	return maxi(1, attacker.definition.attack + modifier - AttackCommand.defence(state, defender))


## The defender's defence against a strike: defense + its side's position bonus + the terrain
## defense bonus of its tile + order bonuses (Dig in).
static func defence(state: GameState, defender: Unit) -> int:
	return (
		defender.definition.defense
		+ state.position_bonus_per_player[defender.owner_id]
		+ state.grid.defense_bonus(defender.coord)
		+ OrderRules.defence_bonus(defender)
	)


## Shots of `striker` per strike when it has `hp` HP: hp (company per-element rolls) or, in a
## vehicle-level battle, its element shots by damage state (VehicleCombat.shots_at).
static func shots_at(state: GameState, striker: Unit, hp: int) -> int:
	if state.vehicle_level:
		return VehicleCombat.shots_at(striker.definition, hp)
	return hp


## Faces of each shot's roll: the striker's max_hp, or VehicleCombat.DIE (100) in a
## vehicle-level battle.
static func die(state: GameState, striker: Unit) -> int:
	return VehicleCombat.DIE if state.vehicle_level else striker.definition.max_hp


## A roll of the striker's d(max_hp) at or below this value hits the victim at their current
## distance: hit_faces(compute_damage(), …) – min(compute_damage(), max_hp) within the
## effective range.
static func hit_on(state: GameState, striker: Unit, victim: Unit) -> int:
	return hit_on_at(state, striker, victim, Hex.distance(striker.coord, victim.coord))


## hit_on as if the two units stood `distance` hexes apart.
static func hit_on_at(
	state: GameState, striker: Unit, victim: Unit, distance: int, modifier: int = 0
) -> int:
	var definition := striker.definition
	if state.vehicle_level:
		return VehicleCombat.hit_on(
			HitTable.shipped().chance(VehicleCombat.margin(state, striker, victim, modifier)),
			definition.max_hexes() - definition.effective_hexes(),
			maxi(0, distance - definition.effective_hexes())
		)
	return hit_faces(
		AttackCommand.compute_damage(state, striker, victim, modifier),
		definition.max_hp,
		definition.max_hexes() - definition.effective_hexes(),
		maxi(0, distance - definition.effective_hexes())
	)


## hit_on as if the two units stood `distance_m` metres apart (TASK-207; the hex hit_on_at
## stays until TASK-208): the same integer maths on a falloff span and overshoot in centimetres
## (range_factor_m), so at TacticalSpace.hexes_to_m(n) it equals hit_on_at(n) for ranges in
## whole hexes.
static func hit_on_at_m(
	state: GameState, striker: Unit, victim: Unit, distance_m: float, modifier: int = 0
) -> int:
	var definition := striker.definition
	var span := _span_cm(definition)
	# Without the slack 1 cm of snapping noise would cost a face where the maths rounds down.
	var over := maxi(0, _over_cm(definition, distance_m) - _RANGE_TOLERANCE_CM)
	if state.vehicle_level:
		return VehicleCombat.hit_on(
			HitTable.shipped().chance(VehicleCombat.margin(state, striker, victim, modifier)),
			span,
			over
		)
	return hit_faces(
		AttackCommand.compute_damage(state, striker, victim, modifier),
		definition.max_hp,
		span,
		over
	)


## Rolls one strike: exactly shots_at(striker.hp) calls of state.rng.randi_range(1, die()), all
## of them whatever the results; returns the number of hits (before clamping the victim's HP).
static func roll_hits(state: GameState, striker: Unit, victim: Unit, modifier: int = 0) -> int:
	var faces := AttackCommand.die(state, striker)
	var target := AttackCommand.hit_on_at(
		state, striker, victim, Hex.distance(striker.coord, victim.coord), modifier
	)
	var hits := 0
	for i in AttackCommand.shots_at(state, striker, striker.hp):
		if state.rng.randi_range(1, faces) <= target:
			hits += 1
	return hits


## Exact odds of the attacker's strike on the defender and of the counter (CombatForecast).
## Pure: never touches the rng or the units.
static func forecast(state: GameState, attacker: Unit, defender: Unit) -> CombatForecast:
	return CombatForecast.compute(state, attacker, defender)


func to_dict() -> Dictionary:
	return {"type": "attack", "attacker_id": attacker_id, "target_id": target_id}


func validate(state: GameState) -> String:
	if state.is_over():
		return "game_over"
	var attacker := state.get_unit(attacker_id)
	var target := state.get_unit(target_id)
	if attacker == null or not attacker.is_alive() or target == null or not target.is_alive():
		return "unit_not_found"
	if attacker.owner_id != state.current_player:
		return "not_your_unit"
	if not state.can_activate(attacker):
		return "no_command_points"
	return _combat_rule_violation(state, attacker, target)


## Rules of the attack itself, checked once both units exist and the attacker may act.
func _combat_rule_violation(state: GameState, attacker: Unit, target: Unit) -> String:
	if target.owner_id == attacker.owner_id:
		return "not_an_enemy"
	if attacker.has_attacked:
		return "already_attacked"
	return fire_problem(state, attacker.definition, attacker.coord, target.coord)


func apply(state: GameState) -> Array[Dictionary]:
	var attacker := state.get_unit(attacker_id)
	var target := state.get_unit(target_id)
	attacker.has_attacked = true
	attacker.moves_left = 0
	var activation := state.activate(attacker)
	var events := AttackCommand.strike(state, attacker, target, false)
	# command_points_changed (first activation of a limited player) follows the first unit_attacked.
	for i in activation.size():
		events.insert(1 + i, activation[i])
	events.append_array(AttackCommand.counter(state, attacker, target))
	return events


## A surviving target that can fire back (range, line of sight) hits back once, rolling the
## HP it has left. It is not an action: the target's has_attacked / moves_left are untouched
## and a counter never provokes another counter.
static func counter(state: GameState, attacker: Unit, target: Unit) -> Array[Dictionary]:
	if (
		target.is_alive()
		and not state.is_over()
		and fire_problem(state, target.definition, target.coord, attacker.coord) == ""
	):
		return strike(state, target, attacker, true)
	return []


## One strike: rolls (roll_hits), applies the damage and returns unit_attacked (+ unit_died,
## + game_over when BattleRules ends the battle). In a vehicle-level battle unit_attacked also
## carries `target_damaged` (the victim's damage state after the hit).
## `blind` = a Blind fire strike (attack modifier of the order, event flag); `reaction` = an
## Ambush reaction strike (AmbushRules, event flag). A counter adds the striker's
## OrderRules.counter_modifier (Ambush +1).
static func strike(
	state: GameState,
	striker: Unit,
	victim: Unit,
	is_counter: bool,
	blind: bool = false,
	reaction: bool = false
) -> Array[Dictionary]:
	var shots := AttackCommand.shots_at(state, striker, striker.hp)
	var modifier := OrderRules.definition(OrderRules.BLIND_FIRE).attack_modifier if blind else 0
	if is_counter:
		modifier += OrderRules.counter_modifier(striker)
	var damage := AttackCommand.roll_hits(state, striker, victim, modifier)
	victim.hp = maxi(0, victim.hp - damage)
	var events: Array[Dictionary] = [
		{
			"type": &"unit_attacked",
			"attacker_id": striker.id,
			"target_id": victim.id,
			"shots": shots,
			"damage": damage,
			"target_hp": victim.hp,
			"counter": is_counter,
			"blind": blind,
			"reaction": reaction,
		},
	]
	if state.vehicle_level:
		events[0]["target_damaged"] = VehicleCombat.is_damaged(victim)
	var died := not victim.is_alive()
	if died:
		events.append({"type": &"unit_died", "unit_id": victim.id})
	events.append_array(BattleRules.after_strike(state, striker.owner_id, died))
	return events
