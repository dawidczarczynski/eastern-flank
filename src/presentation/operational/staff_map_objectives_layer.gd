class_name StaffMapObjectivesLayer
extends Control
## The objectives layer of the staff map (TASK-175b, key M; look: docs/design/hud_v4/
## map_windows.html): an amber ring round each goal with the shape of its holder in it (own
## rectangle / enemy diamond / nobody a small ring) and its points under it, from zoom Z1 up (always
## for the selected one) with the name. The viewer's main objective (TASK-177, a connection by any
## route) is a dotted road between two rings with its words beside it, red while the link hurts
## NATO. Only the viewer's own and neutral objectives are drawn (StaffMapObjectivesModel.rows); the
## words stand on the map without a plate.
## Fixed screen size like counters, ignores the mouse (the owner asks `marker_at` on a click) and
## is read-only (rule 3).
##
## The texts and holders are cached from StaffMapObjectivesModel; they are recomputed only by
## `refresh` (an `objective_changed` event), a zoom level change or a new selection
## (`redraw_count`). The camera moving only re-projects the cached rows (`layout`).

const RADIUS := 13.0
const WORDS_SIZE := 11
const WORDS_HEIGHT := 16.0
const BEND := 0.1  # how far the dotted road bows, part of its length
const DOT := 2.0
const DOT_STEP := 6.0
const STEPS := 24
const WORD_SPOTS: Array[float] = [0.5, 0.4, 0.6, 0.3, 0.7]

var _palette: StaffMapPalette
var _screen_of_hex: Callable  # (Vector2i hex) -> Vector2 screen point
var _rows: Array[Dictionary] = []
var _selected := -1
var _level := 1
var _enabled := true
var _forced := false
var _redraws := 0
var _word_spot := 0  # which of the places beside the dotted road the words took


func _init() -> void:
	name = "ObjectivesLayer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_apply_visibility()


## `screen_of_hex`: maps a hex to its screen point.
func setup(palette: StaffMapPalette, screen_of_hex: Callable) -> void:
	_palette = palette
	_screen_of_hex = screen_of_hex


## Recomputes the rows for `viewer` from `state` (a call per `objective_changed`, and at build).
func refresh(state: OperationalState, viewer: int) -> void:
	_rows = StaffMapObjectivesModel.rows(state, viewer)
	_invalidate()


## The zoom level 0 … 2: names show from Z1.
func set_level(level: int) -> void:
	if level == _level:
		return
	_level = level
	_invalidate()


## The row selected in the objectives window (-1: none); its name is always shown.
func set_selected(index: int) -> void:
	if index == _selected:
		return
	_selected = index
	_invalidate()


## The player's toggle (key M, Map options).
func set_enabled(value: bool) -> void:
	_enabled = value
	_apply_visibility()


func is_enabled() -> bool:
	return _enabled


## True while the objectives window is open: the layer shows whatever the toggle says.
func set_forced(value: bool) -> void:
	_forced = value
	_apply_visibility()


func is_forced() -> bool:
	return _forced


func is_shown() -> bool:
	return visible


## Picks the place of the main goal's words that keeps clear of the symbols on all plans
## of the whole map (`plans` = Callables hex -> place, obstacles[k] belongs to plans[k]).
func plan(plans: Array[Callable], obstacles: Array) -> void:
	var least := plans.size() + 1
	var best := 0
	for spot in WORD_SPOTS.size() * 2:
		_word_spot = spot
		var touched := 0
		for k in plans.size():
			for rect in rects_on(plans[k])["words"]:
				if (obstacles[k] as Array).any(rect.intersects):
					touched += 1
		if touched < least:
			least = touched
			best = spot
		if least == 0:
			break
	_word_spot = best


## The rects of the goals on a plan: {"marks": `mark_rects`, "tags": `tag_rects`, "words": the main
## goal's}.
func rects_on(plan_of_hex: Callable) -> Dictionary:
	var on_screen := _screen_of_hex
	_screen_of_hex = plan_of_hex
	var words: Array[Rect2] = []
	for row in _rows:
		if _is_main(row) and visible:
			words.append(_main_rect(row))
	var out := {"marks": mark_rects(), "tags": tag_rects(), "words": words}
	_screen_of_hex = on_screen
	return out


