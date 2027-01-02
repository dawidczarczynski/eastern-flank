# gdlint: disable=max-public-methods
class_name GameState
extends RefCounted
## Full match state. No dependency on the scene tree – fully testable headless.
## Changed only by commands (Command) executed in GameSimulation.

## The battle map: terrain, heights and navigation at metre points (ADR 0029).
var map: TacticalMap
var units: Dictionary = {}  # int (unit id) -> Unit
var player_count: int
var current_player: int = 0
var turn: int = 1
## Id of the player who won the match; -1 while the game is still running and for a draw once it
## is over (see `is_over`).
var winner: int = -1
## Why the battle ended (BattleRules.REASON_*: &"eliminated", &"enemy_destroyed",
## &"objective_taken", &"turn_limit"); &"" while it runs (ADR 0016).
var end_reason: StringName = &""
var rng := RandomNumberGenerator.new()
## Faction id of each player (index = player id). Defaults to FactionRegistry.DEFAULT_IDS;
## the scenario assigns the match's factions. Static per match, so not part of snapshot().
var player_factions: Array[StringName] = []

## Display name of the operation (untranslated English, e.g. "Szurpily Lakes"); "" = none. Set by
## the scenario, so a replay rebuilds it; static per match, so not part of snapshot().
var operation_name := ""

## Victory conditions and turn limit (set_objectives). Static per match – the scenario rebuilds
## it – so not part of snapshot(); defaults to BattleObjectives.default_objectives().
var objectives: BattleObjectives = BattleObjectives.default_objectives()
## Owner of each objective (index into `objectives.points`), -1 = neutral. Changed by
## BattleRules.capture; part of snapshot().
var objective_owners: Array[int] = []
## Total HP of each player's living units when the battle started (record_starting_hp; index =
## player id), for DESTROY_SHARE. Static per match, so not part of snapshot().
var starting_hp: Array[int] = []
## Command points N each player gets at the start of their turn (index = player id); 0 =
## unlimited (TASK-091). Static per match (Scenario.from_setup), so not part of snapshot().
var command_points_per_turn: Array[int] = []
## Vehicle-level battles (TASK-288): every order of a limited player costs one point, also a
## second one of the same unit or platoon. Static per match (Scenario.from_setup, off by default),
## so not part of snapshot().
var per_order_points: bool = false
## Vehicle-level combat (TASK-282, VehicleCombat): element shots, the hit table and damage states
## instead of the company per-element rolls. Static per match (Scenario.from_setup with
## BattleSetup.vehicle_level, off by default), so not part of snapshot().
var vehicle_level: bool = false
## Defence bonus of each player's position (BattleSetup.Conditions.position_bonus: defend +1,
## march -1; index = player id), added to their units' defense in AttackCommand.compute_damage.
## Static per match (Scenario.from_setup), so not part of snapshot(); 0 by default.
var position_bonus_per_player: Array[int] = []
## Command points the current player has left this turn (meaningless while they are unlimited).
## Part of snapshot().
var command_points: int = 0
## Commands applied so far (GameSimulation): what was worked out at one revision holds until the
## next one. Not part of the snapshot.
var revision := 0
## Fire-support missions each player has left (TASK-099a), from `Conditions.fire_support`
## (Scenario.from_setup). Part of snapshot() once any mission exists.
var fire_support_left: Array[int] = []
## Whether each player already called a mission this turn; EndTurnCommand resets the new current
## player's flag. Part of snapshot() with `fire_support_left`.
var fire_support_used_turn: Array[bool] = []
## Who fires each player's missions (Conditions.fire_support_type, TASK-297). Fixed for the battle;
## part of snapshot() when a side has another than the default.
var fire_support_type: Array[StringName] = []

## Smoke screens (TASK-081b): circles {position: Vector2, radius_m: int, owner: int} in the order
## they were laid. They block direct-fire line of sight through them until the start of the owner's
## next turn (EndTurnCommand). Part of snapshot() only when non-empty.
var smoke: Array[Dictionary] = []

