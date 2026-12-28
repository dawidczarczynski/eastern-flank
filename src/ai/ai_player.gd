class_name AiPlayer
extends RefCounted
## Simple AI: every unit moves to a firing position (_firing_destination), attacks the enemy it
## can hit with the best expected result (_best_target: CombatForecast expected damage +
## KILL_BONUS x kill chance - expected counter; TASK-089a), then the AI ends the turn.
## Firing positions (TASK-131a, weapon ranges and line of sight): of the reachable hexes (and the
## current one) from which the unit can hit an enemy, it prefers one outside every enemy's reach
## (AttackCommand.fire_problem from where the enemy stands), then the best target score from
## there, then the largest distance to the nearest enemy (it stays at the longest range that
## keeps the full hit chance), then its current hex, then the lowest (y, x). When no reachable
## hex can hit anything, it heads for the nearest hex (hex distance, ties lowest (y, x)) that can.
## Objectives (TASK-088): when the player has TAKE_HEXES / HOLD_HEXES conditions, their hexes are
## goals. A unit standing on one stays there (it still attacks); otherwise, when the nearest goal
## not occupied by an own unit is not farther than the nearest enemy, the unit moves as close to
## that goal as it can. Without such conditions the behaviour is the plain one above.
## With limited command points (TASK-091) the units act best action first (_units_in_order) and
## units that can no longer be activated are skipped; unlimited, the order is by unit id.
## Rocket artillery (indirect fire, TASK-170b) ignores objectives and plays from behind the line
## (_artillery_destination): with an enemy in range it fires from where it stands (only when an
## enemy can fire back there and a firing tile out of every enemy's reach is reachable does it
## move there first); otherwise it moves to the nearest reachable tile that puts an enemy in
## range, never inside its minimum range and at least ARTILLERY_STANDOFF hexes farther from the
## enemy than the front-most own direct-fire company; with no such tile it closes up to that
## limit, or falls back to it.
## Orders (TASK-081c, GDD "Unit orders" / "AI use"): rocket artillery that fired from inside an
## enemy's maximum range Scoots away (_scoot); after all units acted, units on held objective
## hexes Dig in, and dug infantry there Ambushes (_objective_orders). No Smoke or Blind fire;
## the orders never touch the rng.
## Acts only through commands – the same rules as for the player.
## Positions (TASK-208, a bridge until TASK-209): units stand anywhere, but the AI still picks its
## firing positions among the centres of the reachable tiles (plus where the unit stands) and counts
## the distances of its heuristics in tiles; range, sight and hit chances are the real metre rules.
## Towards a goal it moves to the reachable navigation cell nearest to it (_closest_to). An
## interrupted move is re-planned with the budget left, at most MAX_REPLANS times.

const _INF := 1 << 30
## How many hexes rocket artillery keeps behind the front-most own direct-fire company (distance
## to the nearest enemy): an AI heuristic, not balance (TASK-170b).
const ARTILLERY_STANDOFF := 2
## Weight of the kill chance in the target score (target_score): an AI heuristic, not balance.
const KILL_BONUS := 2.0
## Target scores closer than this count as equal (_best_target falls back to HP, then id).
const _SCORE_EPSILON := 1e-9
## Firing positions compare target scores rounded to this step (_firing_value).
const _SCORE_PRECISION := 1e-6
## Action scores used to spend limited command points (_action_score).
const _ATTACK_SCORE := 100
const _KILL_SCORE := 100
const _MOVE_SCORE := 10

## How often one unit's move is planned again after an interruption in one turn.
const MAX_REPLANS := 4
## _closest_to looks at every n-th navigation cell in both directions.
const _CELL_STRIDE := 4

## Line-of-sight results on `_sight_map` (key: both points, lower (y, x) first), smoke left out:
## sight depends on the terrain only, which does not change during a battle (TASK-170b turn time).
var _sight := {}
var _sight_map: TacticalMap = null


