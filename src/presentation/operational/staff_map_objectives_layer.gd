class_name StaffMapObjectivesLayer
extends Control
## The objectives layer of the staff map (TASK-175b, key M; variant A of
## docs/design/operational_map/objectives_window.html): per hex objective a dashed amber ring (r 19)
## with the holder glyph
## (own rectangle / enemy diamond / neutral circle), a points plate 48 x 16 and, from zoom Z1 up
## (always for the selected one), the name. The viewer's main objective (TASK-177, a connection by
## any route, so no route is drawn): a marker on each of the link's two ends (dark disc, amber
## ring, status dot) and between them the status tag ("SUWAŁKI ↔ KAUNAS ▪ CONNECTED +10",
## "KALININGRAD ↔ BELARUS ▪ 2/5"), its text `ui.alert` while the link hurts NATO (cut / connected).
## Only the viewer's own and neutral objectives are drawn (StaffMapObjectivesModel.rows).
## HUD v4 (docs/design/hud_v4/map_windows.html): amber rings and a dotted road, the words stand on
## the map without a plate.
## Fixed screen size like counters, ignores the mouse (the owner asks `marker_at` on a click) and
## is read-only (rule 3).
##
## The texts and holders are cached from StaffMapObjectivesModel; they are recomputed only by
## `refresh` (an `objective_changed` event), a zoom level change or a new selection
## (`redraw_count`). The camera moving only re-projects the cached rows (`layout`).

const RING_RADIUS := 19.0
const RING_WIDTH := 1.6
const DASH_COUNT := 14  # 5 / 4 px dashes round r 19
const PLATE_SIZE := Vector2(48, 16)
const PLATE_GAP := 4.0
const NAME_SIZE := 11
const POINTS_SIZE := 11
const TAG_SIZE := 11
const END_RADIUS := 19.0
const END_DOT := 5.5
const TAG_LIFT := 12.0
const DISC_ALPHA := 0.7
const PLATE_LINE_ALPHA := 0.6
const GLYPH_HALF := Vector2(7, 5.5)
const V4_RADIUS := 13.0
const V4_WORDS := 11
const V4_WORDS_HEIGHT := 16.0
const V4_BEND := 0.1  # how far the dotted road bows, part of its length
const V4_DOT := 2.0
const V4_DOT_STEP := 6.0
const V4_STEPS := 24
const V4_WORD_SPOTS: Array[float] = [0.5, 0.4, 0.6, 0.3, 0.7]
const PANEL_STRONG := Color("#0a0d0a")

var _palette: StaffMapPalette
var _screen_of_hex: Callable  # (Vector2i hex) -> Vector2 screen point
var _rows: Array[Dictionary] = []
var _selected := -1
var _level := 1
var _enabled := true
var _forced := false
var _redraws := 0
var _word_spot := 0  # HUD v4: which of the places beside the dotted road the words took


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


## HUD v4: picks the place of the main goal's words that keeps clear of the symbols on all plans
## of the whole map (`plans` = Callables hex -> place, obstacles[k] belongs to plans[k]).
func plan(plans: Array[Callable], obstacles: Array) -> void:
	var least := plans.size() + 1
	var best := 0
	for spot in V4_WORD_SPOTS.size() * 2:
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


func _v4() -> bool:
	return _palette != null and _palette.hud_v4


func _ring_radius() -> float:
	return HudSize.px(V4_RADIUS) if _v4() else RING_RADIUS


## The words under a goal in the HUD v4 look: its points, with the name when that is shown.
func _goal_words(row: Dictionary) -> String:
	var points := "+%d" % row["points"]
	return "%s, %s" % [row["label"], points] if name_shown(_rows.find(row)) else points


func _main_rect(row: Dictionary) -> Rect2:
	if not _v4():
		return _tag_rect(_tag_anchor(row), row["tag"])
	var extent := Vector2(
		HudPaint.text_width(row["words"], V4_WORDS, true), HudSize.px(V4_WORDS_HEIGHT)
	)
	var ends := _ends(row)
	if ends.size() < 2:
		return Rect2(_tag_anchor(row), extent)
	# Beside the dotted road near its middle, where no symbol stands.
	var gap := HudSize.px(10.0)
	var t := V4_WORD_SPOTS[floori(_word_spot / 2.0)]
	var at := _road_point(ends[0], ends[ends.size() - 1], t)
	if _word_spot % 2 == 0:
		return Rect2(at - Vector2(extent.x + gap, extent.y), extent)
	return Rect2(at + Vector2(gap, 0.0), extent)


## A point of the dotted road between two ends: it bows up and to the left.
static func _road_point(from: Vector2, to: Vector2, t: float) -> Vector2:
	var side := (to - from).orthogonal()
	if side.y > 0.0:
		side = -side
	return from.lerp(to, t) + side * V4_BEND * 4.0 * t * (1.0 - t)


func _plate_rect(centre: Vector2, row := {}) -> Rect2:
	if _v4():
		var width := HudPaint.text_width(_goal_words(row), V4_WORDS, true)
		var top := centre.y + _ring_radius() + HudSize.px(2.0)
		return Rect2(centre.x - width * 0.5, top, width, HudSize.px(V4_WORDS_HEIGHT))
	return Rect2(
		Vector2(centre.x - PLATE_SIZE.x / 2.0, centre.y + RING_RADIUS + PLATE_GAP), PLATE_SIZE
	)