## The deployment phase before the first turn (TASK-210): the players that still place their units,
## the first of them now; [] = no phase (the default). Changed by BeginDeploymentCommand and
## EndDeploymentCommand; while it runs every other order is refused (closed_problem). Part of
## snapshot() once a phase was begun.
var deploying: Array[int] = []
## Whether a deployment phase was begun in this battle (it can only be begun once).
var deployment_used := false
## Placing by hand (TASK-346f, BeginDeploymentCommand): the units start not placed.
var deploy_by_hand := false
## Ids of the units not placed yet. Such a unit keeps the position of the setup in the state, but
## the player does not see it there and it blocks no place (Deployment). Part of snapshot() when
## non-empty.
var unplaced: Dictionary[int, bool] = {}
## Deployment area of each deploying player and the automatic place of each of their units, as
## {unit id: {"position": Vector2, "facing": float}}. Derived from the setup's places when the phase
## begins, so not part of snapshot().
var deployment_areas: Dictionary[int, DeploymentArea] = {}
var deployment_places: Dictionary[int, Dictionary] = {}

## Dev arena switch (bench only, never set by a scenario): direct fire ignores line of sight.
var ignore_line_of_sight := false

var _next_unit_id: int = 1


func _init(p_map: TacticalMap, p_player_count: int = 2, seed_value: int = 0) -> void:
	map = p_map
	player_count = p_player_count
	rng.seed = seed_value
	for player in player_count:
		var defaults := FactionRegistry.DEFAULT_IDS
		player_factions.append(defaults[player % defaults.size()])
		command_points_per_turn.append(0)
		position_bonus_per_player.append(0)
		fire_support_left.append(0)
		fire_support_used_turn.append(false)
		fire_support_type.append(BattleConditionsRules.TUBE)


## A state to plan moves of the units on in another thread (GroupMovePlan.make puts them on trial
## places): its units are copies, the map and its navigation are shared, so nobody else may search
## routes meanwhile. Only for questions about movement.
func movement_copy() -> GameState:
	var copy := GameState.new(map, player_count)
	copy.current_player = current_player
	copy.vehicle_level = vehicle_level
	copy.per_order_points = per_order_points
	copy.revision = revision
	copy.unplaced = unplaced.duplicate()
	for id: int in units:
		copy.units[id] = (units[id] as Unit).movement_copy()
	return copy


## Whether direct fire from `from` to `to` (metres) has a clear line (smoke included); always true
## while `ignore_line_of_sight` is on.
func has_line_of_sight(from: Vector2, to: Vector2) -> bool:
	if ignore_line_of_sight:
		return true
	var eye := LineOfSight.EYE_HEIGHT_M
	return TacticalLineOfSight.visible(map, from, to, eye, eye, smoke_zones())


## The smoke screens as (x, y, radius) circles (TacticalLineOfSight).
func smoke_zones() -> PackedVector3Array:
	var result := PackedVector3Array()
	for s in smoke:
		var p: Vector2 = s["position"]
		result.append(Vector3(p.x, p.y, float(s["radius_m"] as int)))
	return result


## Whether the battle has ended (winner or draw).
func is_over() -> bool:
	return end_reason != &""


## Whether the deployment phase runs.
func is_deploying() -> bool:
	return not deploying.is_empty()


## The player placing units now, -1 outside the deployment phase.
func deploying_player() -> int:
	return deploying[0] if is_deploying() else -1


## Whether the unit stands where its player wants it: false only while a deployment by hand runs
## and the unit was not placed yet.
func is_placed(unit_id: int) -> bool:
	return not unplaced.has(unit_id)


## The units of `player_id` still to be placed, ascending id.
func unplaced_units(player_id: int) -> Array[Unit]:
	var result: Array[Unit] = []
	for unit in living_units():
		if unit.owner_id == player_id and not is_placed(unit.id):
			result.append(unit)
	return result


## Why no order of a turn can be given now: `game_over`, `deployment_phase` (the units are still
## being placed) or "".
func closed_problem() -> String:
	if is_over():
		return "game_over"
	return "deployment_phase" if is_deploying() else ""


## Ends the battle: `p_winner` (-1 = draw) for `reason`. Called by BattleRules; tests use it to
## set up a finished battle.
func finish(p_winner: int, reason: StringName) -> void:
	winner = p_winner
	end_reason = reason


## Sets N per player (0 = unlimited; missing entries = 0) and gives the current player their
## points. Called by the scenario before the first command.
func set_command_points_per_turn(values: Array[int]) -> void:
	command_points_per_turn = values.duplicate()
	while command_points_per_turn.size() < player_count:
		command_points_per_turn.append(0)
	command_points = command_points_per_turn[current_player]


## Whether `player` has a command point limit.
func is_command_limited(player: int) -> bool:
	return (
		player >= 0
		and player < command_points_per_turn.size()
		and command_points_per_turn[player] > 0
	)


