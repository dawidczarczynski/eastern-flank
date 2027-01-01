class_name BattleOrderMarks
extends Control
## What an order would do, drawn on the battle map (TASK-346e, docs/design/hud_v4/
## hud_and_map.html): the track of a move with the parts enemies see in red, the arc of a shot, the
## place where a ray is blocked, the hit chance as a ring round the target, and short words beside
## all of them. The owner (BattleOrdersController) sets world points and calls `lay_out` when they
## or the camera changed; the marks are drawn once then and nothing runs in between.

const TRACK_WIDTH := 2.0
const SEEN_WIDTH := 3.0
const SHADOW := Color("#04182c")
const TARGET_RING := 24.0
const LINE_WIDTH := 1.4
const DASH := Vector2(7, 5)
const CROSS := 6.0
const LINE_HEIGHT := 14.0
## Half size kept free round a unit's place, and round a place on the ground (design px).
const AROUND_UNIT := Vector2(30, 28)
const AROUND_POINT := Vector2(14, 12)

## World points of the planned track, and per point whether an enemy sees it (empty = not known
## yet).
var track := PackedVector3Array()
var seen := PackedByteArray()
## The ways of several units and their shots, thin dashed lines: [{"points" (PackedVector3Array),
## "ink"}].
var lines: Array[Dictionary] = []
## The shot: {"from", "to" (Vector3), "blocked" (Vector3 or null), "hit" (share, -1 = no ring)}; {}
## = none. `from` is null for fire support.
var shot := {}
## Words on the map, the most important first: [{"at" (Vector3), "half" (design px kept free),
## "lines" ([[text, colour, bold]]), "must" (shown even without a free place)}].
var words: Array[Dictionary] = []

var _project: Callable
var _boxes: Array[Rect2] = []


func _init(project := Callable()) -> void:
	name = "OrderMarks"
	_project = project
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	set_anchors_preset(Control.PRESET_FULL_RECT)


func clear() -> void:
	track = PackedVector3Array()
	seen = PackedByteArray()
	lines = []
	shot = {}
	words = []


func is_empty() -> bool:
	return track.is_empty() and lines.is_empty() and shot.is_empty() and words.is_empty()


## Finds a place for every word in `clear_area`, off `taken` and off each other, and draws all.
func lay_out(clear_area: Rect2, taken: Array[Rect2]) -> void:
	_boxes.clear()
	var used := taken.duplicate()
	for word in words:
		var at: Variant = _project.call(word["at"])
		var box := Rect2()
		if at != null and clear_area.has_point(at):
			box = BattleHudPlaces.place_box(
				at,
				(word["half"] as Vector2) * HudSize.factor(),
				_room(word["lines"]),
				BattleHudPlaces.BESIDE,
				clear_area,
				used,
				word["must"]
			)
			if box.has_area():
				used.append(box)
		_boxes.append(box)
	queue_redraw()


## Screen boxes of the words that found a place.
func boxes() -> Array[Rect2]:
	return _boxes.filter(func(box: Rect2) -> bool: return box.has_area())


static func _room(lines: Array) -> Vector2:
	var width := 0.0
	for line: Array in lines:
		width = maxf(width, HudPaint.text_width(line[0], line[3], line[2]))
	return Vector2(width + 2.0, HudSize.px(LINE_HEIGHT) * lines.size())


## A line of `words`.
static func line(text: String, ink: Color, bold := false, font_size := 12) -> Array:
	return [text, ink, bold, font_size]


func _draw() -> void:
	if not _project.is_valid():
		return
	_draw_track()
	_draw_lines()
	if not shot.is_empty():
		_draw_shot()
	for i in mini(_boxes.size(), words.size()):
		if _boxes[i].has_area():
			_draw_words(words[i], _boxes[i])


func _draw_words(word: Dictionary, box: Rect2) -> void:
	var at: Vector2 = _project.call(word["at"])
	var to_left := box.end.x <= at.x
	var x := box.end.x if to_left else box.position.x
	var align := HudPaint.Align.RIGHT if to_left else HudPaint.Align.LEFT
	var step := HudSize.px(LINE_HEIGHT)
	var y := box.position.y + step * 0.5
	for part: Array in word["lines"]:
		var base := HudPaint.centred_baseline(y, part[3], part[2])
		HudPaint.text(self, Vector2(x, base), part[0], part[3], part[1], part[2], align)
		y += step


