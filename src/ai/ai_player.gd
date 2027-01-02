class_name AiPlayer
extends RefCounted
## Simple battle AI: every unit moves to a firing position (_firing_destination), attacks the enemy
## it can hit with the best expected result (_best_target: CombatForecast expected damage +
## KILL_BONUS x kill chance - expected counter; TASK-089a), then the AI ends the turn. Acts only
## through commands – the same rules as for the player. Deterministic: no randomness, every tie ends
## in the lowest (y, x) or unit id. Its numbers are in AiProfile "Battle positions".
## Positions (TASK-209, ADR 0029): a unit weighs a bounded list of points it can reach and stand on
## (AiPositions: its own, rings around the nearest enemies at useful distances, objectives, samples
## of the ground with the best cover first). Distances are compared first and rays traced only for
## the points that can still win (_best_position, AiFiring).
## Firing positions (TASK-131a): of the candidates from which the unit can hit an enemy, it prefers
## one outside every enemy's reach, then the best target score + cover_weight x defence bonus, then
## the largest distance to the nearest enemy (in steps of distance_step_m: it stays at the longest
## range that keeps the full hit chance), then where it stands, then the shortest move. When it
## can hit nothing this turn it closes in on the nearest point from which it could (_firing_goal).
## Closing in (_closest_to) takes the reachable point with the shortest way left (AiGround.ways_to).
## Objectives (TASK-088): when the player has TAKE_HEXES / HOLD_HEXES conditions, their circles are
## goals. A unit inside one stays there (it still attacks); otherwise, when the nearest goal without
## an own unit is not farther than the nearest enemy, the unit moves into it – to the best cover
## inside – or as close as it can. A side that only defends waits at its goals (_is_holding).
## With limited command points (TASK-091) the units act best action first (_units_in_order) and
## units that can no longer be activated are skipped; unlimited, the order is by unit id.
## Artillery (indirect fire, TASK-170b) ignores objectives and plays from behind the line
## (_artillery_destination): with an enemy in range it fires from where it stands (only when an
## enemy can fire back there and a firing position out of every enemy's reach is reachable does it
## move there first); otherwise it moves to the nearest point that puts an enemy in range, never
## inside its minimum range and at least artillery_standoff_m farther from the enemy than the
## front-most own direct-fire unit; with no such point it closes up to that limit, or falls back.
## Orders (TASK-081c, GDD "Unit orders" / "AI use"): rocket artillery that fired from inside an
## enemy's maximum range Scoots away (_scoot); after all units acted, units on held objectives
## Dig in, and dug infantry there Ambushes (_objective_orders). No Smoke or Blind fire.
## Vehicle-level battles (TASK-292) plan in three steps: a goal for every platoon (AiPlatoons), then
## each unit's place near it, then its target. A platoon takes the nearest open objective together,
## closes in on one common place (_approach) and fires at one target until it is destroyed unless
## another one is much better (focus_share). Units worn down to pull_back_share, and platoons that
## fall back, go where no enemy can fire at them (_pull_back).
## Fire support (TASK-297): at the start of its turn in a vehicle-level battle it calls the mission
## whose circle costs the enemy most, own losses counted support_own_weight times (_call_support).
## An interrupted move is planned again with the budget left, at most max_replans times. The AI
## does not foresee interruptions.

## Weight of the kill chance in the target score (target_score): an AI heuristic, not balance.
const KILL_BONUS := 2.0
## Target scores closer than this count as equal (_best_target falls back to HP, then id).
const _SCORE_EPSILON := 1e-9
## Action scores used to spend limited command points (_action_score).
const _ATTACK_SCORE := 100
const _KILL_SCORE := 100
const _MOVE_SCORE := 10
## Shares of the effective range at which _firing_goal looks for a place to fire from, directions
## it looks in around an enemy, and the steps (metres) in which _closest_to improves its sample.
const _GOAL_RANGE_SHARES: Array[float] = [1.0, 0.5]
const _GOAL_DIRECTIONS := 8
const _REFINE_STEPS_M: Array[float] = [96.0, 48.0, 24.0]
## Shares of the straight reach tried directly away from the nearest enemy (_scoot).
const _SCOOT_SHARES: Array[float] = [0.96, 0.9, 0.85]
## Points whose sight lines are kept over the turns at most.
const _MAX_SIGHT_POINTS := 5000
## Metres a ring keeps from the limit it is about (a range to be inside or outside of).
const _RING_SLACK_M := 1.0

