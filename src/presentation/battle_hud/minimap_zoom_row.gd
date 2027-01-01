class_name MinimapZoomRow
extends Control
## The zoom row above the battle minimap (TASK-360, docs/design/hud_v4/minimap_zoom.html): how far
## the camera is, and where that lies between the farthest view and the closest. Display and input
## only: the owner moves the camera. Drawn again only when the distance or the hover changes.

## A button or the wheel: notches of a zoom step (negative = closer).
signal zoom_notch(notches: float)
## A click or drag on the line: the camera distance wanted, in world units.
signal zoom_to(distance: float)

enum Part { NONE, FARTHER, CLOSER, LINE }

const SIZE := Vector2(272, 20)
const FARTHER := Rect2(56, 0, 20, 20)
const CLOSER := Rect2(252, 0, 20, 20)
const LINE_FROM := 86.0
const LINE_LENGTH := 156.0
const LINE_Y := 13.0
const LINE_GRIP := Rect2(82, 0, 164, 20)
## Ticks in metres; the named ones are longer.
const TICKS: Array[float] = [50.0, 250.0, 500.0, 2500.0, 5000.0]
const NAMED_TICKS := {100.0: "100 m", 1000.0: "1 km"}
const BUTTON_FILL := Color("#0c3c70e6")
const HOVER_FILL := Color(HudColors.BLUE, 0.55)
const OFF_ALPHA := 0.35

var _distance := 0.0
var _closest := 1.0
var _farthest := 2.0
var _hovered := Part.NONE
var _dragging := false
var _redraws := 0


func _init() -> void:
	name = "MinimapZoomRow"
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_exited.connect(_hover.bind(Part.NONE))


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_dragging = false


## The camera distance and its limits, world units. Called every frame.
func show_distance(distance: float, closest: float, farthest: float) -> void:
	if distance == _distance and closest == _closest and farthest == _farthest:
		return
	_distance = distance
	_closest = closest
	_farthest = farthest
	_changed()


## The distance as the row writes it.
func shown_text() -> String:
	return ZoomScale.text(_distance * MapScale.metres_per_unit)


## How often the row was drawn so far (tests: only when something changes).
func redraws() -> int:
	return _redraws


func can_go(part: Part) -> bool:
	if part == Part.CLOSER:
		return not ZoomScale.is_closest(_distance, _closest)
	return not ZoomScale.is_farthest(_distance, _farthest)


func _changed() -> void:
	_redraws += 1
	queue_redraw()


func _hover(part: Part) -> void:
	if part == _hovered:
		return
	_hovered = part
	_changed()


# --- drawing ------------------------------------------------------------------------------------


func _draw() -> void:
	var k := HudSize.factor()
	var baseline := HudPaint.centred_baseline(SIZE.y * 0.5 * k, 12, true)
	HudPaint.text(self, Vector2(0.0, baseline), shown_text(), 12, HudColors.ICE, true)
	_draw_button(FARTHER, Part.FARTHER, k)
	_draw_button(CLOSER, Part.CLOSER, k)
	_draw_line(k)


func _draw_button(design: Rect2, part: Part, k: float) -> void:
	var box := Rect2(design.position * k, design.size * k)
	var alpha := 1.0 if can_go(part) else OFF_ALPHA
	var fill := HOVER_FILL if _hovered == part and can_go(part) else BUTTON_FILL
	draw_rect(box, Color(fill, fill.a * alpha))
	draw_rect(box, Color(HudColors.NATO, 0.6 * alpha), false, 1.0)
	var middle := box.get_center()
	var ink := Color(Color.WHITE, alpha)
	var width := maxf(1.0, 1.5 * k)
	draw_line(middle - Vector2(4, 0) * k, middle + Vector2(4, 0) * k, ink, width)
	if part == Part.CLOSER:
		draw_line(middle - Vector2(0, 4) * k, middle + Vector2(0, 4) * k, ink, width)


func _draw_line(k: float) -> void:
	var from := Vector2(LINE_FROM, LINE_Y) * k
	var to := from + Vector2(LINE_LENGTH * k, 0.0)
	var mark := Vector2(_line_x(_distance) * k, from.y)
	draw_line(from, to, Color(HudColors.LINE, 0.5), maxf(1.0, k))
	draw_line(from, mark, HudColors.NATO, 2.0 * k)
	for metres in TICKS:
		_draw_tick(metres, 3.0, k)
	for metres: float in NAMED_TICKS:
		_draw_tick(metres, 6.0, k)
		var x := _line_x(MapScale.to_units(metres))
		HudPaint.text(
			self,
			Vector2(x, LINE_Y - 9.0) * k,
			NAMED_TICKS[metres],
			10,
			HudColors.SOFT,
			false,
			HudPaint.Align.CENTER
		)
	var shape := PackedVector2Array(
		[mark + Vector2(0, -2) * k, mark + Vector2(5, 6) * k, mark + Vector2(-5, 6) * k]
	)
	draw_colored_polygon(shape, HudColors.ICE)
	shape.append(shape[0])
	draw_polyline(shape, HudColors.INK, HudPaint.stroke(1.0), true)


func _draw_tick(metres: float, height: float, k: float) -> void:
	var foot := Vector2(_line_x(MapScale.to_units(metres)), LINE_Y) * k
	draw_line(foot, foot - Vector2(0, height) * k, Color(HudColors.ICE, 0.8), maxf(1.0, k))


## Design x of a camera distance (world units) on the line.
func _line_x(distance: float) -> float:
	return LINE_FROM + LINE_LENGTH * ZoomScale.fraction(distance, _closest, _farthest)


# --- input --------------------------------------------------------------------------------------


func part_at(at: Vector2) -> Part:
	var design := at / HudSize.factor()
	if FARTHER.has_point(design):
		return Part.FARTHER
	if CLOSER.has_point(design):
		return Part.CLOSER
	return Part.LINE if LINE_GRIP.has_point(design) else Part.NONE


func _get_tooltip(at: Vector2) -> String:
	match part_at(at):
		Part.FARTHER:
			return tr("Farther (mouse wheel)")
		Part.CLOSER:
			return tr("Closer (mouse wheel)")
		Part.LINE:
			return tr("Distance of the camera; click or drag to change it")
	return ""


func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_hover(part_at(motion.position))
		if _dragging:
			_ask_for(motion.position)
		accept_event()
		return
	var click := event as InputEventMouseButton
	if click == null:
		return
	accept_event()
	if click.button_index == MOUSE_BUTTON_LEFT:
		_dragging = false
		if click.pressed:
			_press(click.position)
	elif click.pressed and click.button_index == MOUSE_BUTTON_WHEEL_UP:
		zoom_notch.emit(-1.0)
	elif click.pressed and click.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		zoom_notch.emit(1.0)


func _press(at: Vector2) -> void:
	var part := part_at(at)
	if part == Part.LINE:
		_dragging = true
		_ask_for(at)
	elif part != Part.NONE and can_go(part):
		zoom_notch.emit(-1.0 if part == Part.CLOSER else 1.0)


func _ask_for(at: Vector2) -> void:
	var part := (at.x / HudSize.factor() - LINE_FROM) / LINE_LENGTH
	zoom_to.emit(ZoomScale.distance_at(part, _closest, _farthest))
