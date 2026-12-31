class_name BattleMinimapFrame
extends RefCounted
## Which part of the map the corner minimap shows (TASK-346d): the units and the goals with some
## room around them. Pure; rectangles are in the units of the points given.

## A frame that still shows everything is kept until it is this many times too large.
const LOOSE := 1.6


## The rectangle of `aspect` (width / height) around `points` with `pad` on every side, at least
## `smallest` wide, inside `bounds`; without points the whole map.
static func around(
	points: PackedVector2Array, bounds: Rect2, aspect: float, pad: float, smallest: float
) -> Rect2:
	var box := bounds
	if not points.is_empty():
		box = Rect2(points[0], Vector2.ZERO)
		for point in points:
			box = box.expand(point)
		box = box.grow(pad)
	var width := maxf(maxf(box.size.x, box.size.y * aspect), smallest)
	var size := Vector2(width, width / aspect)
	var whole := maxf(bounds.size.x, bounds.size.y * aspect)
	if size.x > whole:
		size = Vector2(whole, whole / aspect)
	return Rect2(
		Vector2(
			_start(box.get_center().x, size.x, bounds.position.x, bounds.end.x),
			_start(box.get_center().y, size.y, bounds.position.y, bounds.end.y)
		),
		size
	)


## `current` while it still fits, so the picture does not jump at every move; else `wanted`.
static func follow(current: Rect2, wanted: Rect2, points: PackedVector2Array, pad: float) -> Rect2:
	if current.size.x <= 0.0 or current.size.x > wanted.size.x * LOOSE:
		return wanted
	var inside := current.grow(-pad * 0.4)
	for point in points:
		if not inside.has_point(point):
			return wanted
	return current


static func _start(centre: float, size: float, low: float, high: float) -> float:
	if size >= high - low:
		return (low + high - size) * 0.5
	return clampf(centre - size * 0.5, low, high - size)