var profile: AiProfile
## What is known about the current map; its sight lines without smoke, kept over the turns, and
## those of the current turn with smoke (nobody lays any during the AI's turn).
var _ground: AiGround
## Expected values of attacks already worked out in this battle (AiFiring).
var _values := {}
var _sight: SightLines
var _smoke_sight: SightLines
## The platoons' goals this turn; null in a company-level battle.
var _platoons: AiPlatoons


func _init(p_profile: AiProfile = null) -> void:
	profile = p_profile if p_profile != null else AiProfile.shipped()


func take_turn(sim: GameSimulation) -> void:
	var state := sim.state
	_prepare(state)
	_call_support(sim)
	if state.is_over():
		return
	var goals := _objective_points(state, state.current_player)
	_plan_platoons(state, goals)
	for unit in _units_in_order(state, goals):
		if state.is_over():
			return
		if not unit.is_alive() or not state.can_activate(unit):
			continue
		if not _move(sim, unit, goals):
			continue
		if state.is_over():
			return
		if not unit.is_alive():
			continue
		var target := _best_target(state, unit)
		# With a point per order (vehicle-level battles) the attack is paid separately.
		if target != null and state.can_activate(unit):
			sim.execute(AttackCommand.new(unit.id, target.id))
			if _platoons != null:
				_platoons.plan_of(unit).focus = target.id
			_scoot(sim, unit)
	_objective_orders(sim, goals)
	if state.is_over():
		return
	sim.execute(EndTurnCommand.new())


## Sight lines and map knowledge for the turn that starts.
func _prepare(state: GameState) -> void:
	if _ground == null or _ground.map != state.map:
		_ground = AiGround.new(state.map, profile)
		_values = {}
	if _sight == null or not _sight.holds_for(state, _MAX_SIGHT_POINTS):
		_sight = SightLines.of_state(state, false)
	_smoke_sight = _sight if state.smoke.is_empty() else SightLines.of_state(state)


## Calls a fire-support mission when the side has one: at the enemy unit with the highest
## support_score over 0 (ties: the lowest id).
func _call_support(sim: GameSimulation) -> void:
	var state := sim.state
	var player := state.current_player
	if not state.vehicle_level:
		return
	if state.fire_support_left[player] <= 0 or state.fire_support_used_turn[player]:
		return
	var ids: Array = state.units.keys()
	ids.sort()
	var best: FireSupportCommand = null
	var best_score := _SCORE_EPSILON
	for id: int in ids:
		var order := FireSupportCommand.new(player, id)
		if order.validate(state) != "":
			continue
		var score := support_score(state, player, state.get_unit(id))
		if score > best_score + _SCORE_EPSILON:
			best_score = score
			best = order
	if best != null:
		sim.execute(best)


## Mean HP the enemies of `player` lose to a mission at `target`, minus its own units' times
## support_own_weight.
func support_score(state: GameState, player: int, target: Unit) -> float:
	var score := 0.0
	var losses := FireSupportCommand.expected_losses(state, player, target)
	for id: int in losses:
		var own := state.get_unit(id).owner_id == player
		score -= losses[id] * profile.support_own_weight if own else -losses[id]
	return score


func _plan_platoons(state: GameState, goals: Array[Vector2]) -> void:
	_platoons = null
	if state.vehicle_level:
		_platoons = AiPlatoons.make(state, state.current_player, goals, profile)


## Moves `unit` to its destination. When an enemy interrupts it, it goes on with the budget left: to
## the same place while that is still open to it (the AI knew of every enemy when it chose, so
## nothing speaks against it), else, or when it was shot at, to a newly chosen one; at most
## max_replans times. False when it has nothing to do (no enemy, no goal).
func _move(sim: GameSimulation, unit: Unit, goals: Array[Vector2]) -> bool:
	var state := sim.state
	var best: Variant = null
	var order: MoveUnitCommand = null
	var hp := -1
	for i in profile.max_replans + 1:
		if order != null:
			order = MoveUnitCommand.new(unit.id, best)
		if order == null or unit.hp != hp or order.validate(state) != "":
			best = _destination(state, unit, goals)
			hp = unit.hp
			if best == null:
				return false
			order = MoveUnitCommand.new(unit.id, best)
		if best == unit.position or not sim.execute(order):
			return true
		if not unit.is_alive() or state.is_over() or not unit.move_interrupted:
			return true
	return true


