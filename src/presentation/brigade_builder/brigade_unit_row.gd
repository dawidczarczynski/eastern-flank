class_name BrigadeUnitRow
extends Control
## One unit of the list at the left of the brigade builder, 54 px high at 100 %: drawing, name,
## units and price. Dimmed with a red price when it no longer fits.

signal grabbed(row: BrigadeUnitRow, at: Vector2)
signal activated(row: BrigadeUnitRow)
signal pointed_at(row: BrigadeUnitRow)

const HEIGHT := 54.0
const WIDTH := 254.0
const PAD := 6.0
const PICTURE_COLUMN := 104.0
const DRAWING := Vector2(100, 46)
const HOVER := Color(111 / 255.0, 182 / 255.0, 1.0, 0.24)
const RADIUS := 3.0

var unit_id: StringName
var nato := true
var units_text := ""
var price := 0
var out := false

var drawing := BrigadeDrawing.new()
var _hovered := false
var _focus_by_mouse := false


func _init(id: StringName, is_nato: bool) -> void:
	unit_id = id
	nato = is_nato
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_child(drawing)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	focus_entered.connect(_on_focused)
	focus_exited.connect(_on_blurred)
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = Vector2(WIDTH, HEIGHT) * HudSize.factor()
	_refresh()


func show_state(words: String, points: int, fits: bool) -> void:
	units_text = words
	price = points
	out = not fits
	_refresh()


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT and click.pressed:
		_focus_by_mouse = true
		grabbed.emit(self, click.global_position)
		accept_event()
	elif event.is_action_pressed(&"ui_accept"):
		activated.emit(self)
		accept_event()


func _on_hover(on: bool) -> void:
	_hovered = on
	queue_redraw()
	if on:
		pointed_at.emit(self)


func _on_focused() -> void:
	queue_redraw()
	pointed_at.emit(self)


func _on_blurred() -> void:
	_focus_by_mouse = false
	queue_redraw()


func _refresh() -> void:
	drawing.show_unit(unit_id, nato, DRAWING * HudSize.factor())
	var column := Vector2(HudSize.px(PICTURE_COLUMN), HudSize.px(HEIGHT))
	drawing.position = Vector2(HudSize.px(PAD), 0.0) + (column - drawing.size) * 0.5
	drawing.modulate.a = 0.3 if out else 1.0
	queue_redraw()


func _draw() -> void:
	if _hovered:
		var box := StyleBoxFlat.new()
		box.bg_color = HOVER
		box.set_corner_radius_all(roundi(HudSize.px(RADIUS)))
		draw_style_box(box, Rect2(Vector2.ZERO, size))
	if has_focus() and not _focus_by_mouse:
		draw_rect(Rect2(Vector2.ZERO, size).grow(-0.5), HudColors.ICE, false, 1.0)
	var left := HudSize.px(PAD + PICTURE_COLUMN + 8.0)
	var name_at := Vector2(left, HudSize.px(24.0))
	HudPaint.text(self, name_at, BrigadeBuilderText.unit_name(unit_id), 12, Color.WHITE, true)
	HudPaint.text(self, Vector2(left, HudSize.px(40.0)), units_text, 11, HudColors.SOFT)
	var ink := HudColors.RUSSIA_DOT if out else Color.WHITE
	var price_at := Vector2(
		size.x - HudSize.px(PAD), HudPaint.centred_baseline(size.y * 0.5, 13, true)
	)
	HudPaint.text(self, price_at, str(price), 13, ink, true, HudPaint.Align.RIGHT)