## Whether `unit` may move or attack as far as command points go: already activated this turn
## (not with `per_order_points`), its owner unlimited, or a point left. (Other rules are checked
## by the commands.)
func can_activate(unit: Unit) -> bool:
	return (
		(unit.activated and not per_order_points)
		or not is_command_limited(unit.owner_id)
		or command_points > 0
	)


## can_activate for a move: an interrupted move is continued without another command point.
func can_move(unit: Unit) -> bool:
	return unit.move_interrupted or can_activate(unit)


## Marks `unit` activated. For a limited player the first activation of a turn costs a point:
## returns the `command_points_changed` event then, otherwise (already activated, unlimited) [].
func activate(unit: Unit) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if unit.activated and not per_order_points:
		return events
	unit.activated = true
	if is_command_limited(unit.owner_id):
		command_points -= 1
		events.append(
			{
				"type": &"command_points_changed",
				"player": unit.owner_id,
				"remaining": command_points
			}
		)
	return events


## Number of distinct platoons among the units `unit_ids` (a unit without a platoon is its own
## platoon); independent of earlier orders (TASK-288). Unknown ids are ignored.
func platoon_cost(unit_ids: Array[int]) -> int:
	var keys := {}
	for id in unit_ids:
		var unit := get_unit(id)
		if unit == null:
			continue
		keys[unit.platoon if unit.platoon != "" else "unit:%d" % id] = true
	return keys.size()


## "no_command_points" when the current player is limited and cannot pay `platoon_cost(unit_ids)`
## for a group command, else "". The caller rejects the whole command then (atomic).
func group_problem(unit_ids: Array[int]) -> String:
	if is_command_limited(current_player) and platoon_cost(unit_ids) > command_points:
		return "no_command_points"
	return ""


## Pays `platoon_cost(unit_ids)` for a group command (call only after `group_problem` was ""):
## returns the `command_points_changed` event (none while unlimited).
func spend_group(unit_ids: Array[int]) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not is_command_limited(current_player):
		return events
	command_points -= platoon_cost(unit_ids)
	events.append(
		{"type": &"command_points_changed", "player": current_player, "remaining": command_points}
	)
	return events


## Uses `p_objectives` for this battle; objective owners start at their initial owners.
func set_objectives(p_objectives: BattleObjectives) -> void:
	objectives = p_objectives
	objective_owners = p_objectives.initial_owners.duplicate()


## Indices of the objectives whose circle contains `p`, ascending.
func objectives_at(p: Vector2) -> Array[int]:
	var result: Array[int] = []
	for i in objectives.points.size():
		if p.distance_to(objectives.points[i]) <= objectives.radius_m:
			result.append(i)
	return result


## Stores each player's current total HP of living units as `starting_hp`.
func record_starting_hp() -> void:
	starting_hp.clear()
	for player in player_count:
		var total := 0
		for unit in units_of(player):
			total += unit.hp
		starting_hp.append(total)


## The faction of `player_id`; null for an unknown player or faction id.
func faction_of(player_id: int) -> FactionDefinition:
	if player_id < 0 or player_id >= player_factions.size():
		return null
	return FactionRegistry.get_faction(player_factions[player_id])


func add_unit(owner_id: int, definition: UnitDefinition, position: Vector2) -> Unit:
	var unit := Unit.new(_next_unit_id, owner_id, definition, position)
	units[unit.id] = unit
	_next_unit_id += 1
	return unit


func get_unit(unit_id: int) -> Unit:
	return units.get(unit_id)


## Living units whose centre lies within `radius_m` metres of `p`, ascending id.
func units_near(p: Vector2, radius_m: float) -> Array[Unit]:
	var result: Array[Unit] = []
	for u in living_units():
		if u.position.distance_to(p) <= radius_m:
			result.append(u)
	return result


## Every living unit, ascending id.
func living_units() -> Array[Unit]:
	var ids: Array = units.keys()
	ids.sort()
	var result: Array[Unit] = []
	for id: int in ids:
		if (units[id] as Unit).is_alive():
			result.append(units[id])
	return result


## Footprint radius of `unit` in metres in this battle's mode.
func radius_of(unit: Unit) -> int:
	return unit.definition.footprint_m(vehicle_level)