## Scoot (TASK-081c): rocket artillery that fired from within an enemy's maximum range moves, within
## the order's move budget, to the sampled point farthest from the nearest enemy (ties lowest
## (y, x)); it stays when none is min_gain_m farther than where it stands.
func _scoot(sim: GameSimulation, unit: Unit) -> void:
	var state := sim.state
	if not unit.is_alive() or not OrderRules.orders_for(unit).has(OrderRules.SCOOT):
		return
	var enemies := _enemies(state, unit)
	var threatened := enemies.any(
		func(e: Unit) -> bool:
			return (
				AttackCommand.fire_problem_m(
					e.definition, e.position.distance_to(unit.position), true
				)
				!= "out_of_range"
			)
	)
	if not threatened or ScootCommand.new(unit.id, unit.position).unit_problem(state) != "":
		return
	var positions := AiPositions.new(state, unit, ScootCommand.budget(), _ground, profile)
	var enough := _nearest_m(unit.position, enemies) + profile.min_gain_m
	var keyed: Array = []
	var points := _spread(positions)
	var nearest := _nearest_enemies(unit, enemies)
	if not nearest.is_empty():
		var way := nearest[0].position.direction_to(unit.position)
		for share in _SCOOT_SHARES:
			points.append(TacticalSpace.snap(unit.position + way * positions.reach_m * share))
	for p in points:
		var away := _nearest_m(p, enemies)
		if away >= enough:
			keyed.append([-roundi(away), p.y, p.x])
	keyed.sort()
	for entry: Array in keyed:
		var p: Variant = positions.near(Vector2(entry[2], entry[1]))
		if p != null:
			sim.execute(ScootCommand.new(unit.id, p))
			return


## Dig in and Ambush (TASK-081c), after every unit has moved and fired, so the orders only use
## command points left over: infantry or a tank in an objective its side holds that has not attacked
## digs in; infantry already dug there with its action slot free ambushes. By id.
func _objective_orders(sim: GameSimulation, goals: Array[Vector2]) -> void:
	var state := sim.state
	for unit in state.units_of(state.current_player):
		if state.is_over():
			return
		if not _holds_goal(state, unit, goals):
			continue
		if not unit.dug:
			if DigInCommand.new(unit.id).validate(state) == "":
				sim.execute(DigInCommand.new(unit.id))
		elif AmbushCommand.new(unit.id).validate(state) == "":
			sim.execute(AmbushCommand.new(unit.id))


## The current player's units in the order they act: by id, or platoon by platoon; when the player
## has limited command points (TASK-091) by descending action score so the points go to the best
## actions (ties: id).
func _units_in_order(state: GameState, goals: Array[Vector2]) -> Array[Unit]:
	var units := state.units_of(state.current_player)
	if _platoons != null:
		units = _platoons.units_in_order()
	if not state.is_command_limited(state.current_player):
		return units
	var scores := {}
	for unit in units:
		scores[unit.id] = _action_score(state, unit, goals)
	units.sort_custom(
		func(a: Unit, b: Unit) -> bool:
			if scores[a.id] != scores[b.id]:
				return scores[a.id] > scores[b.id]
			return a.id < b.id
	)
	return units


## How much `unit`'s action this turn is worth: an attack it can make (from where it would stand
## after moving) scores ATTACK_SCORE + the damage it deals + KILL_SCORE for a kill; a move
## MOVE_SCORE; nothing to do 0.
func _action_score(state: GameState, unit: Unit, goals: Array[Vector2]) -> int:
	var dest: Variant = _destination(state, unit, goals)
	if dest == null:
		return 0
	var from: Vector2 = dest
	var enemies := _enemies(state, unit)
	var firing := AiFiring.new(state, unit, enemies, _sight, _values)
	var best := 0
	var found := firing.look(from)
	for shot in found.shots:
		var index := found.enemy_of(shot)
		if not firing.can_see(from, index):
			continue
		var other := enemies[index]
		var damage := mini(AttackCommand.compute_damage(state, unit, other), other.hp)
		var score := _ATTACK_SCORE + damage + (_KILL_SCORE if damage >= other.hp else 0)
		best = maxi(best, score)
	if best > 0:
		return best
	return _MOVE_SCORE if from != unit.position else 0


