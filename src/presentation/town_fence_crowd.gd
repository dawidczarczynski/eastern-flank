class_name TownFenceCrowd
extends RefCounted
## What a line of the town fences (TASK-274f) keeps off beside the ground itself: poles, stations
## and other lines, each with the room it asks for, in small cells so that a sample along the line
## only measures what is near. One plan's own.

const CELL_M := 8.0
## Rooms are told up to this (the longest step along a line).
const MOST_M := TownFenceSpace.STEP_M

## Cell -> Array of [item (a TownFurniture item), room] and [a, b, room].
var _cells := {}


func is_empty() -> bool:
	return _cells.is_empty()


func add_items(items: Array[Dictionary], room: float) -> void:
	for item in items:
		var reach := (item["half"] as Vector2).length() + room + MOST_M
		_note(Rect2(item["position"], Vector2.ZERO).grow(reach), [item, room])


## The legs of `lines` that come near `box`.
func add_lines(lines: Array[TownFences.Line], room: float, box: Rect2) -> void:
	var around := box.grow(room + MOST_M)
	for line in lines:
		if not line.box.intersects(around, true):
			continue
		for k in line.points.size() - 1:
			var a := line.points[k]
			var b := line.points[k + 1]
			var leg := Rect2(a, Vector2.ZERO).expand(b)
			if leg.intersects(around, true):
				# (a long leg: only the cells of the box)
				_note(leg.grow(room + MOST_M).intersection(around), [a, b, room])


func _note(box: Rect2, thing: Array) -> void:
	for key in TownFenceIndex._cells(box, CELL_M):
		if not _cells.has(key):
			_cells[key] = []
		(_cells[key] as Array).append(thing)


## Metres `p` has beyond the room of everything near it, at most MOST_M; negative: too near.
func room(p: Vector2) -> float:
	var out := MOST_M
	for thing: Array in _cells.get(Vector2i((p / CELL_M).floor()), []):
		if thing.size() == 2:
			out = minf(out, TownFurniture.distance_to(thing[0], p) - float(thing[1]))
		else:
			var near := Geometry2D.get_closest_point_to_segment(p, thing[0], thing[1])
			out = minf(out, near.distance_to(p) - float(thing[2]))
	return out
