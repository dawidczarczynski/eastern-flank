class_name BattleSelectBox
extends Control
## The box the player draws over the map with Shift + the left button to take the vehicles in it
## (TASK-290). Only draws and reports it; the look is that of a chosen tile of the ribbon.

signal finished(from: Vector2, to: Vector2)

const FILL_ALPHA := 0.16

var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _held := false


func _init() -> void:
	name = "SelectBox"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process(false)


func start(at: Vector2) -> void:
	_from = at
	_to = at
	_held = true
	set_process(true)


## The cursor is at `at`.
func stretch(at: Vector2) -> void:
	_to = at
	queue_redraw()


## The button was let go at `at`.
func finish(at: Vector2) -> void:
	if not _held:
		return
	_held = false
	set_process(false)
	queue_redraw()
	finished.emit(_from, at)


## Held and dragged far enough to be a box, not a click.
func is_drawn() -> bool:
	return _held and CameraMath.is_drag(_from, _to)


## The ids (ascending) of `places` (id -> screen point) inside the box between two corners.
static func inside(places: Dictionary, from: Vector2, to: Vector2) -> Array[int]:
	var box := Rect2(from, Vector2.ZERO).expand(to)
	var found: Array[int] = []
	for id: int in places:
		if box.has_point(places[id]):
			found.append(id)
	found.sort()
	return found


func _process(_delta: float) -> void:
	var at := get_viewport().get_mouse_position()
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		finish(at)  # let go over a part of the HUD, which keeps the release
	elif at != _to:
		stretch(at)


func _draw() -> void:
	if not is_drawn():
		return
	var box := Rect2(_from.round(), Vector2.ZERO).expand(_to.round())
	draw_rect(box, Color(HudColors.CHOSEN, FILL_ALPHA))
	BrigadeSlot.paint_frame(self, box, HudColors.ICE, false)
