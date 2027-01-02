class_name FireSupportCommand
extends Command
## A fire-support mission (TASK-099a, GDD "Battle conditions"): an off-map shooter (artillery /
## air) fires one volley at an enemy company the side sees. The volley is one normal per-element
## roll like AttackCommand's – `fire_support_shots` rolls of a `fire_support_die` die against the
## target's defence incl. terrain, position bonus and Dig in – drawn from GameState.rng. No
## counter-fire and no command point. A side has `GameState.fire_support_left` missions per battle
## and may call at most one per turn. In a vehicle-level battle (TASK-297) the mission is an area
## salvo: every living unit whose centre is within the radius of the side's support type
## (GameState.fire_support_type) of the aimed one, own units too, takes that type's shots, d100
## each on the hit table without a range factor; hits take HP and leave damage states.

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


## Shots of one mission of the current player on a unit it hits: fire_support_shots, in a
## vehicle-level battle those of the side's support type on every unit inside.
static func shots(state: GameState, rules: BattleConditionsRules = null) -> int:
	if rules == null:
		rules = BattleConditionsRules.shipped()
	if state.vehicle_level:
		return rules.salvo_shots(state.fire_support_type[state.current_player])
	return rules.fire_support_shots


## The units a mission of `player` at `target` fires at, ascending id: the target, in a
## vehicle-level battle every living unit of both sides on the map within the salvo's radius of it
## (by its centre; the footprint does not count).
static func units_hit(state: GameState, player: int, target: Unit) -> Array[Unit]:
	if not state.vehicle_level:
		return [target]
	var rules := BattleConditionsRules.shipped()
	var radius := float(rules.salvo_radius_m(state.fire_support_type[player]))
	var found: Array[Unit] = []
	var ids: Array = state.units.keys()
	ids.sort()
	for id: int in ids:
		var unit := state.get_unit(id)
		if not unit.is_alive() or not state.is_placed(id):
			continue
		if unit.position.distance_squared_to(target.position) <= radius * radius:
			found.append(unit)
	return found


## Mean HP each unit of units_hit loses, {unit id: HP}, never more than it has (pure).
static func expected_losses(state: GameState, player: int, target: Unit) -> Dictionary:
	var losses := {}
	for unit in units_hit(state, player, target):
		var share := float(hit_on(state, unit)) / die(state)
		var hits := CombatForecast.binomial(shots(state), share)
		var mean := 0.0
		for k in hits.size():
			mean += mini(k, unit.hp) * hits[k]
		losses[unit.id] = mean
	return losses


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


## fire_support_used with what happened to the aimed unit, then fire_support_hit for each other unit
## inside (ascending id), each followed by its unit_died; game_over when that ends the battle. The
## rolls are drawn unit by unit in ascending id order, all of them also when one dies.
func apply(state: GameState) -> Array[Dictionary]:
	var target := state.get_unit(target_id)
	state.fire_support_left[player] -= 1
	state.fire_support_used_turn[player] = true
	var hits := {}
	for unit in FireSupportCommand.units_hit(state, player, target):
		hits[unit.id] = _roll(state, unit)
	for id: int in hits:
		var unit := state.get_unit(id)
		unit.hp = maxi(0, unit.hp - hits[id])
	var used := {
		"type": &"fire_support_used",
		"player": player,
		"target_id": target_id,
		"hits": hits[target_id],
		"target_hp": target.hp,
		"remaining": state.fire_support_left[player],
	}
	if state.vehicle_level:
		used["target_damaged"] = VehicleCombat.is_damaged(target)
	var events: Array[Dictionary] = [used]
	var died := _add_death(events, target)
	for id: int in hits:
		if id == target_id:
			continue
		var unit := state.get_unit(id)
		(
			events
			. append(
				{
					"type": &"fire_support_hit",
					"player": player,
					"unit_id": id,
					"hits": hits[id],
					"hp": unit.hp,
					"damaged": VehicleCombat.is_damaged(unit),
				}
			)
		)
		died = _add_death(events, unit) or died
	events.append_array(BattleRules.after_strike(state, player, died))
	return events


## Hits of the mission's shots on `unit`.
func _roll(state: GameState, unit: Unit) -> int:
	var needed := FireSupportCommand.hit_on(state, unit)
	var faces := FireSupportCommand.die(state)
	var hits := 0
	for i in FireSupportCommand.shots(state):
		if state.rng.randi_range(1, faces) <= needed:
			hits += 1
	return hits


static func _add_death(events: Array[Dictionary], unit: Unit) -> bool:
	if unit.is_alive():
		return false
	events.append({"type": &"unit_died", "unit_id": unit.id})
	return true
