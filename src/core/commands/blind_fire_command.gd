class_name BlindFireCommand
extends Command
## Order Blind fire (TASK-081b): a strike on the enemy whose footprint covers a point (victim_at)
## without a line-of-sight
## requirement, attack -1 (data/orders/blind_fire.tres): margin = max(1, attack - defence - tile
## bonus - 1). Range in metres per class from the order data. Uses the
## action slot and the movement; the counter follows the normal rules (AttackCommand.counter).

var unit_id: int
## Metres (TacticalSpace), snapped to 1 cm.
var target: Vector2


func _init(p_unit_id: int, p_target: Vector2) -> void:
	unit_id = p_unit_id
	target = TacticalSpace.snap(p_target)


func to_dict() -> Dictionary:
	return {"type": "order_blind_fire", "unit_id": unit_id, "target": TacticalSpace.to_cm(target)}


## Attack margin of a Blind fire strike of `attacker` on `defender` (pure, no rng): what
## TASK-082's targeting preview shows. Same as CombatForecast.blind_margin.
static func margin(state: GameState, attacker: Unit, defender: Unit) -> int:
	var modifier := OrderRules.definition(OrderRules.BLIND_FIRE).attack_modifier
	return AttackCommand.compute_damage(state, attacker, defender, modifier)


func validate(state: GameState) -> String:
	var problem := unit_problem(state)
	if problem != "":
		return problem
	if not state.map.in_bounds(target):
		return "invalid_target"
	var unit := state.get_unit(unit_id)
	problem = OrderRules.range_problem(
		unit, OrderRules.BLIND_FIRE, unit.position.distance_to(target)
	)
	if problem != "":
		return problem
	var victim := BlindFireCommand.victim_at(state, target, unit.owner_id)
	if victim != null:
		# The strike lands on the unit, not on the aimed point: its centre must be in range too.
		return OrderRules.range_problem(
			unit, OrderRules.BLIND_FIRE, unit.position.distance_to(victim.position)
		)
	return "no_unit_at_target" if _unit_at(state, target, -1) == null else "not_an_enemy"


## The enemy of `player` a shot at `p` hits: the living enemy whose footprint contains the point,
## the nearest first, then the lowest id; null when there is none.
static func victim_at(state: GameState, p: Vector2, player: int) -> Unit:
	return _unit_at(state, p, player)


## The nearest living unit (then the lowest id) whose footprint contains `p`, units of
## `except_player` left out.
static func _unit_at(state: GameState, p: Vector2, except_player: int) -> Unit:
	var best: Unit = null
	var best_distance := INF
	for unit in state.living_units():
		var distance := unit.position.distance_to(p)
		if unit.owner_id == except_player or distance > state.radius_of(unit):
			continue
		if distance < best_distance:
			best = unit
			best_distance = distance
	return best


## The common checks on the unit alone (target not looked at).
func unit_problem(state: GameState) -> String:
	return OrderRules.slot_problem(state, unit_id, OrderRules.BLIND_FIRE)


func apply(state: GameState) -> Array[Dictionary]:
	var unit := state.get_unit(unit_id)
	var victim := BlindFireCommand.victim_at(state, target, unit.owner_id)
	unit.has_attacked = true
	unit.slot_order = OrderRules.BLIND_FIRE
	unit.end_movement()
	var activation := state.activate(unit)
	var issued: Array[Dictionary] = [
		{
			"type": &"unit_order_issued",
			"unit_id": unit_id,
			"order": OrderRules.BLIND_FIRE,
			"target": target,
		},
	]
	var events := AttackCommand.strike(state, unit, victim, false, true)
	# command_points_changed follows the first unit_attacked (as for an attack).
	for i in activation.size():
		events.insert(1 + i, activation[i])
	issued.append_array(events)
	issued.append_array(AttackCommand.counter(state, unit, victim))
	return issued