func take_turn(sim: GameSimulation) -> void:
	var state := sim.state
	if state.map != _sight_map:
		_sight_map = state.map
		_sight.clear()
	var goals := _objective_points(state, state.current_player)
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
			_scoot(sim, unit)
	_objective_orders(sim, goals)
	if state.is_over():
		return
	sim.execute(EndTurnCommand.new())


## Moves `unit` to its destination, planning again while an enemy interrupts it (at most MAX_REPLANS
## times). False when it has nothing to do (no enemy, no goal).
func _move(sim: GameSimulation, unit: Unit, goals: Array[Vector2]) -> bool:
	for i in MAX_REPLANS + 1:
		var best: Variant = _destination(sim.state, unit, goals)
		if best == null:
			return false
		if best == unit.position or not sim.execute(MoveUnitCommand.new(unit.id, best)):
			return true
		if not unit.is_alive() or sim.state.is_over() or not unit.move_interrupted:
			return true
	return true


## Scoot (TASK-081c): rocket artillery that fired from a hex within an enemy's maximum range
## moves to the hex within the order's move budget farthest from the nearest enemy (ties lowest
## (y, x)); it stays when no hex there is farther than where it stands.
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
	var best := unit.position
	var best_key := [_nearest_distance(unit.position, enemies), INF, INF]
	for c: Vector2 in _reachable_centres(state, unit, ScootCommand.budget()):
		var key := [_nearest_distance(c, enemies), -c.y, -c.x]
		if _key_greater(key, best_key):
			best = c
			best_key = key
	if best != unit.position:
		sim.execute(ScootCommand.new(unit.id, best))


## Dig in and Ambush (TASK-081c), after every unit has moved and fired, so the orders only use
## command points left over: infantry or a tank on an objective hex its side holds that has not
## attacked digs in; infantry already dug there with its action slot free ambushes. By id.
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


## The current player's units in the order they act: by id; when the player has limited command
## points (TASK-091) by descending action score so the points go to the best actions (ties: id).
func _units_in_order(state: GameState, goals: Array[Vector2]) -> Array[Unit]:
	var units := state.units_of(state.current_player)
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
	var best := 0
	for other: Unit in state.units.values():
		if other.owner_id == unit.owner_id or not other.is_alive():
			continue
		if _fire_problem(state, unit.definition, from, other.position) != "":
			continue
		var faces := AttackCommand.hit_on_at_m(state, unit, other, from.distance_to(other.position))
		if faces <= 0:
			continue
		var damage := mini(AttackCommand.compute_damage(state, unit, other), other.hp)
		var score := _ATTACK_SCORE + damage + (_KILL_SCORE if damage >= other.hp else 0)
		best = maxi(best, score)
	if best > 0:
		return best
	return _MOVE_SCORE if from != unit.position else 0


## Where `unit` moves (its own position = stay); null when it has nothing to do (no enemy, no goal).
func _destination(state: GameState, unit: Unit, goals: Array[Vector2]) -> Variant:
	if unit.definition.is_indirect():
		return _artillery_destination(state, unit)
	if not _goals_at(state, unit.position, goals).is_empty():
		return unit.position
	var enemy := _nearest_enemy(state, unit)
	var goal: Variant = _nearest_open_goal(state, unit, goals)
	if goal != null:
		var to_goal := _tiles(state, unit.position, goal)
		if enemy == null or to_goal <= _tiles(state, unit.position, enemy.position):
			return _closest_to(state, unit, goal)
	if enemy == null:
		return null
	if not _is_holding(state, unit.owner_id) or goals.is_empty():
		return _firing_destination(state, unit)
	return _holding_destination(state, unit, goals)


## Where a unit of a side that only defends moves (_is_holding): to a reachable firing tile, else
## as close to its nearest objective as it gets (it waits there instead of closing in).
func _holding_destination(state: GameState, unit: Unit, goals: Array[Vector2]) -> Vector2:
	var firing: Variant = _firing_destination(state, unit, false)
	if firing != null:
		return firing
	return _closest_to(state, unit, _nearest_goal(state, unit, goals))