func _tag_rect(anchor: Vector2, text: String) -> Rect2:
	var width := HudTheme.mono(700).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE).x
	var size := Vector2(width + 14.0, PLATE_SIZE.y)
	return Rect2(Vector2(anchor.x - size.x / 2.0, anchor.y - TAG_LIFT - size.y), size)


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
	if _v4():
		for row in _rows:
			_draw_v4(row)
		return
	for i in _rows.size():
		if _is_main(_rows[i]):
			_draw_link(_rows[i], i == _selected)
		else:
			_draw_marker(_rows[i], i)


func _draw_v4(row: Dictionary) -> void:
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
		_v4_holder(point, row["status"])
	var ink := HudColors.WARN_TEXT if row["yours"] else HudColors.SOFT
	if row.get("alert", false):
		ink = HudColors.RUSSIA
	HudPaint.text(
		self,
		Vector2(rect.position.x, HudPaint.centred_baseline(rect.get_center().y, V4_WORDS, true)),
		words,
		V4_WORDS,
		ink,
		true
	)


## Who holds the goal, by the shapes of the symbols: own rectangle, enemy diamond, nobody a ring.
func _v4_holder(at: Vector2, status: StringName) -> void:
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
	for i in V4_STEPS + 1:
		line.append(_road_point(from, to, float(i) / V4_STEPS))
	var dots := PackedVector2Array()
	var next := _ring_radius()
	var walked := 0.0
	var step := HudSize.px(V4_DOT_STEP)
	var dot := HudSize.px(V4_DOT)
	var stop := _road_length(line) - _ring_radius()
	for i in V4_STEPS:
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


func _draw_marker(row: Dictionary, index: int) -> void:
	var centre := _centre(row)
	var status: StringName = row["status"]
	draw_circle(centre, RING_RADIUS, Color(_palette.map_void, DISC_ALPHA))
	_dashed_ring(centre, _palette.ui_amber)
	_glyph(centre, status)
	var plate := _plate_rect(centre)
	draw_rect(plate, PANEL_STRONG)
	draw_rect(plate, Color(_palette.ui_amber, PLATE_LINE_ALPHA), false, 1.0)
	var colour := _palette.ui_amber if row["yours"] else _palette.ui_muted
	_centred(plate, "+%d" % row["points"], HudTheme.mono(700), POINTS_SIZE, colour)
	if name_shown(index):
		var font := HudTheme.font("IBMPlexSansCondensed-Medium")
		var text: String = row["label"]
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE).x
		var at := Vector2(centre.x - width / 2.0, plate.end.y + 13.0)
		draw_string_outline(
			font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE, 3, _palette.label_halo
		)
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE, _palette.ui_text)


func _dashed_ring(centre: Vector2, colour: Color) -> void:
	var step := TAU / float(DASH_COUNT)
	for k in DASH_COUNT:
		var from := k * step
		draw_arc(centre, RING_RADIUS, from, from + step * 5.0 / 9.0, 6, colour, RING_WIDTH, true)


func _glyph(centre: Vector2, status: StringName) -> void:
	var colour := _status_colour(status)
	if status == StaffMapObjectivesModel.MINE:
		draw_rect(Rect2(centre - GLYPH_HALF, GLYPH_HALF * 2.0), colour)
	elif status == StaffMapObjectivesModel.THEIRS:
		var r := 7.5
		var diamond := PackedVector2Array(
			[
				centre + Vector2(0, -r),
				centre + Vector2(r, 0),
				centre + Vector2(0, r),
				centre + Vector2(-r, 0)
			]
		)
		draw_colored_polygon(diamond, colour)
	else:
		draw_circle(centre, 6.0, colour)


## The main objective: a marker on each end and the status tag between them.
func _draw_link(row: Dictionary, selected: bool) -> void:
	var dot := _status_colour(row["status"])
	for end in _ends(row):
		draw_circle(end, END_RADIUS, Color(_palette.map_void, DISC_ALPHA))
		draw_arc(end, END_RADIUS, 0.0, TAU, 24, _palette.ui_amber, RING_WIDTH, true)
		draw_circle(end, END_DOT, dot)
	var text: String = row["tag"]
	var rect := _tag_rect(_tag_anchor(row), text)
	draw_rect(rect, PANEL_STRONG)
	var edge := _palette.ui_amber if selected else Color(_palette.ui_amber, PLATE_LINE_ALPHA)
	draw_rect(rect, edge, false, 1.0)
	var colour := _palette.ui_alert if row["alert"] else _palette.ui_amber
	_centred(rect, text, HudTheme.mono(700), TAG_SIZE, colour)


func _centred(rect: Rect2, text: String, font: Font, size: int, colour: Color) -> void:
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var baseline := (font.get_ascent(size) - font.get_descent(size)) * 0.5
	var at := Vector2(rect.get_center().x - width / 2.0, rect.get_center().y + baseline)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, colour)
