class_name BattleTurnNotes
extends Control
## What the enemy does, written on the map where it happens (TASK-346d, docs/design/hud_v4/
## hud_and_map.html "Enemy turn"): a dashed arc from the shooter to its target, a ring round what
## was hit and the words beside it, a cross where a unit was stopped. The places are taken when the
## event is played, so a note stays where it belongs; nothing runs while there is no note.

const SECONDS := 4.0
const FADE := 0.6
const NOTES := 2
const DASH := 7.0
const ARC_STEPS := 24
const ARC_LIFT := 0.22  # of the distance on the screen
const RING := 17.0

var _notes: Array[Dictionary] = []  # {line, from, to (Vector3 or null), left}


func _init() -> void:
	name = "TurnNotes"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process(false)


## Shows a line of BattleTurnLog; `from` and `to` are world points (Vector3) or null.
func add(line: Dictionary, from: Variant, to: Variant) -> void:
	if to == null:
		return
	_notes.append({"line": line, "from": from, "to": to, "left": SECONDS})
	if _notes.size() > NOTES:
		_notes.pop_front()
	set_process(true)
	queue_redraw()


func words() -> PackedStringArray:
	var out := PackedStringArray()
	for note in _notes:
		out.append(note["line"]["map_words"])
	return out


func advance(delta: float) -> void:
	for note in _notes:
		note["left"] -= delta
	_notes = _notes.filter(func(n: Dictionary) -> bool: return n["left"] > 0.0)
	set_process(not _notes.is_empty())
	queue_redraw()


func _process(delta: float) -> void:
	advance(delta)


func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var taken: Array[Rect2] = []
	for i in range(_notes.size() - 1, -1, -1):  # the newest keeps its place
		_draw_note(camera, _notes[i], taken)


func _draw_note(camera: Camera3D, note: Dictionary, taken: Array[Rect2]) -> void:
	if camera.is_position_behind(note["to"]):
		return
	var k := HudSize.factor()
	var alpha := clampf(float(note["left"]) / FADE, 0.0, 1.0)
	var line: Dictionary = note["line"]
	var ink := Color(HudColors.side(line["nato"]), alpha)
	var at := camera.unproject_position(note["to"])
	if note["from"] != null and not camera.is_position_behind(note["from"]):
		_draw_arc(camera.unproject_position(note["from"]), at, ink, k)
	if line["kind"] == &"stop":
		var arm := Vector2(6, 6) * k
		var white := Color(1.0, 1.0, 1.0, alpha)
		draw_line(at - arm, at + arm, white, 2.0 * k, true)
		draw_line(at + Vector2(-arm.x, arm.y), at + Vector2(arm.x, -arm.y), white, 2.0 * k, true)
	else:
		HudPaint.ring(self, at, RING * k, ink, 2.0)
	_draw_words(line["map_words"], at, alpha, taken)


## Beside the place, kept on the screen and off the other note.
func _draw_words(text: String, at: Vector2, alpha: float, taken: Array[Rect2]) -> void:
	var k := HudSize.factor()
	var room := Vector2(HudPaint.text_width(text, 13, true), 18.0 * k)
	var box := place_words(at, room, size, k, taken)
	taken.append(box)
	var baseline := HudPaint.centred_baseline(box.get_center().y, 13, true)
	HudPaint.text(self, Vector2(box.position.x, baseline), text, 13, Color(1, 1, 1, alpha), true)


## Right of the ring round `at`, left of it where the screen ends, and always wholly on the `screen`
## (the place itself may be at its edge or beyond); under the boxes already `taken`.
static func place_words(
	at: Vector2, room: Vector2, screen: Vector2, k: float, taken: Array[Rect2]
) -> Rect2:
	var gap := (RING + 8.0) * k
	var edge := Vector2(8.0, 8.0) * k
	var box := Rect2(at + Vector2(gap, -room.y * 0.5), room)
	if box.end.x > screen.x - edge.x:
		box.position.x = at.x - gap - room.x
	box.position = box.position.min(screen - edge - room).max(edge)
	for other in taken:
		if box.intersects(other):
			box.position.y = other.end.y + 2.0 * k
			if box.end.y > screen.y - edge.y:
				box.position.y = other.position.y - 2.0 * k - room.y
	return box


func _draw_arc(from: Vector2, to: Vector2, ink: Color, k: float) -> void:
	var peak := (from + to) * 0.5 - Vector2(0.0, from.distance_to(to) * ARC_LIFT)
	var last := from
	for i in range(1, ARC_STEPS + 1):
		var t := float(i) / ARC_STEPS
		var next := from.lerp(peak, t).lerp(peak.lerp(to, t), t)
		draw_dashed_line(last, next, ink, 1.8 * k, DASH * k * 0.5, true, true)
		last = next
