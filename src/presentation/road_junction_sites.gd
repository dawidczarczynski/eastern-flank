class_name RoadJunctionSites
extends RefCounted
## Which junctions of the real roads get a roundabout or traffic lights (TASK-218b): the
## junction rows of data/visuals/road_furniture_rules.tres applied to the nodes where roads meet
## (shared polyline vertices, as RoadFurniturePlanner finds them). Only sites come from the CPU
## (a few per chunk); RoadJunctionMesh builds their parts. Pure, deterministic and thread-safe.
##
## Input as RoadFurniturePlanner: `runs` {line, class, half_m, verge_m, bridge} in metres (grid
## frame), `world` with optional built_up(Vector2) -> bool, building(Vector2) -> bool and
## water(Vector2) -> bool. A site is {type, row (index into rules.junction_rows), position
## (Vector2, metres), key (Vector2i), best (best class), arms: [{dir: Vector2 (unit, away from the
## node), class, half_m, verge_m}] sorted by angle}. A site belongs to the rectangle its position
## lies in, so chunks plan alone and give the same sites in any order.

## Cell of the index of road boxes, metres.
const RUN_CELL_M := 256.0
## The arm's direction is read this far (metres) along the road from the node.
const ARM_PROBE_M := 8.0
## Sample points of the building / water test around a site's outer circle.
const RING_SAMPLES := 16
## Radii (share of the cleared circle) of the sample rings.
const RING_SHARES: Array[float] = [0.35, 0.65, 1.0]
## Slack added to the neighbourhood a plan gathers (metres).
const REACH_SLACK_M := 20.0

var _rules: RoadFurnitureRules
var _runs: Array[Dictionary]
var _boxes: Array[Rect2] = []
## Run id -> ScatterPolyline.packed of its line (made when an arm is read). Chunk plans run on
## several WorkerThreadPool threads at once, so the cache is guarded by `_packed_lock`.
var _packed := {}
var _packed_lock := Mutex.new()
## Coarse cell -> PackedInt32Array of the roads of every class / of the roads that can be a link.
var _cells := {}
var _link_cells := {}
var _built_up: Callable
var _building: Callable
var _water: Callable
var _seed := 0
var _reach := 0.0
var _max_class := 0
## The widest carriageway + verge of any road, metres.
var _widest_m := 0.0


func _init(
	rules: RoadFurnitureRules, runs: Array[Dictionary], world := {}, seed_value := 0
) -> void:
	_rules = rules
	_runs = runs
	_seed = seed_value
	_built_up = world.get("built_up", Callable())
	_building = world.get("building", Callable())
	_water = world.get("water", Callable())
	for row in rules.junction_rows:
		_max_class = maxi(_max_class, row.max_class)
		_reach = maxf(
			_reach, row.min_spacing_m + _outer_m(row) + row.signal_distance_m + REACH_SLACK_M
		)
	_reach = maxf(_reach, rules.settlement_radius_m)
	for id in runs.size():
		var line: PackedVector2Array = runs[id]["line"]
		var box := Rect2(line[0], Vector2.ZERO) if line.size() > 0 else Rect2()
		for p in line:
			box = box.expand(p)
		_boxes.append(box)
		var klass: int = runs[id]["class"]
		_widest_m = maxf(_widest_m, float(runs[id]["half_m"]) + float(runs[id]["verge_m"]))
		if klass > 0:
			for cell in RoadFurniturePlanner._cells_of(box):
				_add(_cells, cell, id)
				if klass <= _max_class:
					_add(_link_cells, cell, id)


static func _add(index: Dictionary, cell: Vector2i, id: int) -> void:
	var members: PackedInt32Array = index.get(cell, PackedInt32Array())
	members.append(id)
	index[cell] = members


## The roads of `index` whose box touches `area`, ascending.
func _roads_in(index: Dictionary, area: Rect2) -> PackedInt32Array:
	var ids := PackedInt32Array()
	var seen := {}
	for cell in RoadFurniturePlanner._cells_of(area):
		for id: int in index.get(cell, PackedInt32Array()):
			if not seen.has(id) and _boxes[id].intersects(area, true):
				seen[id] = true
				ids.append(id)
	ids.sort()
	return ids


func _packed_of(id: int) -> PackedVector4Array:
	_packed_lock.lock()
	var packed: PackedVector4Array = _packed.get(id, PackedVector4Array())
	_packed_lock.unlock()
	if not packed.is_empty():
		return packed
	packed = ScatterPolyline.packed(_runs[id]["line"])
	_packed_lock.lock()
	_packed[id] = packed
	_packed_lock.unlock()
	return packed


## Radius of the cleared circle of a row (island + ring), metres.
static func _outer_m(row: JunctionRule) -> float:
	return row.island_radius_m + row.ring_width_m


## Whether the rules ask for any junction (no rows: no layer).
func has_rows() -> bool:
	return not _rules.junction_rows.is_empty()


## The sites whose position lies in `rect`.
func plan_rect(rect: Rect2) -> Array:
	var result: Array = []
	if _rules.junction_rows.is_empty():
		return result
	var area := rect.grow(_reach)
	var ids := _roads_in(_link_cells, area)
	var nodes := _nodes(ids, area)
	var sites: Array = []
	var keys := nodes.keys()
	keys.sort()
	for key: Vector2i in keys:
		var site := _site(key, nodes[key])
		if not site.is_empty():
			sites.append(site)
	for site: Dictionary in sites:
		if rect.has_point(site["position"]) and not _crowded(site, sites):
			result.append(site)
	return result


