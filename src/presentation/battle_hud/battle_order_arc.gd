class_name BattleOrderArc
extends HudOrderArc
## The five orders of the selected unit in an arc beside it (TASK-346e, docs/design/hud_v4/
## hud_and_map.html "Orders"): an icon in the circle, the word and its key beside it. The order in
## use is lit; one that is not possible is dimmed and says why in a small line under its word.

## Half axes of the arc and the angles of its orders, from the mock-up (design px, degrees).
const RX := 118.0
const RY := 88.0
const FIRST := 122.0
const STEP := 29.0
const LINE_ALPHA := 0.6
const LINE_STEPS := 30

## The action of the slot that is in use.
var active := &"":
	set(value):
		if value != active:
			active = value
			queue_redraw()


## The whole arc with its words, at the left of a unit at (0, 0) (BattleHudPlaces.place_arc).
func box() -> Rect2:
	var was := _left
	_left = true
	var all := Rect2()
	for slot in shown():
		var rect := _slot_rect(slot)
		all = rect if all.size == Vector2.ZERO else all.merge(rect)
	_left = was
	return all.grow(2.0)


## Stands beside the unit at `unit` as BattleHudPlaces.place_arc says.
func place(unit: Vector2, at: Dictionary) -> void:
	_left = at["left"]
	var around := box()
	size = Vector2(-around.position.x, maxf(-around.position.y, around.end.y)) * 2.0
	position = (unit + Vector2(0.0, at["shift"]) - size * 0.5).round()
	queue_redraw()


func circle_at(slot: int) -> Vector2:
	return _on_arc(FIRST + slot * STEP)


func note_of(slot: int) -> String:
	return tr(String(slots[slot].get("reason", "")))


func icon_of(slot: int) -> StringName:
	return slots[slot].get("icon", &"")


func is_lit(slot: int) -> bool:
	return super(slot) or (_enabled(slot) and slots[slot]["action"] == active)


func _on_arc(degrees: float) -> Vector2:
	var angle := deg_to_rad(degrees)
	var at := Vector2(RX * cos(angle), -RY * sin(angle)) * HudSize.factor()
	return at if _left else Vector2(-at.x, at.y)


func _draw() -> void:
	draw_set_transform(size * 0.5)
	var line := PackedVector2Array()
	for i in LINE_STEPS + 1:
		line.append(_on_arc(FIRST - 4.0 + i * (STEP * 4.0 + 8.0) / LINE_STEPS))
	draw_polyline(line, Color(HudColors.ICE, LINE_ALPHA), HudPaint.stroke(1.0), true)
	super()
