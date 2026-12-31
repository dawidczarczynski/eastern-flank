class_name SegmentCells
extends RefCounted
## Line segments with a half width each (roads, tree rows) in a cell index (TASK-291): "is this
## point on one of them". Pure; filled once, then only read.

const CELL_M := 64.0

## Per segment: the ends (x, y, x, y) and the half width in metres.
var _ends := PackedVector4Array()
var _half := PackedFloat32Array()
## Cell -> PackedInt32Array of segments whose strip touches it.
var _cells := {}
## The margin every query stays within.
var _margin := 0.0


## `margin_m`: the largest `margin` `near` may ask with.
func _init(margin_m := 0.0) -> void:
	_margin = margin_m


## Adds the segments of `line`, `half_width` metres to each side.
func add_line(line: PackedVector2Array, half_width: float) -> void:
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var index := _half.size()
		_ends.append(Vector4(a.x, a.y, b.x, b.y))
		_half.append(half_width)
		var box := Rect2(a, Vector2.ZERO).expand(b).grow(half_width + _margin)
		var lo := Vector2i((box.position / CELL_M).floor())
		var hi := Vector2i((box.end / CELL_M).floor())
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var key := Vector2i(x, y)
				var list: PackedInt32Array = _cells.get(key, PackedInt32Array())
				list.append(index)
				_cells[key] = list


## Whether `p` lies less than its half width + `margin` from a segment.
func near(p: Vector2, margin: float) -> bool:
	var list: Variant = _cells.get(Vector2i((p / CELL_M).floor()))
	if list == null:
		return false
	for i in list as PackedInt32Array:
		var e := _ends[i]
		var q := Geometry2D.get_closest_point_to_segment(p, Vector2(e.x, e.y), Vector2(e.z, e.w))
		if q.distance_to(p) < _half[i] + margin:
			return true
	return false


func is_empty() -> bool:
	return _half.is_empty()