## The camera moved: the cached rows are projected again (not counted as a redraw).
func layout() -> void:
	if visible:
		queue_redraw()


## Recomputations of the cached rows so far (tests: nothing redraws without a matching change).
func redraw_count() -> int:
	return _redraws


## Cached model rows (tests).
func rows() -> Array[Dictionary]:
	return _rows


## Whether the name of row `index` is drawn at the current zoom level.
func name_shown(index: int) -> bool:
	return _level >= 1 or index == _selected


## The row whose marker plate (or ring; the main objective: its tag or an end) lies under `screen`,
## -1 for none.
func marker_at(screen: Vector2) -> int:
	if not visible or not _screen_of_hex.is_valid():
		return -1
	for i in _rows.size():
		if _hit_rect(i).has_point(screen):
			return i
		if _is_main(_rows[i]):
			for end in _ends(_rows[i]):
				if end.distance_to(screen) <= _ring_radius():
					return i
	return -1


## Screen rectangle that opens row `index` when clicked.
func hit_rect(index: int) -> Rect2:
	return _hit_rect(index)


## Screen rects of the rings with their plates, and of the tags.
func mark_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if not visible:
		return rects
	for i in _rows.size():
		rects.append(_hit_rect(i))
		if _is_main(_rows[i]):
			for end in _ends(_rows[i]):
				rects.append(Rect2(end, Vector2.ZERO).grow(_ring_radius()))
	return rects


## Screen rects of the plates and tags (no other text stands on them).
func tag_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if not visible:
		return rects
	for row in _rows:
		if _is_main(row):
			rects.append(_main_rect(row))
		else:
			rects.append(_plate_rect(_centre(row), row))
	return rects


func _apply_visibility() -> void:
	var was := visible
	visible = _enabled or _forced
	if visible and not was:
		queue_redraw()


func _invalidate() -> void:
	_redraws += 1
	queue_redraw()


func _is_main(row: Dictionary) -> bool:
	return row["tier"] == StaffMapObjectivesModel.MAIN


func _centre(row: Dictionary) -> Vector2:
	return _screen_of_hex.call(row["hex"])


## Screen points of the main objective's two ends.
func _ends(row: Dictionary) -> Array[Vector2]:
	var points: Array[Vector2] = []
	for hex: Vector2i in row["hexes"]:
		points.append(_screen_of_hex.call(hex))
	return points


## Where the main objective's tag hangs: halfway between the two ends.
func _tag_anchor(row: Dictionary) -> Vector2:
	var ends := _ends(row)
	if ends.is_empty():
		return Vector2.ZERO
	return (ends[0] + ends[ends.size() - 1]) * 0.5


func _hit_rect(index: int) -> Rect2:
	var row := _rows[index]
	if _is_main(row):
		return _main_rect(row)
	var centre := _centre(row)
	var ring := Rect2(centre, Vector2.ZERO).grow(_ring_radius())
	return ring.merge(_plate_rect(centre, row))


func _ring_radius() -> float:
	return HudSize.px(RADIUS)


## The words under a goal: its points, with the name when that is shown.
func _goal_words(row: Dictionary) -> String:
	var points := "+%d" % row["points"]
	return "%s, %s" % [row["label"], points] if name_shown(_rows.find(row)) else points


func _main_rect(row: Dictionary) -> Rect2:
	var extent := Vector2(
		HudPaint.text_width(row["words"], WORDS_SIZE, true), HudSize.px(WORDS_HEIGHT)
	)
	var ends := _ends(row)
	if ends.size() < 2:
		return Rect2(_tag_anchor(row), extent)
	# Beside the dotted road near its middle, where no symbol stands.
	var gap := HudSize.px(10.0)
	var t := WORD_SPOTS[floori(_word_spot / 2.0)]
	var at := _road_point(ends[0], ends[ends.size() - 1], t)
	if _word_spot % 2 == 0:
		return Rect2(at - Vector2(extent.x + gap, extent.y), extent)
	return Rect2(at + Vector2(gap, 0.0), extent)


