class_name DeploymentSlot
extends Control
## One platoon (or single unit) in the list of the deployment, 118 x 66 px at 100 % (TASK-359,
## docs/design/hud_v4/deployment.html), a slot like the brigade builder's: full = still to place,
## ice edge = in hand, dashed with a tick = on the map. Takes the left button from press to release,
## so the platoon can be dragged to the map.

signal grabbed(key: String)
signal dragged(at: Vector2)
signal dropped(at: Vector2)
signal pointed_at(key: String, on: bool)

enum State { TO_PLACE, IN_HAND, PLACED }

const SIZE := Vector2(118, 66)
const DRAWING := Vector2(100, 40)
const DRAWING_LINE := 20.0  # px from the bottom the drawing stands on
const CAPTION_UP := 10.0  # px from the bottom to the middle of the words
const CAPTION := 11
const TICK := "✓ "
const PLACED_ALPHA := 0.3
const FULL_TOP := Color(30 / 255.0, 96 / 255.0, 164 / 255.0, 0.34)
const FULL_BOTTOM := Color(14 / 255.0, 58 / 255.0, 106 / 255.0, 0.76)
const HAND_BOTTOM := Color(HudColors.BLUE, 0.5)

var key := ""
var state := State.TO_PLACE
var caption := ""
var drawing := BrigadeDrawing.new()
var _type: StringName
var _nato := true
var _hovered := false
var _held := false


func _init(slot_key: String, type: StringName, nato: bool) -> void:
	key = slot_key
	_type = type
	_nato = nato
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# a drag over the list still scrolls it
	mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(drawing)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = SIZE * HudSize.factor()
	drawing.show_unit(_type, _nato, DRAWING * HudSize.factor())
	var full := SIZE * HudSize.factor()
	drawing.position = Vector2(
		(full.x - drawing.size.x) * 0.5, full.y - HudSize.px(DRAWING_LINE) - drawing.size.y
	)
	queue_redraw()


func show_state(words: String, new_state: State) -> void:
	caption = words
	state = new_state
	drawing.modulate.a = PLACED_ALPHA if state == State.PLACED else 1.0
	queue_redraw()


## The words as drawn.
func text() -> String:
	return (TICK if state == State.PLACED else "") + caption


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if click.pressed:
			_held = true
			grabbed.emit(key)
		elif _held:
			_held = false
			dropped.emit(click.global_position)
	elif event is InputEventMouseMotion and _held:
		accept_event()
		dragged.emit((event as InputEventMouseMotion).global_position)


func _on_hover(on: bool) -> void:
	_hovered = on
	queue_redraw()
	pointed_at.emit(key, on)


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	var ink := Color.WHITE
	match state:
		State.PLACED:
			draw_rect(box, BrigadeSlot.EMPTY_FILL)
			ink = HudColors.ICE if _hovered else HudColors.SOFT
			BrigadeSlot.paint_frame(
				self, box, HudColors.ICE if _hovered else BrigadeSlot.DASH, not _hovered
			)
		State.IN_HAND:
			BrigadeSlot.paint_gradient(self, box, HudColors.CHOSEN, HAND_BOTTOM)
			BrigadeSlot.paint_frame(self, box, HudColors.ICE, false)
			BrigadeSlot.paint_frame(self, box.grow(-1.0), HudColors.ICE, false)
		_:
			BrigadeSlot.paint_gradient(self, box, FULL_TOP, FULL_BOTTOM)
			BrigadeSlot.paint_frame(
				self, box, HudColors.ICE if _hovered else BrigadeSlot.DASH, false
			)
	var bold := state == State.IN_HAND
	var at := Vector2(
		size.x * 0.5, HudPaint.centred_baseline(size.y - HudSize.px(CAPTION_UP), CAPTION, bold)
	)
	HudPaint.text(self, at, text(), CAPTION, ink, bold, HudPaint.Align.CENTER, false)
