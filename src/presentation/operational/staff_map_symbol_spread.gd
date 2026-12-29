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
const STEM_MARGIN := 5.0  # a stem may graze a mark this deep, px
const TITLE_GAP := 17.0
const TITLE_HEIGHT := 14.0

static var _steps: Array[Vector2] = []
static var _badge_steps: Array[Vector2] = []


## Offset of each symbol's frame centre from its point; `blocked` = other marks to keep clear of.
## In the order of `points`.
static func heads(
	points: PackedVector2Array, factor: float, blocked: Array[Rect2] = []
) -> PackedVector2Array:
	return steady_heads([points], factor, [blocked])


## The same for several `plans` of the same points (the distances between them grow and shrink with
## the perspective; blocked[k] belongs to plans[k]): one offset per symbol that keeps it clear on
## all of them, or on as many as possible.
static func steady_heads(
	plans: Array[PackedVector2Array], factor: float, blocked: Array
) -> PackedVector2Array:
	var cell := CELL * factor
	var steps: Array[Vector2] = []
	for step in _candidates():
		steps.append(Vector2(step.x * cell.x, -LIFT * factor + step.y * cell.y))
	return _steady(plans, steps, Rect2(cell * -0.5, cell).grow(-0.25), blocked, true)


## Offset of each installation badge from its place: on it, or beside it when a mark in `blocked` or
## an earlier badge is there.
static func badges(
	points: PackedVector2Array, factor: float, blocked: Array[Rect2] = []
) -> PackedVector2Array:
	return steady_badges([points], factor, [blocked])


## `badges` for several plans, like `steady_heads`.
static func steady_badges(
	plans: Array[PackedVector2Array], factor: float, blocked: Array
) -> PackedVector2Array:
	var steps: Array[Vector2] = []
	for step in _badge_candidates():
		steps.append(step * BADGE_CELL * factor)
	return _steady(plans, steps, badge_rect(Vector2.ZERO, factor).grow(-0.5), blocked)


## For each point the first of `steps` at which `room` (around the stepped point) touches nothing on
## any plan, else the one that does on the fewest. With `has_stem` the line from the point to the
## room crosses no mark in `blocked` either.
static func _steady(
	plans: Array[PackedVector2Array],
	steps: Array[Vector2],
	room: Rect2,
	blocked: Array,
	has_stem := false
) -> PackedVector2Array:
	var taken: Array = []
	for k in plans.size():
		taken.append((blocked[k] as Array).duplicate())
	var out := PackedVector2Array()
	for i in plans[0].size():
		var best := steps[0]
		var least := plans.size() + 1
		for step in steps:
			var touched := 0
			for k in plans.size():
				var at := plans[k][i]
				if (
					not _touches_none(_at(room, at + step), taken[k], -1)
					or (has_stem and _stem_crosses(at, step, blocked[k]))
				):
					touched += 1
					if touched >= least:
						break
			if touched < least:
				least = touched
				best = step
				if touched == 0:
					break
		out.append(best)
		for k in plans.size():
			taken[k].append(_at(room, plans[k][i] + best))
	return out


## True when the stem from `at` runs over a mark that does not lie on `at` itself.
static func _stem_crosses(at: Vector2, step: Vector2, marks: Array) -> bool:
	for mark: Rect2 in marks:
		var core := mark.grow(-STEM_MARGIN)
		if core.has_point(at):
			continue
		for share: float in [0.3, 0.5, 0.7]:
			if core.has_point(at + step * share):
				return true
	return false


static func _at(room: Rect2, place: Vector2) -> Rect2:
	return Rect2(room.position + place, room.size)


## One step of a glide from `at` to `goal`, `share` of the way; the last half pixel at once.
static func nearer(at: Vector2, goal: Vector2, share: float) -> Vector2:
	return goal if at.distance_to(goal) < 0.5 else at.lerp(goal, share)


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
	return steady_title_sides([points], head_offsets, widths, k, [blocked])


## `title_sides` for several plans, like `steady_heads`: a side with room on all of them.
static func steady_title_sides(
	plans: Array[PackedVector2Array],
	head_offsets: PackedVector2Array,
	widths: PackedFloat32Array,
	factor: float,
	blocked: Array
) -> PackedInt32Array:
	var taken: Array = []
	var cell := CELL * factor
	for k in plans.size():
		var rects: Array[Rect2] = []
		for i in head_offsets.size():
			rects.append(Rect2(plans[k][i] + head_offsets[i] - cell * 0.5, cell))
		rects.append_array(blocked[k])
		taken.append(rects)
	var out := PackedInt32Array()
	for i in head_offsets.size():
		var side := 0
		for wanted: int in [1, -1]:
			var title := title_rect(head_offsets[i], widths[i], wanted, factor)
			var has_room := true
			for k in plans.size():
				has_room = has_room and _touches_none(_at(title, plans[k][i]), taken[k], i)
			if has_room:
				side = wanted
				for k in plans.size():
					taken[k].append(_at(title, plans[k][i]))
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


static func _touches_none(rect: Rect2, taken: Array, own: int) -> bool:
	if own < 0:
		return not taken.any(rect.intersects)
	for i in taken.size():
		if i != own and (taken[i] as Rect2).intersects(rect):
			return false
	return true
