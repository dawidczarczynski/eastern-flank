# gdlint: disable=max-public-methods
class_name StaffMapRouteMarks
extends Control
## Screen-space marks of the routes (TASK-092c, look: docs/design/hud_v4/hud_and_map.html): clock
## times on the line, the mark at its end (ring, defence arc, spear and brackets), the signs of
## border incidents (TASK-116), a cross for an unreachable or closed hex and words beside them.
## Holds 3D anchor points on the relief and projects them through `project` (Vector3 -> Vector2
## screen); StaffMap calls refresh() only when the preview or the camera changed, so an idle frame
## costs nothing.

const TARGET_RADIUS := 7.0
const CROSS_HALF := 8.0
## Defence arc: radius (px) and half span (rad).
const ARC_RADIUS := 15.0
const ARC_SPAN := 1.1
const BRACKET_HALF := 17.0  # the four corner brackets round the attacked symbol (TASK-153)
const BRACKET_LEG := 7.0
const BRACKET_WIDTH := 2.4
const SPEAR_GAP := 21.0  # the spear tip stands this far before the target centre
## Border incident signs: gate bar half length / width, casus belli triangle.
const GATE_HALF := 11.0
const GATE_WIDTH := 4.0
const CB_SIZE := Vector2(26, 23)
const NOTE_GAP := 8.0
## Closed country: size of the cross.
const CLOSED_CROSS := 11.0
const TIME_SIZE := 11
const TIME_RING := 4.0
const TIME_FILL := Color("#0a2a4a")

var colour := Color.WHITE
## Screen rects (the symbols) no clock time is written over.
var avoid: Array[Rect2] = []

var _project := Callable()
## One entry per route: {start, target, before (the point before the target): Vector3, label,
## colour: Color, style: StaffMapRoute.style(), warnings: Array of border incidents (TASK-116),
## extras: {times, conflict}}. The planning preview is a single entry.
var _routes: Array[Dictionary] = []
var _unreachable := Vector3.ZERO
var _kind := 0  # 0 nothing, 1 routes, 2 unreachable, 3 closed country
var _label := ""
var _closed := {}  # {at, corners, title, reason} of the kind-3 closed-country mark


func _init() -> void:
	name = "RouteMarks"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	hide()


func set_projector(project: Callable) -> void:
	_project = project


## Shows the planning preview: `target` = destination, `label` = what is written at it, `before` =
## the point before it, `style` = StaffMapRoute.style(posture, false), `extras` = {times: Array of
## {at, text, kind}, conflict: {at, text}} of the aimed order. An entry may also carry `start` (the
## formation's point): an order shorter than a stub on screen is drawn as a stub.
func show_route(
	target: Vector3,
	label: String,
	before: Vector3,
	style: Dictionary,
	warnings: Array[Dictionary] = [],
	extras := {}
) -> void:
	_label = label
	show_routes(
		[
			{
				"target": target,
				"before": before,
				"label": label,
				"colour": colour,
				"style": style,
				"warnings": warnings,
				"extras": extras,
			}
		]
	)


## Shows many routes at once (the issued orders); see `_routes` for an entry.
func show_routes(entries: Array[Dictionary]) -> void:
	_routes = entries
	_unreachable = Vector3.ZERO
	_kind = 1 if not entries.is_empty() else 0
	visible = _kind != 0
	queue_redraw()


## Shows the red cross and the reason on an unreachable hex.
func show_unreachable(at: Vector3, label: String) -> void:
	_routes = []
	_unreachable = at
	_label = label
	_kind = 2
	show()
	queue_redraw()


## Shows the closed-country mark on the hovered hex: `corners` = the hex outline (6 points on the
## relief), `title` "Russia: closed" and the `reason` line.
func show_closed(at: Vector3, corners: PackedVector3Array, title: String, reason: String) -> void:
	_routes = []
	_closed = {"at": at, "corners": corners, "title": title, "reason": reason}
	_label = title
	_kind = 3
	show()
	queue_redraw()


func is_closed_country() -> bool:
	return _kind == 3


func closed_texts() -> PackedStringArray:
	return (
		PackedStringArray([_closed["title"], _closed["reason"]])
		if _kind == 3
		else PackedStringArray()
	)


func clear() -> void:
	_kind = 0
	_routes = []
	_label = ""
	hide()


func is_unreachable() -> bool:
	return _kind == 2


func label_text() -> String:
	return _label


func route_count() -> int:
	return _routes.size()


## Texts of the border warnings of route `index` (the planning preview has index 0).
func warning_texts(index := 0) -> PackedStringArray:
	var out := PackedStringArray()
	if index < _routes.size():
		for warning: Dictionary in _routes[index].get("warnings", []):
			out.append(warning["text"])
	return out


## The extras ({times, conflict}) of route `index` (tests).
func extras_of(index := 0) -> Dictionary:
	return _routes[index].get("extras", {}) if index < _routes.size() else {}


func style_of(index := 0) -> Dictionary:
	return _routes[index]["style"] if index < _routes.size() else {}