func _draw_track() -> void:
	var run := PackedVector2Array()
	for point in track:
		var at: Variant = _project.call(point)
		if at == null:
			_stroke(run, SHADOW, 6.0, 0.45)
			_stroke(run, Color.WHITE, TRACK_WIDTH)
			run = PackedVector2Array()
			continue
		run.append(at)
	_stroke(run, SHADOW, 6.0, 0.45)
	_stroke(run, Color.WHITE, TRACK_WIDTH)
	for part in seen_runs(seen):
		var red := PackedVector2Array()
		for i in range(part.x, part.y + 1):
			var at: Variant = _project.call(track[i])
			if at != null:
				red.append(at)
		_stroke(red, HudColors.RUSSIA, SEEN_WIDTH)


func _draw_lines() -> void:
	var dash := DASH * HudSize.factor()
	for data in lines:
		var run := PackedVector2Array()
		for point: Vector3 in data["points"]:
			var at: Variant = _project.call(point)
			if at != null:
				run.append(at)
		var pieces := dashes(run, dash.x, dash.y)
		if pieces.size() > 1:
			draw_multiline(pieces, data["ink"], HudPaint.stroke(LINE_WIDTH), true)


## The dashes of the line `run` as pairs of points: `full` px drawn, `gap` px not.
static func dashes(run: PackedVector2Array, full: float, gap: float) -> PackedVector2Array:
	var pieces := PackedVector2Array()
	var left := full  # of the dash or gap under way
	var drawing := true
	for i in range(1, run.size()):
		var from := run[i - 1]
		var length := from.distance_to(run[i])
		var done := 0.0
		while done < length:
			var step := minf(left, length - done)
			if drawing:
				pieces.append(from.lerp(run[i], done / length))
				pieces.append(from.lerp(run[i], (done + step) / length))
			done += step
			left -= step
			if left <= 0.001:
				drawing = not drawing
				left = full if drawing else gap
	return pieces


## The stretches of seen points as (first, last) indices, at least one piece of the track long.
static func seen_runs(flags: PackedByteArray) -> Array[Vector2i]:
	var runs: Array[Vector2i] = []
	var from := -1
	for i in flags.size() + 1:
		var on := i < flags.size() and flags[i] == 1
		if on and from < 0:
			from = i
		elif not on and from >= 0:
			if i - 1 > from:
				runs.append(Vector2i(from, i - 1))
			elif flags.size() > 1:  # one point: the piece that leads to it
				runs.append(Vector2i(maxi(from - 1, 0), maxi(from, 1)))
			from = -1
	return runs


func _stroke(points: PackedVector2Array, ink: Color, width: float, alpha := 1.0) -> void:
	if points.size() > 1:
		draw_polyline(points, Color(ink, ink.a * alpha), HudPaint.stroke(width), true)


func _draw_shot() -> void:
	var to: Variant = _project.call(shot["to"])
	var from: Variant = null
	if shot["from"] != null:
		from = _project.call(shot["from"])
	var blocked: Variant = null
	if shot["blocked"] != null:
		blocked = _project.call(shot["blocked"])
	var k := HudSize.factor()
	if from != null and blocked != null:
		_stroke(PackedVector2Array([from, blocked]), HudColors.RUSSIA, 2.0)
		if to != null:
			var pale := Color(HudColors.RUSSIA, 0.7)
			draw_dashed_line(blocked, to, pale, HudPaint.stroke(1.5), 5.0 * k, true, true)
	elif from != null and to != null and shot["hit"] >= 0.0:
		BattleTurnNotes.draw_arc_between(self, from, to, HudColors.RUSSIA, k)
	if blocked != null:
		BattleTurnNotes.draw_cross(self, blocked, CROSS * k, Color.WHITE, k)
	if to == null:
		return
	if shot["hit"] >= 0.0:
		_draw_hit_ring(to, shot["hit"])
	else:
		HudPaint.ring(self, to, HudSize.px(TARGET_RING), Color(HudColors.RUSSIA, 0.7), 2.0)


## Hit chance as the filled part of a ring, clockwise from the top.
func _draw_hit_ring(at: Vector2, share: float) -> void:
	var radius := HudSize.px(TARGET_RING)
	draw_arc(at, radius, 0.0, TAU, 64, Color(SHADOW, 0.6), HudPaint.stroke(6.0), true)
	draw_arc(at, radius, 0.0, TAU, 64, Color(HudColors.RUSSIA, 0.45), HudPaint.stroke(3.0), true)
	if share > 0.0:
		var from := -PI * 0.5
		var end := from + TAU * minf(share, 1.0)
		draw_arc(at, radius, from, end, 64, Color.WHITE, HudPaint.stroke(3.0), true)