## Smallest legal distance in metres between the centres of `a` and `b`: both radii + the spacing
## of the battle's mode (MovementRules); a squad may stand closer to the carrier of its platoon.
func min_distance(a: Unit, b: Unit) -> int:
	var rules := MovementRules.shipped()
	if vehicle_level:
		var one_platoon := a.platoon != "" and a.platoon == b.platoon and a.owner_id == b.owner_id
		return rules.element_distance(a.definition, b.definition, one_platoon)
	return radius_of(a) + radius_of(b) + rules.company_spacing_m


## The other living units as circles (x, y, radius) the centre of `unit` may not stand in: their
## positions with the radius min_distance; ascending id.
func obstacle_circles(unit: Unit) -> PackedVector3Array:
	var result := PackedVector3Array()
	# Definition -> distance; only units of one platoon have their own rule (min_distance).
	var distances := {}
	for other in living_units():
		if other.id == unit.id:
			continue
		var distance: Variant = null
		if other.platoon == "" or other.platoon != unit.platoon:
			distance = distances.get(other.definition)
		if distance == null:
			distance = min_distance(unit, other)
			if other.platoon == "" or other.platoon != unit.platoon:
				distances[other.definition] = distance
		var p := other.position
		result.append(Vector3(p.x, p.y, float(distance as int)))
	return result


func units_of(player_id: int) -> Array[Unit]:
	var result: Array[Unit] = []
	for u: Unit in units.values():
		if u.owner_id == player_id and u.is_alive():
			result.append(u)
	return result


## Comparable, JSON-compatible description of the state (replay checks, regression fixtures).
## Units are sorted by id and include dead ones; "objectives" = [[x_cm, y_cm, owner], ...] in index
## order, [] without objectives. Positions are whole centimetres, the facing milliradians.
## `rng_state` is `str(rng.state)`: the state is a full 64-bit integer that a JSON number (a
## double) cannot hold exactly.
func snapshot() -> Dictionary:
	var ids: Array = units.keys()
	ids.sort()
	var unit_list: Array[Dictionary] = []
	for id: int in ids:
		unit_list.append(_unit_snapshot(units[id]))
	var d := {
		"turn": turn,
		"current_player": current_player,
		"winner": winner,
		"end_reason": String(end_reason),
		"rng_state": str(rng.state),
		"objectives": _objectives_snapshot(),
		"command_points": command_points,
		"units": unit_list,
	}
	# Only once a mission exists, so snapshots of battles without fire support stay unchanged.
	var used := fire_support_used_turn.has(true)
	if used or fire_support_left.any(func(left: int) -> bool: return left != 0):
		d["fire_support_left"] = fire_support_left.duplicate()
		d["fire_support_used_turn"] = fire_support_used_turn.duplicate()
	if fire_support_type.any(func(t: StringName) -> bool: return t != BattleConditionsRules.TUBE):
		d["fire_support_type"] = fire_support_type.map(func(t: StringName) -> String: return t)
	if deployment_used:
		d["deploying"] = deploying.duplicate()
	if not unplaced.is_empty():
		var ids_unplaced: Array = unplaced.keys()
		ids_unplaced.sort()
		d["unplaced"] = ids_unplaced
	if not smoke.is_empty():
		var circles: Array = []
		for s in smoke:
			var cm := TacticalSpace.to_cm(s["position"])
			circles.append([cm[0], cm[1], s["radius_m"], s["owner"]])
		d["smoke"] = circles
	return d


func _objectives_snapshot() -> Array:
	var result: Array = []
	for i in objective_owners.size():
		var cm := TacticalSpace.to_cm(objectives.points[i])
		result.append([cm[0], cm[1], objective_owners[i]])
	return result


func _unit_snapshot(u: Unit) -> Dictionary:
	var d := {
		"id": u.id,
		"owner": u.owner_id,
		"definition": String(u.definition.id),
		"position": TacticalSpace.to_cm(u.position),
		"facing": roundi(u.facing * 1000.0),
		"hp": u.hp,
		"move_budget_left": u.move_budget_left,
		"has_attacked": u.has_attacked,
		"activated": u.activated,
	}
	if u.move_interrupted:
		d["move_interrupted"] = true
	# Order state only when set, so snapshots of matches without orders stay unchanged.
	if u.dug:
		d["dug"] = true
	if u.ambush:
		d["ambush"] = true
	if u.scoot_used:
		d["scoot_used"] = true
	if u.slot_order != &"":
		d["slot_order"] = String(u.slot_order)
	# Company and platoon only for expanded (vehicle-level) units, TASK-281.
	if u.platoon != "":
		d["company"] = u.company_key
		d["platoon"] = u.platoon
	return d
