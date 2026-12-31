class_name StandingGround
extends RefCounted
## What stands on the ground of a battle map at real size (TASK-291, GDD "Placement and
## deployment"): the trunks (TreeTrunks), the water (WaterNetwork, as it is drawn) and the buildings
## (BuildingFootprints). `blocker` answers whether a circle touches one of them. Pure, no
## randomness; TacticalMap.standing keeps one per map. It remembers answers without a lock: one
## thread at a time.

const TREES := &"trees"
const WATER := &"water"
const BUILDINGS := &"buildings"
## Answers remembered at most; then it starts afresh.
const _MEMORY := 60000

var trunks: TreeTrunks
## Null on a map without real water.
var _water: WaterNetwork
var _widest_m := 0.0
var _buildings: BuildingFootprints
var _known := {}


func _init(
	map: TacticalMap, tree_points := PackedVector2Array(), rows: Array[PackedVector2Array] = []
) -> void:
	trunks = TreeTrunks.new(map, tree_points, rows)
	_buildings = BuildingFootprints.new(map.grid().buildings())
	var water := map.grid().water()
	if water != null and water.has_data():
		_water = WaterNetwork.build(water, map.ground_m_at)
		for reach in _water.reaches:
			for width in reach.width:
				_widest_m = maxf(_widest_m, width * 0.5)


## What a circle of `radius` metres at `p` touches: WATER, BUILDINGS, TREES (in this order) or &"".
## The trees of a dense wood stand closer together than any vehicle is long: they count within
## `forest_radius` only.
func blocker(p: Vector2, radius: float, forest_radius: float) -> StringName:
	var key := Vector4(p.x, p.y, radius, forest_radius)
	var known: Variant = _known.get(key)
	if known != null:
		return known
	var result := &""
	if touches_water(p, radius):
		result = WATER
	elif _buildings.contains(p, radius):
		result = BUILDINGS
	elif trunks.touches(p, radius, forest_radius):
		result = TREES
	if _known.size() >= _MEMORY:
		_known.clear()
	_known[key] = result
	return result


func touches_water(p: Vector2, radius: float) -> bool:
	if _water == null:
		return false
	for still: bool in [true, false]:
		if not _water.nearest_body(p, radius, still).is_empty():
			return true
	var box := Rect2(p, Vector2.ZERO).grow(radius + _widest_m)
	var near := _water.segments_in(box)
	for k in range(0, near.size(), 2):
		var reach := _water.reaches[near[k]]
		var i := near[k + 1]
		var a := reach.points[i]
		var b := reach.points[i + 1]
		var t := WaterGeom.project(p, a, b)
		var half := lerpf(reach.width[i], reach.width[i + 1], t) * 0.5
		if a.lerp(b, t).distance_to(p) <= half + radius:
			return true
	return false
