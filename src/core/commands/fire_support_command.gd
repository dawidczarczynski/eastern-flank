class_name FireSupportCommand
extends Command
## A fire-support mission (TASK-099a, GDD "Battle conditions"): an off-map shooter (artillery /
## air) fires one volley at an enemy company the side sees. The volley is one normal per-element
## roll like AttackCommand's – `fire_support_shots` rolls of a `fire_support_die` die against the
## target's defence incl. terrain, position bonus and Dig in – drawn from GameState.rng. No
## counter-fire and no command point. A side has `GameState.fire_support_left` missions per battle
## and may call at most one per turn. In a vehicle-level battle (TASK-282, interim until the area
## salvo of TASK-297) the mission fires fire_support_unit_shots d100 shots on the hit table at the
## aimed unit only.

var player: int
var target_id: int


func _init(p_player: int, p_target_id: int) -> void:
	player = p_player
	target_id = p_target_id


## A roll of the volley's die at or below this value hits `target`:
## min(max(1, fire_support_attack - defence), fire_support_die); in a vehicle-level battle the
## hit table's percent at margin fire_support_attack - defence (no range factor).
static func hit_on(state: GameState, target: Unit, rules: BattleConditionsRules = null) -> int:
	if rules == null:
		rules = BattleConditionsRules.shipped()
	var defence := AttackCommand.defence(state, target)
	if state.vehicle_level:
		return HitTable.shipped().chance(rules.fire_support_attack - defence)
	return mini(maxi(1, rules.fire_support_attack - defence), rules.fire_support_die)


## Shots of one mission: fire_support_shots, or fire_support_unit_shots on the aimed unit in a
## vehicle-level battle (interim until the area salvo of TASK-297).
static func shots(state: GameState, rules: BattleConditionsRules = null) -> int:
	if rules == null:
		rules = BattleConditionsRules.shipped()
	return rules.fire_support_unit_shots if state.vehicle_level else rules.fire_support_shots


## Faces of each shot's roll: fire_support_die, or VehicleCombat.DIE in a vehicle-level battle.
static func die(state: GameState, rules: BattleConditionsRules = null) -> int:
	if rules == null:
		rules = BattleConditionsRules.shipped()
	return VehicleCombat.DIE if state.vehicle_level else rules.fire_support_die


## Expected hits of one mission on `target` (pure): shots x hit_on / die.
static func expected_hits(state: GameState, target: Unit) -> float:
	return shots(state) * float(hit_on(state, target)) / die(state)


## Whether `player` knows what stands at `position`. Fire support is tied to the fog of war, not to
## a unit's line of sight (an off-map shooter needs no line from the front): until the fog exists
## (TASK-100) every enemy is known, so this is always true. The fog will answer here.
static func seen_by(_state: GameState, _player: int, _position: Vector2) -> bool:
	return true


func to_dict() -> Dictionary:
	return {"type": "fire_support", "player": player, "target_id": target_id}


func validate(state: GameState) -> String:
	var closed := state.closed_problem()
	if closed != "":
		return closed
	if player != state.current_player:
		return "not_your_turn"
	if state.fire_support_left[player] <= 0:
		return "no_fire_support"
	if state.fire_support_used_turn[player]:
		return "fire_support_used_this_turn"
	return _target_problem(state)


## Why `target_id` is no legal target for the side, "" when it is.
func _target_problem(state: GameState) -> String:
	var target := state.get_unit(target_id)
	var problem := ""
	if target == null:
		problem = "unknown_target"
	elif target.owner_id == player:
		problem = "friendly_target"
	elif not target.is_alive():
		problem = "target_dead"
	elif not FireSupportCommand.seen_by(state, player, target.position):
		problem = "target_not_visible"
	return problem


func apply(state: GameState) -> Array[Dictionary]:
	var rules := BattleConditionsRules.shipped()
	var target := state.get_unit(target_id)
	state.fire_support_left[player] -= 1
	state.fire_support_used_turn[player] = true
	var needed := FireSupportCommand.hit_on(state, target, rules)
	var hits := 0
	var faces := FireSupportCommand.die(state, rules)
	for i in FireSupportCommand.shots(state, rules):
		if state.rng.randi_range(1, faces) <= needed:
			hits += 1
	target.hp = maxi(0, target.hp - hits)
	var events: Array[Dictionary] = [
		{
			"type": &"fire_support_used",
			"player": player,
			"target_id": target_id,
			"hits": hits,
			"target_hp": target.hp,
			"remaining": state.fire_support_left[player],
		},
	]
	if state.vehicle_level:
		events[0]["target_damaged"] = VehicleCombat.is_damaged(target)
	var died := not target.is_alive()
	if died:
		events.append({"type": &"unit_died", "unit_id": target_id})
	events.append_array(BattleRules.after_strike(state, player, died))
	return events
