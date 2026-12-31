class_name FarmGreen
extends RefCounted
## The green of the farmsteads on the open land of the operational map's battles (TASK-350):
## beside a farmhouse an orchard of a few rows of small trees, on another side a row of old trees
## or a mixed belt as a wind break. Pure, by the hash of the house's place; the numbers are
## RealParcelLook's. TreeLines.Cut asks it on the workers, one house at a time, and plants them.

const SALT := 0x3511
## Room (metres) to every footprint.
const ROOM_M := 4.0
## Corners, sides and middle of an orchard must all be free.
const CHECKS := 3

var _footprints: BuildingFootprints
var _settings: RealParcelLook
var _seed := 0
## The houses with green of their own, footprint indices.
var _farms := PackedInt32Array()


## The farms inside `area_m` (metres).
func _init(
	footprints: BuildingFootprints, settings: RealParcelLook, seed_value: int, area_m: Rect2
) -> void:
	_footprints = footprints
	_settings = settings
	_seed = seed_value
	for i in footprints.count():
		if area_m.has_point(footprints.bounds(i).get_center()) and _is_house(i) and _is_farm(i):
			_farms.append(i)


func count() -> int:
	return _farms.size()


## The house of farm `n`: its middle in metres.
func place(n: int) -> Vector2:
	return _footprints.bounds(_farms[n]).get_center()


func _is_house(i: int) -> bool:
	if _footprints.is_point(i):
		return false
	var size := _footprints.bounds(i).size
	var area := size.x * size.y
	return area >= _settings.farm_house_m2.x and area <= _settings.farm_house_m2.y


## A house among few buildings whose roll is the lowest within the farm distance: so two farms never
## stand closer.
func _is_farm(i: int) -> bool:
	var at := _footprints.bounds(i).get_center()
	var reach := _settings.farm_distance_m
	var near := _footprints.candidates(Rect2(at, Vector2.ZERO).grow(reach))
	if near.size() > _settings.farm_buildings_max:
		return false
	var own := _roll(at, 0)
	for k in near:
		if k == i or not _is_house(k):
			continue
		var other := _roll(_footprints.bounds(k).get_center(), 0)
		if other < own or (other == own and k < i):
			return false
	return not _in_town(at)


## Whether buildings (by their bounds) cover much of the ground around `at`.
func _in_town(at: Vector2) -> bool:
	var around := Rect2(at, Vector2.ZERO).grow(_settings.farm_town_m)
	var built := 0.0
	for k in _footprints.candidates(around):
		built += _footprints.bounds(k).intersection(around).get_area()
	return built > _settings.farm_built_max * around.get_area()


## Whether a tree of a line of `kind` at `p` (metres) keeps its crown off every building.
func has_room(p: Vector2, kind: int) -> bool:
	var room := ROOM_M if kind == TreeLines.Kind.ORCHARD else _settings.farm_crown_m
	return not _footprints.contains(p, room)


func _roll(at: Vector2, part: int) -> float:
	var p := Vector2i((at * 10.0).round())
	return FieldParcels.unit_hash(_seed, p.x, p.y, SALT + part)


## The lines of farm `n` as [[line (metres), TreeLines.Kind], ...]; `allowed`: Callable(Vector2
## metres) -> bool, whether a tree may stand there.
func lines_of(n: int, allowed: Callable) -> Array:
	var result: Array = []
	var house := _farms[n]
	var at := place(n)
	var u := _axis(house)
	var v := Vector2(-u.y, u.x)
	var half := _half(house, at, u, v)
	var turn := int(_roll(at, 1) * 4.0)
	var orchard_side := -1
	for k in 4:
		var side := (turn + k) % 4
		var out: Vector2 = [u, v, -u, -v][side]
		var along := Vector2(-out.y, out.x)
		var depth: float = half.x if side % 2 == 0 else half.y
		if orchard_side < 0:
			var rows := _orchard(at + out * depth, out, along, _roll(at, 2), allowed)
			if not rows.is_empty():
				orchard_side = side
				for row in rows:
					result.append([row, TreeLines.Kind.ORCHARD])
				continue
		if _roll(at, 3) < _settings.farm_break_share:
			var middle := at + out * (depth + _settings.farm_yard_m * 1.6)
			var reach := along * _settings.farm_break_m * 0.5
			var kind := TreeLines.Kind.OLD_TREES if _roll(at, 4) < 0.5 else TreeLines.Kind.MIXED
			if _free(middle, allowed):
				result.append([PackedVector2Array([middle - reach, middle + reach]), kind])
				break
	return result


## The rows of an orchard that begins a yard's width from `edge` towards `out`; empty without room.
func _orchard(
	edge: Vector2, out: Vector2, along: Vector2, roll: float, allowed: Callable
) -> Array[PackedVector2Array]:
	var rows: Array[PackedVector2Array] = []
	var size := _settings.farm_orchard_min_m.lerp(_settings.farm_orchard_max_m, roll)
	var first := edge + out * _settings.farm_yard_m
	for i in CHECKS:
		for j in CHECKS:
			var p := (
				first
				+ out * size.y * (float(i) / (CHECKS - 1))
				+ along * size.x * (float(j) / (CHECKS - 1) - 0.5)
			)
			if not _free(p, allowed):
				return rows
	var count := floori(size.y / _settings.farm_row_m) + 1
	for i in count:
		var middle := first + out * _settings.farm_row_m * i
		rows.append(
			PackedVector2Array([middle - along * size.x * 0.5, middle + along * size.x * 0.5])
		)
	return rows


func _free(p: Vector2, allowed: Callable) -> bool:
	return not _footprints.contains(p, ROOM_M) and bool(allowed.call(p))


## The direction of the longest wall.
func _axis(house: int) -> Vector2:
	var ring := _footprints.rings(house)[0]
	var best := Vector2.RIGHT
	var length := 0.0
	for k in ring.size():
		var wall := ring[(k + 1) % ring.size()] - ring[k]
		if wall.length() > length:
			length = wall.length()
			best = wall / length
	return best


## Half the house's extent along `u` and `v`.
func _half(house: int, at: Vector2, u: Vector2, v: Vector2) -> Vector2:
	var half := Vector2.ZERO
	for p in _footprints.rings(house)[0]:
		half = half.max(Vector2(absf((p - at).dot(u)), absf((p - at).dot(v))))
	return half
