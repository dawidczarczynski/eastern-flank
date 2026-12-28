class_name AiFiring
extends RefCounted
## What one unit could do from a position (TASK-209): which enemies it could hit and with what
## expected value, whether an enemy could fire back, how far the nearest enemy is. Distances are
## tested first; a ray is traced only when somebody asks whether a shot is real (value, is_safe), so
## most positions are ruled out without one. Positions are weighed as if the enemy stayed where
## it is; smoke is not considered. Valid while no unit moves or loses strength; no randomness.

## Values are rounded to this step so that equal forecasts compare equal.
const _PRECISION := 1e-6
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
	## [-value, enemy index] of every shot that is in range and can hurt, best first.
	var shots: Array = []
	## Best value among the enemies that could not fire back at any rate; -INF without one.
	var free_value := -INF
	## Direct-fire enemies in range (indices): they can fire here if they see it.
	var threats := PackedInt32Array()
	## An enemy can fire here without seeing it (indirect fire).
	var exposed := false


func _init(
	state: GameState, unit: Unit, enemies: Array[Unit], sight: SightLines, values := {}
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


static func _low_cm(definition: UnitDefinition) -> int:
	return definition.min_range_m * 100 - AttackCommand.RANGE_TOLERANCE_CM


static func _high_cm(definition: UnitDefinition) -> int:
	return definition.max_range_m * 100 + AttackCommand.RANGE_TOLERANCE_CM


## Position `c` by distances alone.
func look(c: Vector2) -> Look:
	var result := Look.new()
	result.at = c
	for i in _at.size():
		var d := c.distance_to(_at[i])
		if d < result.nearest_m:
			result.nearest_m = d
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
		var value := _value(i, d, returns)
		if value == -INF:
			continue
		result.shots.append([-value, i])
		if not returns:
			result.free_value = maxf(result.free_value, value)
	result.shots.sort()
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
	for shot: Array in found.shots:
		if can_see(found.at, shot[1]):
			return -shot[0]
	return -INF


## Whether the unit's fire from `c` is not blocked on the way to enemy `i` (range not looked at).
func can_see(c: Vector2, i: int) -> bool:
	return _unit.definition.is_indirect() or _sight.visible(_enemies[i].position, c)


## Whether the unit could hit enemy `i` from `c`: range, a face that hits, line of sight.
func can_hit(c: Vector2, i: int) -> bool:
	var d := c.distance_to(_at[i])
	var cm := roundi(d * 100.0)
	if cm > _max_cm or cm < _min_cm or _value(i, d, false) == -INF:
		return false
	return can_see(c, i)


## Expected value (AiPlayer.target_score) of a strike at enemy `i` over `d` metres; -INF when no
## face hits.
func _value(i: int, d: float, returns: bool) -> float:
	var step := _step(d, _effective_m)
	var back := _step(d, _enemy_effective_m[i]) if returns else -1
	var key := (((step << _STEP_BITS) + back + 1) << _STEP_BITS) + i
	if not _own_values.has(key):
		_own_values[key] = _worked_out(i, step, back)
	return _own_values[key]


func _worked_out(i: int, step: int, back: int) -> float:
	var enemy := _enemies[i]
	var faces := _hit_on(_unit, enemy, step, 0)
	if faces <= 0:
		return -INF
	if _unit.definition.is_indirect():
		return 0.0  # artillery does not choose its place by the target
	var counter := -1
	if back >= 0:
		counter = _hit_on(enemy, _unit, back, OrderRules.counter_modifier(enemy))
	var key := [_unit.definition, _unit.hp, enemy.definition, enemy.hp, faces, counter]
	if not _values.has(key):
		var forecast := CombatForecast.of_faces(_state, _unit, enemy, faces, counter)
		_values[key] = snappedf(AiPlayer.target_score(forecast), _PRECISION)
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
