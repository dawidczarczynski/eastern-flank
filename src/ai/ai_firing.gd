class_name AiFiring
extends RefCounted
## What one unit could do from a position (TASK-209): which enemies it could hit and with what
## expected value, whether an enemy could fire back, how far the nearest enemy is. Distances are
## tested first; a ray is traced only when somebody asks whether a shot is real (value, is_safe), so
## most positions are ruled out without one. Positions are weighed as if the enemy stayed where
## it is; smoke is not considered. Valid while no unit moves or loses strength; no randomness.

## Values are whole numbers of this step, so that equal forecasts compare equal.
const _PRECISION := 1e-6
## Value of a shot that cannot hurt.
const _NO_HIT := -(1 << 50)
## Bits of the enemy index in an entry of Look.shots.
const _INDEX_BITS := 12
## Beyond the effective range the hit chance is taken in steps of this many metres (at the far end
## of the step), so positions share it.
const _RANGE_STEP_M := 50.0
## Bits a range step (or an enemy index) takes in a key of _own_values.
const _STEP_BITS := 20

var _state: GameState
var _unit: Unit
var _sight: SightLines
var _enemies: Array[Unit]
## Range limits in whole centimetres, tolerance included (AttackCommand.fire_problem_m).
var _min_cm: int
var _max_cm: int
var _enemy_min_cm := PackedInt64Array()
var _enemy_max_cm := PackedInt64Array()
## Enemy positions, and the metres beyond which neither side can fire.
var _at := PackedVector2Array()
var _far_m := PackedFloat32Array()
## The enemies `look` has to ask: those that can matter within `reach_m` of the unit.
var _asked := PackedInt32Array()
var _effective_m: float
var _enemy_effective_m := PackedFloat32Array()
var _enemy_indirect := PackedByteArray()
## Everything a forecast depends on -> expected value, everything a hit chance depends on -> faces;
## shared by the decisions of one battle.
var _values: Dictionary
## Unit -> its defence where it stands (AttackCommand.defence).
var _defences := {}
## Expected values for this unit by enemy index and the two range steps (_value).
var _own_values := {}


## What is known about a position before any ray.
class Look:
	extends RefCounted
	var at := Vector2.ZERO
	## Metres to the nearest enemy.
	var nearest_m := INF
	## Every shot that is in range and can hurt, best first (then the lowest enemy index): minus its
	## value in steps of _PRECISION, shifted by _INDEX_BITS, plus the enemy index. Read it with
	## value_of / enemy_of.
	var shots := PackedInt64Array()
	## Best value among the enemies that could not fire back at any rate; -INF without one.
	var free_value := -INF
	## Direct-fire enemies in range (indices): they can fire here if they see it.
	var threats := PackedInt32Array()
	## An enemy can fire here without seeing it (indirect fire).
	var exposed := false

	func value_of(shot: int) -> float:
		return -(shot >> _INDEX_BITS) * _PRECISION

	func enemy_of(shot: int) -> int:
		return shot & ((1 << _INDEX_BITS) - 1)


func _init(
	state: GameState,
	unit: Unit,
	enemies: Array[Unit],
	sight: SightLines,
	values := {},
	reach_m := INF
) -> void:
	_values = values
	_state = state
	_unit = unit
	_enemies = enemies
	_sight = sight
	_min_cm = _low_cm(unit.definition)
	_max_cm = _high_cm(unit.definition)
	_effective_m = unit.definition.effective_range_m
	for enemy in enemies:
		_enemy_min_cm.append(_low_cm(enemy.definition))
		_enemy_max_cm.append(_high_cm(enemy.definition))
		_enemy_effective_m.append(enemy.definition.effective_range_m)
		_enemy_indirect.append(1 if enemy.definition.is_indirect() else 0)
		_at.append(enemy.position)
		_far_m.append(maxi(_max_cm, _high_cm(enemy.definition)) / 100.0 + 1.0)
	_ask_within(reach_m)


## Leaves out the enemies that from no point within `reach_m` of the unit are in range of anything
## or the nearest one. Later `look`s must stay within it.
func _ask_within(reach_m: float) -> void:
	var nearest := INF
	for at in _at:
		nearest = minf(nearest, _unit.position.distance_to(at))
	for i in _at.size():
		var least := _unit.position.distance_to(_at[i]) - reach_m - 1.0
		if reach_m == INF or least <= _far_m[i] or least <= nearest + reach_m:
			_asked.append(i)


static func _low_cm(definition: UnitDefinition) -> int:
	return definition.min_range_m * 100 - AttackCommand.RANGE_TOLERANCE_CM


static func _high_cm(definition: UnitDefinition) -> int:
	return definition.max_range_m * 100 + AttackCommand.RANGE_TOLERANCE_CM