## A point of the dotted road between two ends: it bows up and to the left.
static func _road_point(from: Vector2, to: Vector2, t: float) -> Vector2:
	var side := (to - from).orthogonal()
	if side.y > 0.0:
		side = -side
	return from.lerp(to, t) + side * BEND * 4.0 * t * (1.0 - t)


func _plate_rect(centre: Vector2, row: Dictionary) -> Rect2:
	var width := HudPaint.text_width(_goal_words(row), WORDS_SIZE, true)
	var top := centre.y + _ring_radius() + HudSize.px(2.0)
	return Rect2(centre.x - width * 0.5, top, width, HudSize.px(WORDS_HEIGHT))


func _status_colour(status: StringName) -> Color:
	match status:
		StaffMapObjectivesModel.MINE:
			return _palette.side_own
		StaffMapObjectivesModel.THEIRS:
			return _palette.side_enemy
	return _palette.ui_muted


func _draw() -> void:
	if _palette == null or not _screen_of_hex.is_valid():
		return
	for row in _rows:
		_draw_goal(row)


func _draw_goal(row: Dictionary) -> void:
	var points: Array[Vector2] = [_centre(row)]
	var words := _goal_words(row)
	var rect := _plate_rect(points[0], row)
	if _is_main(row):
		points = _ends(row)
		words = row["words"]
		rect = _main_rect(row)
		if points.size() >= 2:
			_draw_road(points[0], points[points.size() - 1])
	for point in points:
		draw_circle(point, _ring_radius(), Color(HudColors.INK, 0.35), true, -1.0, true)
		HudPaint.ring(self, point, _ring_radius(), HudColors.WARN, 1.6)
		_draw_holder(point, row["status"])
	var ink := HudColors.WARN_TEXT if row["yours"] else HudColors.SOFT
	if row.get("alert", false):
		ink = HudColors.RUSSIA
	HudPaint.text(
		self,
		Vector2(rect.position.x, HudPaint.centred_baseline(rect.get_center().y, WORDS_SIZE, true)),
		words,
		WORDS_SIZE,
		ink,
		true
	)


## Who holds the goal, by the shapes of the symbols: own rectangle, enemy diamond, nobody a ring.
func _draw_holder(at: Vector2, status: StringName) -> void:
	var k := HudSize.factor()
	if status == StaffMapObjectivesModel.MINE:
		draw_rect(
			Rect2(at, Vector2.ZERO).grow_individual(4.5 * k, 3 * k, 4.5 * k, 3 * k),
			_status_colour(status)
		)
	elif status == StaffMapObjectivesModel.THEIRS:
		var r := 5.0 * k
		draw_colored_polygon(
			PackedVector2Array(
				[at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)]
			),
			_status_colour(status)
		)
	else:
		HudPaint.ring(self, at, 3.5 * k, HudColors.SOFT, 1.2)


func _draw_road(from: Vector2, to: Vector2) -> void:
	var line := PackedVector2Array()
	for i in STEPS + 1:
		line.append(_road_point(from, to, float(i) / STEPS))
	var dots := PackedVector2Array()
	var next := _ring_radius()
	var walked := 0.0
	var step := HudSize.px(DOT_STEP)
	var dot := HudSize.px(DOT)
	var stop := _road_length(line) - _ring_radius()
	for i in STEPS:
		var length := line[i].distance_to(line[i + 1])
		var along := line[i].direction_to(line[i + 1])
		while next < walked + length and next < stop:
			var at := line[i] + along * (next - walked)
			dots.append(at)
			dots.append(at + along * dot)
			next += step
		walked += length
	if not dots.is_empty():
		draw_multiline(dots, HudColors.WARN, HudSize.px(1.6))


static func _road_length(line: PackedVector2Array) -> float:
	var length := 0.0
	for i in line.size() - 1:
		length += line[i].distance_to(line[i + 1])
	return length
