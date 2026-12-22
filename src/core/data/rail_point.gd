class_name RailPoint
extends RefCounted
## A railway point of a map (TASK-219a): a station, a halt or a level crossing. `position` is in
## metres, x east and y (= world z) south of the centre of the map's tile (0, 0); the importer keeps
## only points within 100 m of an imported railway.

enum Kind { STATION = 1, HALT = 2, LEVEL_CROSSING = 3 }

var kind: int = Kind.STATION
var display_name: String = ""
var position := Vector2.ZERO


static func make(p_kind: int, p_name: String, p_position: Vector2) -> RailPoint:
	var point := RailPoint.new()
	point.kind = p_kind
	point.display_name = p_name
	point.position = p_position
	return point


## Points from the parallel arrays of an ImportedMap / TacticalChunk; empty when the arrays
## disagree in length.
static func from_arrays(
	kinds: PackedInt32Array, names: PackedStringArray, positions: PackedVector2Array
) -> Array[RailPoint]:
	var out: Array[RailPoint] = []
	if kinds.size() != names.size() or kinds.size() != positions.size():
		return out
	for i in kinds.size():
		out.append(make(kinds[i], names[i], positions[i]))
	return out