## Position `c` by distances alone. The inner loop of the AI: what the helpers below do is written
## out in it.
func look(c: Vector2) -> Look:
	var result := Look.new()
	result.at = c
	var nearest := INF
	var free := _NO_HIT
	var shots := PackedInt64Array()
	for i in _asked:
		var d := c.distance_to(_at[i])
		if d < nearest:
			nearest = d
		if d > _far_m[i]:
			continue
		var cm := roundi(d * 100.0)
		var returns := cm <= _enemy_max_cm[i] and cm >= _enemy_min_cm[i]
		if returns:
			if _enemy_indirect[i] == 1:
				result.exposed = true
			else:
				result.threats.append(i)
		if cm > _max_cm or cm < _min_cm:
			continue
		var step := ceili((d - _effective_m) / _RANGE_STEP_M) if d > _effective_m else 0
		var back := -1
		if returns:
			var far := d - _enemy_effective_m[i]
			back = ceili(far / _RANGE_STEP_M) if far > 0.0 else 0
		var key := (((step << _STEP_BITS) + back + 1) << _STEP_BITS) + i
		var value: Variant = _own_values.get(key)
		if value == null:
			value = _worked_out(i, step, back)
			_own_values[key] = value
		var steps: int = value
		if steps == _NO_HIT:
			continue
		shots.append((-steps << _INDEX_BITS) + i)
		if not returns and steps > free:
			free = steps
	shots.sort()
	result.shots = shots
	result.nearest_m = nearest
	if free != _NO_HIT:
		result.free_value = free * _PRECISION
	return result


## Whether no enemy can fire at the position (range, line of sight).
func is_safe(found: Look) -> bool:
	if found.exposed:
		return false
	for i in found.threats:
		if _sight.visible(_enemies[i].position, found.at):
			return false
	return true


## Value of the best shot the unit really has there; -INF without one.
func value(found: Look) -> float:
	for shot in found.shots:
		if can_see(found.at, found.enemy_of(shot)):
			return found.value_of(shot)
	return -INF


## Whether the unit's fire from `c` is not blocked on the way to enemy `i` (range not looked at).
func can_see(c: Vector2, i: int) -> bool:
	return _unit.definition.is_indirect() or _sight.visible(_enemies[i].position, c)


## Whether the unit could hit enemy `i` from `c`: range, a face that hits, line of sight.
func can_hit(c: Vector2, i: int) -> bool:
	var d := c.distance_to(_at[i])
	var cm := roundi(d * 100.0)
	if cm > _max_cm or cm < _min_cm or not _hurts(i, d):
		return false
	return can_see(c, i)


## Whether a strike at enemy `i` over `d` metres has a face that hits.
func _hurts(i: int, d: float) -> bool:
	return _hit_on(_unit, _enemies[i], _step(d, _effective_m), 0) > 0


## Expected value (AiPlayer.target_score) in steps of _PRECISION of a strike at enemy `i` in the
## range steps `step` and, when it can fire back, `back` (else -1); _NO_HIT when no face hits.
func _worked_out(i: int, step: int, back: int) -> int:
	var enemy := _enemies[i]
	var faces := _hit_on(_unit, enemy, step, 0)
	if faces <= 0:
		return _NO_HIT
	if _unit.definition.is_indirect():
		return 0  # artillery does not choose its place by the target
	var counter := -1
	if back >= 0:
		counter = _hit_on(enemy, _unit, back, OrderRules.counter_modifier(enemy))
	var key := [_unit.definition, _unit.hp, enemy.definition, enemy.hp, faces, counter]
	if not _values.has(key):
		var forecast := CombatForecast.of_faces(_state, _unit, enemy, faces, counter)
		_values[key] = roundi(AiPlayer.target_score(forecast) / _PRECISION)
	return _values[key]


## Range step of `d` metres for a weapon with this effective range: 0 up to it, where the hit chance
## does not depend on the distance.
static func _step(d: float, effective_m: float) -> int:
	return ceili((d - effective_m) / _RANGE_STEP_M) if d > effective_m else 0


## AttackCommand.hit_on_at_m at the far end of range step `step` of the striker, by all it depends
## on.
func _hit_on(striker: Unit, victim: Unit, step: int, modifier: int) -> int:
	if not _defences.has(victim):
		_defences[victim] = AttackCommand.defence(_state, victim)
	var key := [striker.definition, step, modifier, _defences[victim]]
	if not _values.has(key):
		var own := striker.definition
		var d := minf(own.effective_range_m + step * _RANGE_STEP_M, own.max_range_m)
		_values[key] = AttackCommand.hit_on_at_m(_state, striker, victim, d, modifier)
	return _values[key]