## Where `unit` moves (its own position = stay); null when it has nothing to do (no enemy, no goal).
func _destination(state: GameState, unit: Unit, goals: Array[Vector2]) -> Variant:
	var enemies := _enemies(state, unit)
	if unit.definition.is_indirect():
		return _artillery_destination(state, unit, enemies)
	if not _goals_at(state, unit.position, goals).is_empty():
		return unit.position
	var positions := AiPositions.new(state, unit, unit.move_budget_left, _ground, profile)
	if _platoons != null:
		return _platoon_destination(state, positions, enemies, goals)
	var goal: Variant = _nearest_open_goal(state, unit, goals)
	if goal != null and _metres(unit.position, goal) <= _nearest_m(unit.position, enemies):
		return _into_goal(state, positions, goal)
	return null if enemies.is_empty() else _fight(state, positions, enemies, goals)


## `_destination` of a direct-fire unit outside every objective, by the goal of its platoon.
func _platoon_destination(
	state: GameState, positions: AiPositions, enemies: Array[Unit], goals: Array[Vector2]
) -> Variant:
	var unit := positions.unit
	var plan := _platoons.plan_of(unit)
	var worn := _platoons.may_fall_back and AiPlatoons.is_worn(unit, profile)
	if not enemies.is_empty() and (worn or plan.goal == AiPlatoons.Goal.FALL_BACK):
		return _pull_back(state, positions, enemies)
	if plan.goal == AiPlatoons.Goal.OBJECTIVE:
		# The first unit walks in; the others cover it from where they can fire, or follow.
		if not enemies.is_empty() and _is_held(state, unit.owner_id, plan.objective):
			var own: Array[Vector2] = [plan.objective]
			var firing: Variant = _firing_destination(state, positions, enemies, own, false)
			if firing != null:
				return firing
		return _into_goal(state, positions, plan.objective)
	return null if enemies.is_empty() else _fight(state, positions, enemies, goals)


func _is_held(state: GameState, player: int, goal: Vector2) -> bool:
	return state.units_near(goal, state.objectives.radius_m).any(
		func(u: Unit) -> bool: return u.owner_id == player
	)


## Where a worn-down unit goes: a point no enemy can fire at, best one it can still fire from, then
## as far from the enemy as it gets; where it stands when that is as good.
func _pull_back(state: GameState, positions: AiPositions, enemies: Array[Unit]) -> Vector2:
	var unit := positions.unit
	var firing := AiFiring.new(state, unit, enemies, _sight, _values, positions.reach_m)
	var here := firing.look(unit.position)
	if not here.exposed and firing.is_safe(here):
		return unit.position
	var points := positions.candidates(_rings(unit, enemies), [], 0.0)
	points.append_array(positions.rim().filter(positions.can_use))
	var entries: Array = []
	for c in points:
		var found := firing.look(c)
		var fires := 0 if found.shots.is_empty() else 1
		var away := _steps(found.nearest_m)
		var safe := 0 if found.exposed else 1
		entries.append([[safe, fires, away, -c.distance_to(unit.position), -c.y, -c.x], found])
	var actual := func(key: Array, found: AiFiring.Look) -> Array:
		var real := key.duplicate()
		real[0] = 1 if key[0] == 1 and firing.is_safe(found) else 0
		real[1] = 1 if key[1] == 1 and firing.value(found) > -INF else 0
		return real
	return _best_position(entries, actual)


## Where a direct-fire unit without an objective to walk into moves: to fire, or towards it.
func _fight(
	state: GameState, positions: AiPositions, enemies: Array[Unit], goals: Array[Vector2]
) -> Vector2:
	var unit := positions.unit
	var holding := _is_holding(state, unit.owner_id) and not goals.is_empty()
	# A platoon sent to fight leaves the objectives to those that were given one.
	var places := goals if _platoons == null else ([] as Array[Vector2])
	var firing: Variant = _firing_destination(state, positions, enemies, places, not holding)
	if firing != null:
		return firing
	# It only defends: it waits at its nearest objective instead of closing in.
	return _into_goal(state, positions, _nearest_goal(unit, goals))


