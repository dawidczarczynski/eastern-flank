class_name ShoreKeepOff
extends RefCounted
## Where nothing of a river's shore may stand with the battle look (TASK-331): the ways over the
## water – roads and paths, railways – and the discs of the data's bridges and fords. Read by the
## reeds (ShoreField.add_rivers) and the stones (ShoreProps) of the rivers. Metres, the frame of the
## water network; read-only once made, so worker threads share it.

const CELL_M := 50.0
## Half width of a railway's bed.
const RAIL_HALF_M := 3.0
## Least radius of a crossing's disc.
const CROSSING_LEAST_M := 6.0

static var _lock := Mutex.new()
static var _shared: ShoreKeepOff
static var _shared_for := 0

## Per segment: its ends and half width. A crossing is a segment without length.
var _from := PackedVector2Array()
var _to := PackedVector2Array()
var _half := PackedFloat32Array()
## Vector2i cell -> PackedInt32Array of segments whose box, grown by its half width, touches it.
var _cells: Dictionary[Vector2i, PackedInt32Array] = {}


## The one of a battle's water `net`, made by the first of the two worker jobs that ask for it.
static func shared(roads: RoadGeometry, rails: RailGeometry, net: WaterNetwork) -> ShoreKeepOff:
	_lock.lock()
	if _shared == null or _shared_for != net.get_instance_id():
		_shared = make(roads, rails, net)
		_shared_for = net.get_instance_id()
	var out := _shared
	_lock.unlock()
	return out


## Any of the three may be null.
static func make(roads: RoadGeometry, rails: RailGeometry, net: WaterNetwork) -> ShoreKeepOff:
	var out := ShoreKeepOff.new()
	if roads != null and roads.has_data():
		var styles := RoadStyles.load_default()
		var first := 0
		for run in roads.run_sizes.size():
			var half := roads.run_width_m(run, styles) * 0.5
			for k in range(first + 1, first + roads.run_sizes[run]):
				out.add(roads.run_points[k - 1], roads.run_points[k], half)
			first += roads.run_sizes[run]
	if rails != null and rails.has_data():
		var first := 0
		for size in rails.run_sizes:
			for k in range(first + 1, first + size):
				out.add(rails.run_points[k - 1], rails.run_points[k], RAIL_HALF_M)
			first += size
	if net != null:
		for crossing in net.crossings:
			var radius := maxf(crossing.length_m * 0.5, CROSSING_LEAST_M)
			out.add(crossing.position, crossing.position, radius)
	return out


func add(a: Vector2, b: Vector2, half: float) -> void:
	var index := _from.size()
	_from.append(a)
	_to.append(b)
	_half.append(half)
	var grow := Vector2(half, half)
	var lo := Vector2i(((a.min(b) - grow) / CELL_M).floor())
	var hi := Vector2i(((a.max(b) + grow) / CELL_M).floor())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			var key := Vector2i(x, y)
			var list: PackedInt32Array = _cells.get(key, PackedInt32Array())
			list.append(index)
			_cells[key] = list


## Whether `p` is on a way or a crossing, or nearer than `margin` to its edge.
func blocked(p: Vector2, margin: float) -> bool:
	var grow := Vector2(margin, margin)
	var lo := Vector2i(((p - grow) / CELL_M).floor())
	var hi := Vector2i(((p + grow) / CELL_M).floor())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for s: int in _cells.get(Vector2i(x, y), PackedInt32Array()):
				var near := Geometry2D.get_closest_point_to_segment(p, _from[s], _to[s])
				if near.distance_to(p) < _half[s] + margin:
					return true
	return false