## Where rocket artillery moves (class comment); null when there is no enemy.
func _artillery_destination(state: GameState, unit: Unit) -> Variant:
	var enemies := _enemies(state, unit)
	if enemies.is_empty():
		return null
	var in_range := _can_fire_from(state, unit, unit.position, enemies)
	if in_range and _is_safe(state, unit.position, enemies):
		return unit.position
	var front := _front_distance(state, unit, enemies)
	var limit := maxi(
		unit.definition.min_hexes(), front + ARTILLERY_STANDOFF if front < _INF else 0
	)
	var candidates := _candidates(state, unit)
	var best: Variant = null
	var best_key: Array = []
	for c in candidates:
		var nearest := _nearest_distance(c, enemies)
		var allowed := nearest >= limit
		var fires := allowed and _can_fire_from(state, unit, c, enemies)
		var safe := fires and _is_safe(state, c, enemies)
		if in_range and not safe:
			continue
		# Firing tiles: the nearest one (least travel), out of reach first among equals.
		# Otherwise: an allowed tile as near the enemy as the limit lets it; with none allowed,
		# as far back as it can get.
		var key := [
			1 if fires else 0,
			1 if allowed else 0,
			-_tiles(state, unit.position, c) if fires else 0,
			1 if safe else 0,
			-nearest if allowed else nearest,
			1 if c == unit.position else 0,
			-c.y,
			-c.x,
		]
		if best == null or _key_greater(key, best_key):
			best = c
			best_key = key
	if best == null:
		return unit.position
	return best


## AttackCommand.fire_problem with the line of sight cached (`_sight`): the same answers.
func _fire_problem(
	state: GameState, definition: UnitDefinition, from: Vector2, to: Vector2
) -> String:
	var problem := AttackCommand.fire_problem_m(definition, from.distance_to(to), true)
	if problem != "" or definition.is_indirect():
		return problem
	var a := from
	var b := to
	if b.y < a.y or (b.y == a.y and b.x < a.x):
		a = to
		b = from
	var key := Vector4(a.x, a.y, b.x, b.y)
	if not _sight.has(key):
		var eye := LineOfSight.EYE_HEIGHT_M
		_sight[key] = TacticalLineOfSight.visible(state.map, a, b, eye, eye, PackedVector3Array())
	return "" if _sight[key] else "no_line_of_sight"


## Whether `unit` standing on `from` could hit one of `enemies` with a non-zero chance.
func _can_fire_from(state: GameState, unit: Unit, from: Vector2, enemies: Array[Unit]) -> bool:
	for enemy in enemies:
		if _fire_problem(state, unit.definition, from, enemy.position) != "":
			continue
		if AttackCommand.hit_on_at_m(state, unit, enemy, from.distance_to(enemy.position)) > 0:
			return true
	return false


## Distance to the nearest enemy of the front-most living direct-fire company of `unit`'s owner;
## _INF when it has none.
func _front_distance(state: GameState, unit: Unit, enemies: Array[Unit]) -> int:
	var best := _INF
	for own in state.units_of(unit.owner_id):
		if own.is_alive() and not own.definition.is_indirect():
			best = mini(best, _nearest_distance(own.position, enemies))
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


## Whether `unit` stands on a goal its side owns.
func _holds_goal(state: GameState, unit: Unit, goals: Array[Vector2]) -> bool:
	for goal in _goals_at(state, unit.position, goals):
		if state.objective_owners[state.objectives.points.find(goal)] == unit.owner_id:
			return true
	return false


## Nearest of `goals` to `unit` (ties: first in `goals`); `goals` must not be empty.
func _nearest_goal(state: GameState, unit: Unit, goals: Array[Vector2]) -> Vector2:
	var best := goals[0]
	for goal in goals:
		if _tiles(state, unit.position, goal) < _tiles(state, unit.position, best):
			best = goal
	return best


## Nearest goal without a unit of the unit's owner on it (ties: first in `goals`); null if none.
func _nearest_open_goal(state: GameState, unit: Unit, goals: Array[Vector2]) -> Variant:
	var best: Variant = null
	var best_dist := _INF
	for goal in goals:
		var held := state.units_near(goal, state.objectives.radius_m).any(
			func(u: Unit) -> bool: return u.owner_id == unit.owner_id
		)
		var d := _tiles(state, unit.position, goal)
		if not held and d < best_dist:
			best = goal
			best_dist = d
	return best