## The point of the objective `goal` with the best defence bonus the unit can move to (then the one
## nearest its centre); out of reach, the point closest to it.
func _into_goal(state: GameState, positions: AiPositions, goal: Vector2) -> Vector2:
	var best: Variant = null
	var best_key: Array = []
	if positions.unit.position.distance_to(goal) - state.objectives.radius_m <= positions.reach_m:
		for point in positions.goal_points(goal, state.objectives.radius_m):
			var free: Variant = positions.standing(point)
			if free == null or not positions.can_use(free):
				continue
			var p: Vector2 = free
			if p.distance_to(goal) > state.objectives.radius_m:
				continue  # shifted past an obstacle and out of the objective
			var key := [state.map.defense_bonus_at(p), -_metres(p, goal), -p.y, -p.x]
			if best == null or key > best_key:
				best = p
				best_key = key
	return best if best != null else _closest_to(positions, goal)


## Where artillery moves (class comment); null when there is no enemy.
func _artillery_destination(state: GameState, unit: Unit, enemies: Array[Unit]) -> Variant:
	if enemies.is_empty():
		return null
	var firing := AiFiring.new(state, unit, enemies, _sight, _values)
	var here := firing.look(unit.position)
	var in_range := not here.shots.is_empty()
	if in_range and firing.is_safe(here):
		return unit.position
	var limit := float(unit.definition.min_range_m)
	var front := _front_m(state, unit, enemies)
	if front < INF:
		limit = maxf(limit, front + profile.artillery_standoff_m)
	var positions := AiPositions.new(state, unit, unit.move_budget_left, _ground, profile)
	var rings := _rings(unit, enemies, limit + _RING_SLACK_M)
	var points := positions.candidates(rings, [], 0.0)
	if not in_range:
		points.append_array(positions.rim().filter(positions.can_use))
	var entries: Array = []
	for c in points:
		var found := firing.look(c)
		var allowed := found.nearest_m >= limit
		var fires := allowed and not found.shots.is_empty()
		if in_range and (not fires or found.exposed):
			continue
		var travel := c.distance_to(unit.position)
		# Firing positions: the nearest one (least travel), out of reach first among equals.
		# Otherwise an allowed point as near the enemy as the limit lets it; with none allowed, as
		# far back as it can get.
		var key := [
			1 if fires else 0,
			1 if allowed else 0,
			-_steps(travel) if fires else 0,
			0 if found.exposed else 1,
			-roundi(found.nearest_m) if allowed else roundi(found.nearest_m),
			-travel,
			-c.y,
			-c.x,
		]
		entries.append([key, found])
	var actual := func(key: Array, found: AiFiring.Look) -> Array:
		if found.threats.is_empty() or firing.is_safe(found):
			return key
		if in_range:
			return []
		var unsafe := key.duplicate()
		unsafe[3] = 0
		return unsafe
	var best: Variant = _best_position(entries, actual)
	return best if best != null else unit.position


## The position of the entry [key, AiFiring.Look] with the highest key. The keys given are the best
## case, from distances alone; `actual(key, look)` returns the real one, never higher, or [] when
## the position is no good. It traces rays, so it is asked only while an entry can still win.
static func _best_position(entries: Array, actual: Callable) -> Variant:
	# The keys end in the position, so two entries never tie and the looks are not compared.
	entries.sort()
	entries.reverse()
	var best: Variant = null
	var best_key: Array = []
	for entry: Array in entries:
		if best != null and entry[0] <= best_key:
			break
		var key: Array = actual.call(entry[0], entry[1])
		if not key.is_empty() and (best == null or key > best_key):
			best = (entry[1] as AiFiring.Look).at
			best_key = key
	return best