## The screen position of a 3D anchor point (the projector set by the map).
func project_point(point: Vector3) -> Vector2:
	return _project.call(point) if _project.is_valid() else Vector2.ZERO


## Camera moved: re-project.
func refresh() -> void:
	if _kind != 0:
		queue_redraw()


func _draw() -> void:
	if _kind == 0 or not _project.is_valid():
		return
	if _kind == 3:
		_draw_closed()
		return
	if _kind == 2:
		var cross: Vector2 = _project.call(_unreachable)
		_draw_cross(cross, HudSize.px(CROSS_HALF))
		_draw_label(cross, HudColors.RUSSIA_TEXT)
		return
	for route in _routes:
		_draw_route(route)


func _draw_route(route: Dictionary) -> void:
	var style: Dictionary = route["style"]
	var extras: Dictionary = route.get("extras", {})
	var line: Color = route["colour"]
	_draw_stub(route, style, line)
	var target: Vector2 = _project.call(route["target"])
	var before: Vector2 = _project.call(route["before"])
	var written := _written_times(extras.get("times", []))
	for time: Dictionary in extras.get("times", []):
		var at: Vector2 = _project.call(time["at"])
		if time["kind"] != &"end" or at.distance_to(target) > 1.0:
			draw_circle(at, HudSize.px(TIME_RING), TIME_FILL, true, -1.0, true)
			HudPaint.ring(self, at, HudSize.px(TIME_RING), line, 1.6)
		if not written.has(time):
			continue
		var corner := at + Vector2(-10.0, 16.0) * HudSize.factor()
		HudPaint.text(
			self, corner, time["text"], TIME_SIZE, Color.WHITE, true, HudPaint.Align.RIGHT
		)
	if style["attack"]:
		_draw_spear_and_brackets(target, before, line)
	elif style["defend_arc"]:
		_draw_defence_arc(target, before, line)
	else:
		HudPaint.ring(self, target, HudSize.px(TARGET_RADIUS), line, 2.0)
	if route["label"] != "":
		_label = route["label"]
		_draw_label(target, HudColors.WARN_TEXT)
	_draw_warnings(route.get("warnings", []), style["planned"])
	if extras.has("conflict"):
		var at: Vector2 = _project.call(extras["conflict"]["at"])
		_draw_triangle(at, "!")
		StaffMapNote.above(
			self, at - Vector2(0.0, CB_SIZE.y * 0.5 + NOTE_GAP), "", extras["conflict"]["text"]
		)


## The times whose words have room: the later one on the route wins (the arrival is always there).
func _written_times(times: Array) -> Dictionary:
	var out := {}  # time -> Rect2
	for i in range(times.size() - 1, -1, -1):
		var rect := _time_rect(times[i])
		var is_free := true
		for symbol in avoid:
			is_free = is_free and not symbol.intersects(rect)
		for other: Rect2 in out.values():
			is_free = is_free and not other.intersects(rect)
		if is_free:
			out[times[i]] = rect
	return out


func _time_rect(time: Dictionary) -> Rect2:
	var k := HudSize.factor()
	var width := HudPaint.text_width(time["text"], TIME_SIZE, true)
	var at: Vector2 = _project.call(time["at"])
	return Rect2(at + Vector2(-12.0 * k - width, 4.0 * k), Vector2(width + 2.0 * k, 15.0 * k))


## Screen rects of the clock times no place name stands on them.
func time_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if _kind != 1:
		return rects
	for route in _routes:
		var extras: Dictionary = route.get("extras", {})
		rects.append_array(_written_times(extras.get("times", [])).values())
	return rects


## Far zoom: an order shorter than its counter on screen still shows as a stub with a head.
func _draw_stub(route: Dictionary, style: Dictionary, line_colour: Color) -> void:
	if not route.has("start"):
		return
	var stub := StaffMapOrderExtras.stub(
		_project.call(route["start"]), _project.call(route["target"])
	)
	if stub.is_empty():
		return
	StaffMapOrderExtrasPaint.stub(
		self, stub, HudColors.RUSSIA if style["attack"] else line_colour, HudColors.INK
	)


## The attack mark: a spear head in front of the
## target pointing along the line, and four red corner brackets round the attacked symbol.
func _draw_spear_and_brackets(target: Vector2, before: Vector2, line_colour: Color) -> void:
	var along := target - before
	along = along.normalized() if along.length() > 0.5 else Vector2.UP
	var side := Vector2(-along.y, along.x)
	var tip := target - along * SPEAR_GAP
	var head := PackedVector2Array(
		[
			tip - along * 15.0 - side * 9.0,
			tip + along * 2.0,
			tip - along * 15.0 + side * 9.0,
			tip - along * 10.0,
		]
	)
	draw_colored_polygon(head, line_colour)
	var outline := head.duplicate()
	outline.append(head[0])
	draw_polyline(outline, Color(HudColors.INK, 0.9), 1.0, true)
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var at := target + corner * BRACKET_HALF
		var bracket := PackedVector2Array(
			[
				at - Vector2(corner.x * BRACKET_LEG, 0.0),
				at,
				at - Vector2(0.0, corner.y * BRACKET_LEG),
			]
		)
		draw_polyline(bracket, Color(HudColors.INK, 0.8), BRACKET_WIDTH + 2.0, true)
		draw_polyline(bracket, HudColors.RUSSIA, BRACKET_WIDTH, true)