## Distance in tiles between the tiles under two points (the unit of the AI's heuristics).
func _tiles(state: GameState, a: Vector2, b: Vector2) -> int:
	return Hex.distance(state.map.hex_at(a), state.map.hex_at(b))


## Centres of the tiles `unit` can move to within `budget` cost units, by (y, x).
func _reachable_centres(state: GameState, unit: Unit, budget: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for c: Vector2i in HexBridge.reachable(state, unit, budget):
		result.append(HexBridge.centre(state, c))
	return result


## Where `unit` stands and every tile centre it can move to.
func _candidates(state: GameState, unit: Unit) -> Array[Vector2]:
	var result: Array[Vector2] = [unit.position]
	result.append_array(_reachable_centres(state, unit, unit.move_budget_left))
	return result


## The position nearest to `goal` the unit can move to: `goal` itself, else the best of every
## _CELL_STRIDE-th reachable navigation cell; its own position when none is nearer (ties: the
## cheapest cell to reach).
func _closest_to(state: GameState, unit: Unit, goal: Vector2) -> Vector2:
	if Movement.route(state, unit, goal, unit.move_budget_left)["problem"] == "":
		return goal
	var best := unit.position
	if unit.move_budget_left <= 0:
		return best
	var best_dist := best.distance_to(goal)
	var area := Movement.reachable(state, unit, unit.move_budget_left)
	var nav := state.map.nav()
	var circles := state.obstacle_circles(unit)
	var width := area.grid_width
	for i in area.cells:
		@warning_ignore("integer_division")
		var row := i / width
		if row % _CELL_STRIDE != 0 or (i - row * width) % _CELL_STRIDE != 0:
			continue
		var p := nav.cell_centre(i)
		var d := p.distance_to(goal)
		if d < best_dist - 0.5 and Movement.can_stand(state.map, circles, TacticalSpace.snap(p)):
			best = TacticalSpace.snap(p)
			best_dist = d
	return best


## Where `unit` moves to fire (see the class comment): the best reachable firing hex, or – when
## none can hit an enemy – the reachable hex closest to the nearest hex that can (null instead
## when `approach` is false).
func _firing_destination(state: GameState, unit: Unit, approach: bool = true) -> Variant:
	var enemies := _enemies(state, unit)
	var candidates := _candidates(state, unit)
	var forecasts := {}
	var best: Variant = null
	var best_key: Array = []
	for c in candidates:
		var value: Variant = _firing_value(state, unit, c, enemies, forecasts)
		if value == null:
			continue
		var key := [
			1 if _is_safe(state, c, enemies) else 0,
			value,
			_nearest_distance(c, enemies),
			1 if c == unit.position else 0,
			-c.y,
			-c.x,
		]
		if best == null or _key_greater(key, best_key):
			best = c
			best_key = key
	if best != null:
		return best
	if not approach:
		return null
	var goal: Variant = _nearest_firing_place(state, unit, enemies)
	if goal == null:
		return unit.position
	return _closest_to(state, unit, goal)


## Living enemies of `unit`'s owner, by id.
func _enemies(state: GameState, unit: Unit) -> Array[Unit]:
	var result: Array[Unit] = []
	for other: Unit in state.units.values():
		if other.owner_id != unit.owner_id and other.is_alive():
			result.append(other)
	result.sort_custom(func(a: Unit, b: Unit) -> bool: return a.id < b.id)
	return result


## The best target_score `unit` would get firing from `from` (at enemies it can hit with a
## non-zero chance); null when it can hit none. `forecasts` caches the score per enemy, distance
## and counter possibility (all the forecast depends on during one decision).
func _firing_value(
	state: GameState, unit: Unit, from: Vector2, enemies: Array[Unit], forecasts: Dictionary
) -> Variant:
	var best: Variant = null
	for enemy in enemies:
		if _fire_problem(state, unit.definition, from, enemy.position) != "":
			continue
		var d := from.distance_to(enemy.position)
		if AttackCommand.hit_on_at_m(state, unit, enemy, d) <= 0:
			continue
		var counter := _fire_problem(state, enemy.definition, enemy.position, from) == ""
		var cache_key := Vector3i(enemy.id, roundi(d * 100.0), 1 if counter else 0)
		if not forecasts.has(cache_key):
			forecasts[cache_key] = _snap(
				target_score(CombatForecast.compute_at_m(state, unit, enemy, d, true))
			)
		var score: float = forecasts[cache_key]
		if best == null or score > best:
			best = score
	return best


## A score rounded to _SCORE_PRECISION steps so that equal forecasts compare equal.
static func _snap(score: float) -> float:
	return roundf(score / _SCORE_PRECISION) * _SCORE_PRECISION


## True when no enemy can fire at `c` from where it stands (range, line of sight).
func _is_safe(state: GameState, c: Vector2, enemies: Array[Unit]) -> bool:
	for enemy in enemies:
		if _fire_problem(state, enemy.definition, enemy.position, c) == "":
			return false
	return true


## Distance in whole tile pitches (rounded metres) from `c` to the nearest of `enemies`.
static func _nearest_distance(c: Vector2, enemies: Array[Unit]) -> int:
	var best := _INF
	for enemy in enemies:
		best = mini(best, roundi(c.distance_to(enemy.position) / TacticalSpace.TILE_PITCH_M))
	return best


## Whether sort key `a` beats `b` (element-wise, first difference decides; equal = false).
static func _key_greater(a: Array, b: Array) -> bool:
	for i in a.size():
		if a[i] != b[i]:
			return a[i] > b[i]
	return false


## The nearest tile centre where the unit could stand (tiles from `unit`, ties lowest (y, x)) and
## hit an enemy; null when there is none on the map.
func _nearest_firing_place(state: GameState, unit: Unit, enemies: Array[Unit]) -> Variant:
	var circles := state.obstacle_circles(unit)
	var own := HexBridge.hex_of(state, unit)
	var keyed: Array = []
	for c in state.map.grid().coords():
		keyed.append([Hex.distance(own, c), c.y, c.x])
	keyed.sort()
	for entry: Array in keyed:
		var p := HexBridge.centre(state, Vector2i(entry[2], entry[1]))
		if Movement.can_stand(state.map, circles, p) and _can_fire_from(state, unit, p, enemies):
			return p
	return null


func _nearest_enemy(state: GameState, unit: Unit) -> Unit:
	var best: Unit = null
	var best_dist := _INF
	for other: Unit in state.units.values():
		if other.owner_id == unit.owner_id or not other.is_alive():
			continue
		var d := _tiles(state, unit.position, other.position)
		if d < best_dist:
			best = other
			best_dist = d
	return best


## Valid target with the highest target_score; ties: the lowest hp, then the lowest unit id.
## Targets it cannot hurt (no die face hits, e.g. a squad at its maximum range against a tank)
## are skipped. Null when nothing is in range.
func _best_target(state: GameState, unit: Unit) -> Unit:
	var best: Unit = null
	var best_score := 0.0
	# valid_targets is ascending, so keeping the first of equals keeps the lowest id.
	for id: int in AttackCommand.valid_targets(state, unit.id):
		var other := state.get_unit(id)
		var forecast := AttackCommand.forecast(state, unit, other)
		if forecast.hit_on <= 0:
			continue
		var score := target_score(forecast)
		# Scores within _SCORE_EPSILON tie: forecasts summed over different HP differ in the last bits.
		var tie := absf(score - best_score) <= _SCORE_EPSILON
		if best == null or (score > best_score and not tie) or (tie and other.hp < best.hp):
			best = other
			best_score = score
	return best


## Expected value of an attack: damage dealt + KILL_BONUS x kill chance - damage taken back.
static func target_score(forecast: CombatForecast) -> float:
	return forecast.expected_damage + KILL_BONUS * forecast.kill_chance - forecast.counter_expected