## Circles worth standing on around the nearest enemies, as (x, y, radius), nearest enemy first: the
## unit's effective and maximum range, just outside the enemy's reach, as far as the unit
## can fire from there, and `extra_m` (0 = none).
func _rings(unit: Unit, enemies: Array[Unit], extra_m := 0.0) -> PackedVector3Array:
	var result := PackedVector3Array()
	var own := unit.definition
	for enemy in _nearest_enemies(unit, enemies):
		var radii: Array[float] = [own.effective_range_m - _RING_SLACK_M]
		radii.append(enemy.definition.max_range_m + _RING_SLACK_M)
		radii.append(own.max_range_m - _RING_SLACK_M)
		var used: Array[float] = []
		for radius in radii:
			if radius < own.min_range_m or radius > own.max_range_m or radius <= 0.0:
				continue
			if not used.has(radius):
				used.append(radius)
		if extra_m > 0.0 and not used.has(extra_m):
			used.append(extra_m)
		for radius in used:
			result.append(Vector3(enemy.position.x, enemy.position.y, radius))
	return result


## The ring_targets enemies nearest to `unit` (ties: id), nearest first.
func _nearest_enemies(unit: Unit, enemies: Array[Unit]) -> Array[Unit]:
	var keyed: Array = []
	for i in enemies.size():
		keyed.append([_metres(unit.position, enemies[i].position), i])
	keyed.sort()
	var result: Array[Unit] = []
	for entry: Array in keyed.slice(0, profile.ring_targets):
		result.append(enemies[entry[1]])
	return result


## Metres to the nearest enemy of the front-most living direct-fire unit of `unit`'s owner; INF when
## it has none.
func _front_m(state: GameState, unit: Unit, enemies: Array[Unit]) -> float:
	var best := INF
	for own in state.units_of(unit.owner_id):
		if not own.definition.is_indirect():
			best = minf(best, _nearest_m(own.position, enemies))
	return best


## Whether `player` only defends: it has a HOLD_HEXES condition and no TAKE_HEXES one (the
## defender of a contact battle). Its units wait for the enemy instead of closing in.
func _is_holding(state: GameState, player: int) -> bool:
	var holds := false
	for condition in state.objectives.conditions:
		if not condition.applies_to(player):
			continue
		if condition.kind == VictoryCondition.Kind.TAKE_HEXES:
			return false
		if condition.kind == VictoryCondition.Kind.HOLD_HEXES:
			holds = true
	return holds


