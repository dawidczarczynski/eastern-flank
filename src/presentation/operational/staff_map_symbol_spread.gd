class_name StaffMapSymbolSpread
extends RefCounted
## Where the symbols of the staff map stand over their points (HUD v4, TASK-346g): a symbol sits on
## a stem above its place; when several places are close together the later ones lean aside on
## longer stems, so every symbol can be seen and clicked. Pure maths, screen pixels, y down.

const CELL := Vector2(34, 38)  # room of one symbol with its dots, design pixels
const LIFT := 29.0  # stem: place to the middle of the frame
const COLUMNS := 4
const ROWS := 5
const BADGE_CELL := Vector2(30, 34)  # room of one installation badge with its dots
const BADGE_MIDDLE := Vector2(0, 4)  # middle of that room from the middle of the badge
const TITLE_GAP := 17.0
const TITLE_HEIGHT := 14.0

static var _steps: Array[Vector2] = []
static var _badge_steps: Array[Vector2] = []


## Offset of each symbol's frame centre from its point; `blocked` = other marks to keep clear of.
## In the order of `points`.
static func heads(
	points: PackedVector2Array, factor: float, blocked: Array[Rect2] = []
) -> PackedVector2Array:
	var cell := CELL * factor
	var out := PackedVector2Array()
	var placed := PackedVector2Array()
	for point in points:
		var best := Vector2(0.0, -LIFT * factor)
		for step in _candidates():
			var head := Vector2(step.x * cell.x, -LIFT * factor + step.y * cell.y)
			if (
				_is_free(point + head, placed, cell)
				and _touches_none(Rect2(point + head - cell * 0.5, cell), blocked, -1)
			):
				best = head
				break
		out.append(best)
		placed.append(point + best)
	return out


## Offset of each installation badge from its place: on it, or beside it when a mark in `blocked` or
## an earlier badge is there.
static func badges(
	points: PackedVector2Array, factor: float, blocked: Array[Rect2] = []
) -> PackedVector2Array:
	var cell := BADGE_CELL * factor
	var out := PackedVector2Array()
	var taken: Array[Rect2] = blocked.duplicate()
	for point in points:
		var best := Vector2.ZERO
		for step in _badge_candidates():
			var rect := badge_rect(point + step * cell, factor)
			if _touches_none(rect.grow(-0.5), taken, -1):
				best = step * cell
				break
		out.append(best)
		taken.append(badge_rect(point + best, factor))
	return out


## The room of a badge whose middle is at `centre`.
static func badge_rect(centre: Vector2, factor: float) -> Rect2:
	return Rect2(centre + (BADGE_MIDDLE - BADGE_CELL * 0.5) * factor, BADGE_CELL * factor)


## Half cells around the place, the nearest first.
static func _badge_candidates() -> Array[Vector2]:
	if _badge_steps.is_empty():
		for y in range(-6, 7):
			for x in range(-6, 7):
				_badge_steps.append(Vector2(x, y) * 0.5)
		_badge_steps.sort_custom(_nearer)
	return _badge_steps


## Side of each symbol's name: 1 right, -1 left, 0 = no room (shown only when hovered or selected).
static func title_sides(
	points: PackedVector2Array,
	head_offsets: PackedVector2Array,
	widths: PackedFloat32Array,
	k: float,
	blocked: Array[Rect2] = []
) -> PackedInt32Array:
	var taken: Array[Rect2] = []
	var cell := CELL * k
	for i in points.size():
		taken.append(Rect2(points[i] + head_offsets[i] - cell * 0.5, cell))
	taken.append_array(blocked)
	var out := PackedInt32Array()
	for i in points.size():
		var side := 0
		for wanted: int in [1, -1]:
			var rect := title_rect(head_offsets[i], widths[i], wanted, k)
			rect.position += points[i]
			if _touches_none(rect, taken, i):
				side = wanted
				taken.append(rect)
				break
		out.append(side)
	return out


## Where a name of `width` stands beside the frame, relative to the symbol's point.
static func title_rect(head: Vector2, width: float, side: int, k: float) -> Rect2:
	var gap := TITLE_GAP * k
	var x := gap if side >= 0 else -gap - width
	return Rect2(head + Vector2(x, -TITLE_HEIGHT * 0.5 * k), Vector2(width, TITLE_HEIGHT * k))


## Steps in cells, the nearest first: straight up, aside, higher.
static func _candidates() -> Array[Vector2]:
	if _steps.is_empty():
		for y in range(0, ROWS + 1):
			for x in range(-COLUMNS, COLUMNS + 1):
				_steps.append(Vector2(x, -y))
				if y > 0:
					_steps.append(Vector2(x + 0.5, -y + 0.5))
		_steps.sort_custom(_nearer)
	return _steps


## Sideways costs a little more than up; the last keys make the order the same every time.
static func _nearer(a: Vector2, b: Vector2) -> bool:
	var da := a.length()
	var db := b.length()
	if not is_equal_approx(da, db):
		return da < db
	return a.x > b.x if not is_equal_approx(a.x, b.x) else a.y > b.y


static func _is_free(at: Vector2, placed: PackedVector2Array, cell: Vector2) -> bool:
	for other in placed:
		var gap := (other - at).abs()
		if gap.x < cell.x - 0.5 and gap.y < cell.y - 0.5:
			return false
	return true


static func _touches_none(rect: Rect2, taken: Array[Rect2], own: int) -> bool:
	for i in taken.size():
		if i != own and taken[i].intersects(rect):
			return false
	return true