## Border incidents: a sanctuary breach is an amber bar across the route at the border hex, a casus
## belli an amber triangle "CB". The planned order has words beside them (`labelled`), an issued one
## keeps the signs only.
func _draw_warnings(warnings: Array, labelled: bool) -> void:
	for warning: Dictionary in warnings:
		var at: Vector2 = _project.call(warning["at"])
		if warning.get("kind", &"") == StaffMapBorders.BREACH:
			_draw_gate(warning, at)
			if labelled:
				# Beside the bar, not above it: the note of the order stands above its target.
				var beside := GATE_HALF + NOTE_GAP
				StaffMapNote.beside(self, at, beside, warning["tag"], warning["sentence"])
		else:
			_draw_triangle(at, warning["chip"])
			if labelled:
				StaffMapNote.beside(self, at, CB_SIZE.x * 0.5 + NOTE_GAP, "", warning["text"])


func _draw_gate(warning: Dictionary, at: Vector2) -> void:
	var before: Vector2 = _project.call(warning["before"])
	var after: Vector2 = _project.call(warning["after"])
	var along := after - before
	along = along.normalized() if along.length() > 0.001 else Vector2.RIGHT
	var across := Vector2(-along.y, along.x) * GATE_HALF
	draw_line(at - across, at + across, Color(HudColors.INK, 0.9), GATE_WIDTH + 2.0)
	draw_line(at - across, at + across, HudColors.WARN, GATE_WIDTH)


## An amber warning triangle with a sign in it.
func _draw_triangle(at: Vector2, sign_text: String) -> void:
	var half := CB_SIZE * 0.5 * HudSize.factor()
	var points := PackedVector2Array(
		[at + Vector2(0, -half.y), at + half, at + Vector2(-half.x, half.y)]
	)
	draw_colored_polygon(points, HudColors.WARN)
	var baseline := HudPaint.centred_baseline(at.y + half.y * 0.45, 10, true)
	HudPaint.text(
		self,
		Vector2(at.x, baseline),
		sign_text,
		10,
		HudColors.INK,
		true,
		HudPaint.Align.CENTER,
		false
	)


## The defence arc of a "defend" order: a crescent across the direction of travel in front of the
## target.
func _draw_defence_arc(target: Vector2, before: Vector2, line_colour: Color) -> void:
	var along := target - before
	var heading := along.angle() if along.length() > 0.5 else -PI / 2.0
	draw_arc(
		target,
		ARC_RADIUS,
		heading - ARC_SPAN,
		heading + ARC_SPAN,
		16,
		Color(HudColors.INK, 0.9),
		5.0,
		true
	)
	draw_arc(target, ARC_RADIUS, heading - ARC_SPAN, heading + ARC_SPAN, 16, line_colour, 2.4, true)


func _draw_cross(at: Vector2, half: float) -> void:
	for d: Vector2 in [Vector2(1, 1), Vector2(1, -1)]:
		draw_line(at - d * half, at + d * half, Color(HudColors.INK, 0.9), 5.0)
	for d: Vector2 in [Vector2(1, 1), Vector2(1, -1)]:
		draw_line(at - d * half, at + d * half, HudColors.RUSSIA, HudPaint.stroke(2.4), true)


## Closed country: a red cross in the outline of the hex and a note above it with the country and
## the reason.
func _draw_closed() -> void:
	var ring := PackedVector2Array()
	for corner: Vector3 in _closed["corners"]:
		ring.append(_project.call(corner))
	draw_colored_polygon(ring, Color(HudColors.RUSSIA, 0.10))
	ring.append(ring[0])
	draw_polyline(ring, HudColors.RUSSIA, HudPaint.stroke(1.6), true)
	_draw_cross(_project.call(_closed["at"]), HudSize.px(CLOSED_CROSS))
	var top := ring[0]
	var foot := ring[0].y
	for p in ring:
		foot = maxf(foot, p.y)
		top.y = minf(top.y, p.y)
	top.x = (_project.call(_closed["at"]) as Vector2).x
	StaffMapNote.above(
		self,
		top - Vector2(0.0, NOTE_GAP),
		_closed["title"],
		_closed["reason"],
		HudColors.RUSSIA_TEXT,
		foot + NOTE_GAP
	)


func _draw_label(at: Vector2, ink: Color) -> void:
	if _label == "":
		return
	var beside := at + Vector2(HudSize.px(-16.0), HudSize.px(-22.0))
	HudPaint.text(self, beside, _label, 12, ink, true, HudPaint.Align.RIGHT)
