class_name BrigadeSlot
extends Control
## One slot of the brigade builder, 96 x 72 px at 100 %: empty (dashed) or a detachment's drawing
## with its units and name, and ✕ while pointed at. The screen drags and drops; this draws.

signal grabbed(slot: BrigadeSlot, at: Vector2)
signal remove_asked(slot: BrigadeSlot)
signal pointed_at(slot: BrigadeSlot)

## How a drag in progress shows the slot.
enum Mark { NONE, FITS, TARGET, REFUSED, SOURCE }

const SIZE := Vector2(96, 72)
const DRAWING := Vector2(86, 48)
const DRAWING_LINE := 19.0  # px from the bottom the drawing stands on
const CROSS := 18.0
const CAPTION := 10
const CAPTION_INK := Color("#cfe4f7")
const DASH := Color(160 / 255.0, 210 / 255.0, 1.0, 0.4)
const EMPTY_FILL := Color(10 / 255.0, 48 / 255.0, 90 / 255.0, 0.28)
const FULL_TOP := Color(30 / 255.0, 96 / 255.0, 164 / 255.0, 0.28)
const FULL_BOTTOM := Color(14 / 255.0, 58 / 255.0, 106 / 255.0, 0.72)
const FITS_FILL := Color(70 / 255.0, 158 / 255.0, 1.0, 0.22)
const TARGET_FILL := Color(222 / 255.0, 241 / 255.0, 1.0, 0.42)
const REFUSED_FILL := Color(1.0, 128 / 255.0, 112 / 255.0, 0.3)

var at: Vector2i
var unit_id: StringName = Brigade.EMPTY
var caption := ""
var nato := true
var mark := Mark.NONE:
	set(value):
		mark = value
		_refresh()
## A drag is under way somewhere: no hover, no ✕.
var dragging := false:
	set(value):
		dragging = value
		queue_redraw()

var drawing := BrigadeDrawing.new()
var _hovered := false
var _focus_by_mouse := false


func _init(slot: Vector2i, is_nato: bool) -> void:
	at = slot
	nato = is_nato
	add_child(drawing)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	focus_entered.connect(_on_focused)
	focus_exited.connect(_on_blurred)
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = SIZE * HudSize.factor()
	_refresh()


func show_detachment(id: StringName, words: String) -> void:
	unit_id = id
	caption = words
	focus_mode = Control.FOCUS_ALL if id != Brigade.EMPTY else Control.FOCUS_NONE
	mouse_default_cursor_shape = (
		Control.CURSOR_POINTING_HAND if id != Brigade.EMPTY else Control.CURSOR_ARROW
	)
	_refresh()


## The corner that removes the unit.
func cross_rect() -> Rect2:
	var side := HudSize.px(CROSS)
	return Rect2(Vector2(size.x - side - HudSize.px(2.0), HudSize.px(2.0)), Vector2(side, side))


func shows_cross() -> bool:
	return unit_id != Brigade.EMPTY and not dragging and (_hovered or has_focus())


func _gui_input(event: InputEvent) -> void:
	if unit_id == Brigade.EMPTY:
		return
	var click := event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT and click.pressed:
		_focus_by_mouse = true
		if cross_rect().has_point(click.position):
			remove_asked.emit(self)
		else:
			grabbed.emit(self, click.global_position)
		accept_event()
	elif event is InputEventKey and event.is_pressed():
		var key := (event as InputEventKey).keycode
		if key == KEY_DELETE or key == KEY_BACKSPACE:
			remove_asked.emit(self)
			accept_event()


func _on_hover(on: bool) -> void:
	_hovered = on
	queue_redraw()
	if on and unit_id != Brigade.EMPTY:
		pointed_at.emit(self)


func _on_focused() -> void:
	queue_redraw()
	pointed_at.emit(self)


func _on_blurred() -> void:
	_focus_by_mouse = false
	queue_redraw()


func _refresh() -> void:
	var box := DRAWING * HudSize.factor()
	drawing.show_unit(unit_id, nato, box)
	var full := SIZE * HudSize.factor()
	drawing.position = Vector2(
		(full.x - drawing.size.x) * 0.5, full.y - HudSize.px(DRAWING_LINE) - drawing.size.y
	)
	drawing.modulate.a = 0.25 if mark == Mark.TARGET else 1.0
	modulate.a = 0.3 if mark == Mark.SOURCE else 1.0
	queue_redraw()


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	var full := unit_id != Brigade.EMPTY
	var line := DASH
	var dashed := not full
	match mark:
		Mark.TARGET, Mark.REFUSED:
			dashed = false
			line = Color.WHITE if mark == Mark.TARGET else HudColors.RUSSIA
			draw_rect(box, TARGET_FILL if mark == Mark.TARGET else REFUSED_FILL)
		Mark.FITS when not full:
			line = HudColors.NATO
			draw_rect(box, FITS_FILL)
		_:
			if not full:
				draw_rect(box, EMPTY_FILL)
			else:
				paint_gradient(self, box, FULL_TOP, FULL_BOTTOM)
				var lit := not dragging and (_hovered or has_focus())
				line = HudColors.ICE if lit else DASH
	paint_frame(self, box, line, dashed)
	if has_focus() and not _focus_by_mouse:
		paint_frame(self, box.grow(-1.0), HudColors.ICE, false)
	if not full:
		return
	if drawing.texture == null:
		HudPaint.text(
			self,
			Vector2(size.x * 0.5, HudSize.px(36.0)),
			"?",
			18,
			HudColors.RUSSIA_DOT,
			true,
			HudPaint.Align.CENTER
		)
	var baseline := Vector2(size.x * 0.5, size.y - HudSize.px(6.0))
	HudPaint.text(self, baseline, caption, CAPTION, CAPTION_INK, false, HudPaint.Align.CENTER)
	if shows_cross():
		var cross := cross_rect()
		if cross.has_point(get_local_mouse_position()):
			draw_rect(cross, HudColors.RUSSIA)
		var centre := cross.get_center()
		var arm := HudSize.px(3.5)
		var ink := HudColors.ICE
		draw_line(centre - Vector2(arm, arm), centre + Vector2(arm, arm), ink, 1.5, true)
		draw_line(centre + Vector2(-arm, arm), centre + Vector2(arm, -arm), ink, 1.5, true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


## Also for the slots of the deployment (DeploymentSlot).
static func paint_gradient(item: CanvasItem, box: Rect2, top: Color, bottom: Color) -> void:
	var corners := PackedVector2Array(
		[
			box.position,
			Vector2(box.end.x, box.position.y),
			box.end,
			Vector2(box.position.x, box.end.y)
		]
	)
	item.draw_polygon(corners, PackedColorArray([top, top, bottom, bottom]))


static func paint_frame(item: CanvasItem, box: Rect2, ink: Color, dashed: bool) -> void:
	var inner := box.grow(-0.5)
	if not dashed:
		item.draw_rect(inner, ink, false, 1.0)
		return
	var corners := [
		inner.position,
		Vector2(inner.end.x, inner.position.y),
		inner.end,
		Vector2(inner.position.x, inner.end.y)
	]
	for i in 4:
		item.draw_dashed_line(corners[i], corners[(i + 1) % 4], ink, 1.0, HudSize.px(4.0))