## Points of the player's TAKE_HEXES and HOLD_HEXES conditions, in condition order, no duplicates.
func _objective_points(state: GameState, player: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for condition in state.objectives.conditions:
		if condition.uses_points() and condition.applies_to(player):
			for p in condition.points:
				if not result.has(p):
					result.append(p)
	return result


## The goals whose circle contains `p`.
func _goals_at(state: GameState, p: Vector2, goals: Array[Vector2]) -> Array[Vector2]:
	return goals.filter(
		func(goal: Vector2) -> bool: return p.distance_to(goal) <= state.objectives.radius_m
	)


## Whether `unit` stands in a goal its side owns.
func _holds_goal(state: GameState, unit: Unit, goals: Array[Vector2]) -> bool:
	for goal in _goals_at(state, unit.position, goals):
		if state.objective_owners[state.objectives.points.find(goal)] == unit.owner_id:
			return true
	return false


## Nearest of `goals` to `unit` (ties: first in `goals`); `goals` must not be empty.
func _nearest_goal(unit: Unit, goals: Array[Vector2]) -> Vector2:
	var best := goals[0]
	for goal in goals:
		if _metres(unit.position, goal) < _metres(unit.position, best):
			best = goal
	return best


## Nearest goal without a unit of the unit's owner in it (ties: first in `goals`); null if none.
func _nearest_open_goal(state: GameState, unit: Unit, goals: Array[Vector2]) -> Variant:
	var best: Variant = null
	var best_m := 0
	for goal in goals:
		var held := _is_held(state, unit.owner_id, goal)
		var d := _metres(unit.position, goal)
		if not held and (best == null or d < best_m):
			best = goal
			best_m = d
	return best


## Whole metres between two points.
static func _metres(a: Vector2, b: Vector2) -> int:
	return roundi(a.distance_to(b))


## A distance in steps of distance_step_m.
func _steps(metres: float) -> int:
	return roundi(metres / profile.distance_step_m)


## The rim of the reachable area and the lattice points inside it.
func _spread(positions: AiPositions) -> Array[Vector2]:
	var result := positions.rim()
	for i in positions.lattice():
		result.append(_ground.lattice_point(i))
	return result


## The point the unit can move to with the shortest way left to `goal` (then the nearest to it in a
## straight line): the best of the sampled ones, improved in small steps; its own position when that
## saves less than min_gain_m.
func _closest_to(positions: AiPositions, goal: Vector2) -> Vector2:
	var here := positions.unit.position
	var target: Variant = positions.near(TacticalSpace.snap(goal))
	if target != null:
		return target
	var ways := _ground.ways_to(goal)
	var keyed: Array = []
	for p in _spread(positions):
		keyed.append(_way_key(ways, p, goal))
	keyed.sort()
	var best := here
	var best_key := _way_key(ways, here, goal)
	for entry: Array in keyed:
		if entry >= best_key:
			break
		var p: Variant = positions.near(Vector2(entry[3], entry[2]))
		if p != null:
			best = p
			best_key = entry
			break
	for step in _REFINE_STEPS_M:
		var centre := best
		for k in 8:
			var p := TacticalSpace.snap(centre + Vector2.from_angle(TAU * k / 8.0) * step)
			var key := _way_key(ways, p, goal)
			if key < best_key and positions.can_use(p):
				best = p
				best_key = key
	return best if best.distance_to(here) >= profile.min_gain_m else here


static func _way_key(ways: NavArea, p: Vector2, goal: Vector2) -> Array:
	var cost := ways.cost_at(p)
	return [cost if cost >= 0 else NavArea.UNREACHED, _metres(p, goal), p.y, p.x]


## Where the unit moves to fire (class comment): the best candidate it can hit an enemy from, or –
## when there is none – the reachable point closest to the nearest place it could fire from (null
## instead when `approach` is false).
func _firing_destination(
	state: GameState,
	positions: AiPositions,
	enemies: Array[Unit],
	goals: Array[Vector2],
	approach: bool
) -> Variant:
	var unit := positions.unit
	var firing := AiFiring.new(state, unit, enemies, _sight, _values, positions.reach_m)
	var entries: Array = []
	for c in _firing_candidates(state, positions, enemies, goals):
		var found := firing.look(c)
		if found.shots.is_empty():
			continue
		var cover := profile.cover_weight * state.map.defense_bonus_at(c)
		var may_be_safe := not found.exposed and found.free_value > -INF
		var value: float = found.free_value if may_be_safe else found.value_of(found.shots[0])
		var travel := c.distance_to(unit.position)
		var key := [
			1 if may_be_safe else 0,
			value + cover,
			_steps(found.nearest_m),
			-travel,
			-c.y,
			-c.x,
		]
		entries.append([key, found])
	var actual := func(key: Array, found: AiFiring.Look) -> Array:
		var value := firing.value(found)
		if value == -INF:
			return []
		var real := key.duplicate()
		# With 0 the shot itself, or indirect fire, already says that an enemy can fire back.
		real[0] = 1 if key[0] == 1 and firing.is_safe(found) else 0
		real[1] = value + profile.cover_weight * state.map.defense_bonus_at(found.at)
		return real
	var best: Variant = _best_position(entries, actual)
	if best != null or not approach:
		return best
	return _closest_to(positions, _approach(state, firing, unit, enemies))


## _firing_goal, one for all units of a kind in a platoon.
func _approach(state: GameState, firing: AiFiring, unit: Unit, enemies: Array[Unit]) -> Vector2:
	if _platoons == null:
		return _firing_goal(state, firing, unit, enemies)
	var known := _platoons.plan_of(unit).approach
	if not known.has(unit.definition):
		known[unit.definition] = _firing_goal(state, firing, unit, enemies)
	return known[unit.definition]


## The candidates of a direct-fire unit with an enemy in range; none when it cannot get into range.
func _firing_candidates(
	state: GameState, positions: AiPositions, enemies: Array[Unit], goals: Array[Vector2]
) -> Array[Vector2]:
	var unit := positions.unit
	var range_m := unit.definition.max_range_m + _RING_SLACK_M
	var targets := PackedVector2Array()
	for enemy in enemies:
		if unit.position.distance_to(enemy.position) <= range_m + positions.reach_m:
			targets.append(enemy.position)
	if targets.is_empty():
		return []
	var radius := float(state.objectives.radius_m)
	return positions.candidates(_rings(unit, enemies), goals, radius, targets, range_m)


## The nearest place (of a bounded number around the nearest enemies, approach_rays of them checked)
## from which the unit could hit an enemy; the nearest enemy's position when none is found.
func _firing_goal(state: GameState, firing: AiFiring, unit: Unit, enemies: Array[Unit]) -> Vector2:
	var place := PlacementRules.for_unit(state, unit)
	var nearest := _nearest_enemies(unit, enemies)
	var keyed: Array = []
	for enemy in nearest:
		var index := enemies.find(enemy)
		var radii: Array[float] = [state.min_distance(unit, enemy) + _RING_SLACK_M]
		for share in _GOAL_RANGE_SHARES:
			radii.append(unit.definition.effective_range_m * share - _RING_SLACK_M)
		var bearing := (unit.position - enemy.position).angle()
		for radius in radii:
			for k in _GOAL_DIRECTIONS:
				var way := Vector2.from_angle(bearing + TAU * k / _GOAL_DIRECTIONS)
				var p := TacticalSpace.snap(enemy.position + way * radius)
				keyed.append([_metres(p, unit.position), p.y, p.x, index])
	keyed.sort()
	var checks := 0
	for entry: Array in keyed:
		var p := Vector2(entry[2], entry[1])
		if place.problem(p) != &"":
			continue
		checks += 1
		if checks > profile.approach_rays:
			break
		if firing.can_hit(p, entry[3]):
			return p
	return nearest[0].position if not nearest.is_empty() else unit.position


## Living enemies of `unit`'s owner, by id.
func _enemies(state: GameState, unit: Unit) -> Array[Unit]:
	var result: Array[Unit] = []
	for other: Unit in state.units.values():
		if other.owner_id != unit.owner_id and other.is_alive():
			result.append(other)
	result.sort_custom(func(a: Unit, b: Unit) -> bool: return a.id < b.id)
	return result


## Metres from `c` to the nearest of `enemies`; INF without any.
static func _nearest_m(c: Vector2, enemies: Array[Unit]) -> float:
	var best := INF
	for enemy in enemies:
		best = minf(best, _metres(c, enemy.position))
	return best


## Valid target with the highest target_score; ties: the lowest hp, then the lowest unit id.
## Targets it cannot hurt (no die face hits, e.g. a squad at its maximum range against a tank)
## are skipped. Null when nothing is in range. In a vehicle-level battle the target the unit's
## platoon fires at comes first unless the best one is better by more than focus_share of its score.
func _best_target(state: GameState, unit: Unit) -> Unit:
	var best: Unit = null
	var best_score := 0.0
	var focus: Unit = null
	var focus_score := 0.0
	var focus_id := _platoons.plan_of(unit).focus if _platoons != null else -1
	if unit.has_attacked:
		return null
	# Ascending ids, so keeping the first of equals keeps the lowest id.
	for other in _enemies(state, unit):
		if not _can_fire_at(unit, other):
			continue
		# A direct shot has a clear line here; for indirect fire the line decides about the counter.
		var sees := _smoke_sight.visible(other.position, unit.position)
		var d := unit.position.distance_to(other.position)
		var forecast := CombatForecast.compute_at_m(state, unit, other, d, sees)
		if forecast.hit_on <= 0:
			continue
		var score := target_score(forecast)
		if other.id == focus_id:
			focus = other
			focus_score = score
		# Scores within _SCORE_EPSILON tie: forecasts summed over different HP differ in the last bits.
		var tie := absf(score - best_score) <= _SCORE_EPSILON
		if best == null or (score > best_score and not tie) or (tie and other.hp < best.hp):
			best = other
			best_score = score
	if focus != null and best_score - focus_score <= profile.focus_share * absf(best_score):
		return focus
	return best


## AttackCommand.fire_problem == "" from where `unit` stands, with the sight lines of this turn.
func _can_fire_at(unit: Unit, other: Unit) -> bool:
	var d := unit.position.distance_to(other.position)
	if AttackCommand.fire_problem_m(unit.definition, d, true) != "":
		return false
	return unit.definition.is_indirect() or _smoke_sight.visible(other.position, unit.position)


## Expected value of an attack: damage dealt + KILL_BONUS x kill chance - damage taken back.
static func target_score(forecast: CombatForecast) -> float:
	return forecast.expected_damage + KILL_BONUS * forecast.kill_chance - forecast.counter_expected
