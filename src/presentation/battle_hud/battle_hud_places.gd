class_name BattleHudPlaces
extends RefCounted
## Where the words of the orders stand on the battle map (TASK-346e): the arc of orders beside the
## unit, the forecast beside the target, the words at the cursor. Nothing may cover the unit or the
## target it belongs to, nothing leaves the free part of the screen and no two of them overlap. All
## in screen pixels; pure.

## How far a box is moved out when every place right beside its point is taken.
const FAR_STEP := 22.0
const FAR_STEPS := 5
## Boxes that share less than this (square pixels) only touch: rounding.
const TOUCH := 1.0
## The arc is moved up or down in steps of this, at most ARC_SHIFT.
const ARC_STEP := 8.0
const ARC_SHIFT := 200.0
## What the less liked side and every tag under the arc cost, in pixels of shift.
const OTHER_SIDE_COST := 30.0
const OVERLAP_COST := 45.0

## Sides of the point a box tries, in this order.
const BESIDE: Array[Vector2] = [
	Vector2.RIGHT, Vector2.LEFT, Vector2(1, -1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)
]
## The forecast card: up and to the left of the target as in the mock-up.
const CARD: Array[Vector2] = [
	Vector2(-1, -1),
	Vector2(1, -1),
	Vector2.LEFT,
	Vector2.RIGHT,
	Vector2(-1, 1),
	Vector2(1, 1),
	Vector2.UP,
	Vector2.DOWN
]


## The box of size `room` beside `at`, outside the half size `half` kept free round it: on the first
## of `sides` that lies in `clear` and hits none of `taken`, farther out when all are taken. An
## empty Rect2 when there is no place at all; with `must` the place that covers least instead.
static func place_box(
	at: Vector2,
	half: Vector2,
	room: Vector2,
	sides: Array[Vector2],
	clear: Rect2,
	taken: Array[Rect2],
	must := false
) -> Rect2:
	var own := Rect2(at - half, half * 2.0)
	var best := Rect2()
	var least := INF
	for far in FAR_STEPS:
		for side in sides:
			var box := Rect2(Vector2.ZERO, room)
			var away := half + room * 0.5 + Vector2.ONE * far * FAR_STEP
			box.position = kept_in(at + side * away - room * 0.5, room, clear)
			var covered := _covered(box, own) * 4.0
			for other in taken:
				covered += _covered(box, other)
			if covered < TOUCH:
				return box
			if covered < least:
				least = covered
				best = box
	return best if must else Rect2()


## The position of a box of size `room` moved into `clear` (its start wins when it is too big).
static func kept_in(position: Vector2, room: Vector2, clear: Rect2) -> Vector2:
	return position.min(clear.end - room).max(clear.position)


## Where the arc of orders of the unit at `unit` goes: {"left": bool, "shift": pixels it is moved
## down}; {} when the unit is not in `clear` or no side has room. `box` = the arc at the left of a
## unit at (0, 0), mirrored for the right; it only moves up and down, so it never covers its unit.
## `hard` must stay free (the panels), `soft` rather should (the tags of units).
static func place_arc(
	unit: Vector2, box: Rect2, clear: Rect2, hard: Array[Rect2], soft: Array[Rect2]
) -> Dictionary:
	if not clear.has_point(unit):
		return {}
	var best := {}
	var least := INF
	for left: bool in [true, false]:
		var from := box.position.x if left else -box.end.x
		var side := Rect2(unit + Vector2(from, box.position.y), box.size)
		if side.position.x < clear.position.x or side.end.x > clear.end.x:
			continue
		for i in range(-roundi(ARC_SHIFT / ARC_STEP), roundi(ARC_SHIFT / ARC_STEP) + 1):
			var shift := i * ARC_STEP
			var moved := Rect2(side.position + Vector2(0.0, shift), side.size)
			var cost := absf(shift) + (0.0 if left else OTHER_SIDE_COST)
			if cost >= least or not clear.encloses(moved) or _hits(moved, hard):
				continue
			for tag in soft:
				cost += OVERLAP_COST if moved.intersects(tag) else 0.0
			if cost < least:
				least = cost
				best = {"left": left, "shift": shift}
	return best


static func _hits(box: Rect2, others: Array[Rect2]) -> bool:
	for other in others:
		if box.intersects(other):
			return true
	return false


static func _covered(box: Rect2, other: Rect2) -> float:
	return box.intersection(other).get_area() if box.intersects(other) else 0.0