## Key (position in decimetres) -> arms [{run, s, v}] of the vertices shared by roads.
func _nodes(ids: PackedInt32Array, area: Rect2) -> Dictionary:
	var nodes := {}
	for id in ids:
		var line: PackedVector2Array = _runs[id]["line"]
		for v in line.size():
			var p := line[v]
			if not area.has_point(p):
				continue
			var key := Vector2i(roundi(p.x * 10.0), roundi(p.y * 10.0))
			if not nodes.has(key):
				nodes[key] = []
			(nodes[key] as Array).append({"run": id, "v": v})
	return nodes


func _site(key: Vector2i, vertices: Array) -> Dictionary:
	var position := Vector2(key) * 0.1
	var arms: Array[Dictionary] = []
	var best := 99
	for entry: Dictionary in vertices:
		var id: int = entry["run"]
		var run := _runs[id]
		var klass: int = run["class"]
		if klass > _max_class:
			continue
		if run["bridge"]:
			return {}
		for forward in [false, true]:
			var arm := _arm(id, entry["v"], forward, position)
			if not arm.is_empty():
				arms.append(arm)
				best = mini(best, klass)
	var row_index := _row_for(arms, best)
	if row_index < 0:
		return {}
	var row := _rules.junction_rows[row_index]
	if row.settlement_only and not _settlement(position):
		return {}
	if not _free_ground(position, _outer_m(row), row):
		return {}
	arms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _angle(a) < _angle(b))
	return {
		"type": row.type,
		"row": row_index,
		"position": position,
		"key": key,
		"best": best,
		"arms": arms,
	}


static func _angle(arm: Dictionary) -> float:
	return (arm["dir"] as Vector2).angle()


## The arm of road `id` at vertex `v` towards its end (`forward`) or its start; {} when the road
## ends there.
func _arm(id: int, v: int, forward: bool, node: Vector2) -> Dictionary:
	var packed := _packed_of(id)
	var length := packed[packed.size() - 1].z
	var s := packed[v].z
	if (forward and s >= length - 0.01) or (not forward and s <= 0.01):
		return {}
	var at := ScatterPolyline.point_at(
		packed, clampf(s + (ARM_PROBE_M if forward else -ARM_PROBE_M), 0.0, length)
	)
	var dir := Vector2(at.x, at.y) - node
	if dir.length() < 0.5:
		return {}
	var run := _runs[id]
	return {
		"dir": dir.normalized(),
		"class": run["class"],
		"half_m": RoadFurniturePlanner.half_at(run, s),
		"verge_m": run["verge_m"],
		"run": id,
	}


## The index of the first junction row the node's arms satisfy, or -1.
func _row_for(arms: Array[Dictionary], best: int) -> int:
	for i in _rules.junction_rows.size():
		var row := _rules.junction_rows[i]
		if (
			arms.size() >= row.min_links
			and best >= row.best_class_min
			and best <= row.best_class_max
		):
			return i
	return -1


func _settlement(p: Vector2) -> bool:
	if not _built_up.is_valid():
		return false
	if _built_up.call(p):
		return true
	var r := _rules.settlement_radius_m
	for offset in [Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		if _built_up.call(p + offset):
			return true
	return false


## No water or building in the cleared circle, no other road across it.
func _free_ground(position: Vector2, outer: float, row: JunctionRule) -> bool:
	var points: Array[Vector2] = [position]
	for i in RING_SAMPLES:
		var a := TAU * float(i) / RING_SAMPLES
		for share in RING_SHARES:
			points.append(position + Vector2(cos(a), sin(a)) * outer * share)
	for p in points:
		if _water.is_valid() and _water.call(p):
			return false
		if _building.is_valid() and _building.call(p):
			return false
	var near := Rect2(position, Vector2.ZERO).grow(outer + _widest_m + row.clearance_m)
	for id in _roads_in(_cells, near):
		if _touches(_runs[id]["line"], position):
			continue
		var reach := (
			outer + float(_runs[id]["half_m"]) + float(_runs[id]["verge_m"]) + row.clearance_m
		)
		if _distance_to(_runs[id]["line"], position) < reach:
			return false
	return true


## Whether the line has a vertex at `p` (the road is an arm of the node, whatever its class).
static func _touches(line: PackedVector2Array, p: Vector2) -> bool:
	for v in line:
		if absf(v.x - p.x) < 0.2 and absf(v.y - p.y) < 0.2:
			return true
	return false


static func _distance_to(line: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	for i in line.size() - 1:
		best = minf(
			best, (Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1]) - p).length()
		)
	return best


## Another qualifying site within the spacing wins when it sorts before this one.
func _crowded(site: Dictionary, sites: Array) -> bool:
	var row := _rules.junction_rows[site["row"]]
	var key: Vector2i = site["key"]
	for other: Dictionary in sites:
		var other_key: Vector2i = other["key"]
		if other_key == key:
			continue
		var spacing := maxf(row.min_spacing_m, _rules.junction_rows[other["row"]].min_spacing_m)
		if (
			(other["position"] as Vector2).distance_to(site["position"]) < spacing
			and (other_key.x < key.x or (other_key.x == key.x and other_key.y < key.y))
		):
			return true
	return false
