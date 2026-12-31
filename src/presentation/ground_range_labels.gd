class_name GroundRangeLabels
extends Control
## The small distance labels of the range rings ("1 km"), drawn on the screen on each ring
## (TASK-211, 346e): at the first of a few bearings where the label is on the free part of the
## screen, off the orders and the panels and off the other labels. Redrawn only when the camera
## moves or the owner asks for it.

## Radians from east towards south: north-north-east first, then round to both sides.
const BEARINGS: Array[float] = [-1.25, -1.85, -0.7, -2.4, -0.2, -2.95, 0.4, 2.75, 1.0, 2.1]
const FONT_SIZE := 11

## () -> Rect2 of the screen the labels may use and () -> Array[Rect2] they keep off.
var clear_area := Callable()
var taken := Callable()

var _rings: Array[Dictionary] = []  # {"text", "points" (world, one per bearing)}
var _camera_transform := Transform3D()


func _init() -> void:
	name = "RangeLabels"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## `rings` = [{"text", "points" (PackedVector3Array on the ground, one per bearing)}]; empty clears.
func show_labels(rings: Array[Dictionary]) -> void:
	_rings = rings
	queue_redraw()


func texts() -> PackedStringArray:
	var out := PackedStringArray()
	for ring in _rings:
		out.append(ring["text"])
	return out


## The place of a label of size `room` centred on the first of `points` (screen) where it lies in
## `area` and off `boxes`; an empty Rect2 when there is none.
static func place(
	points: PackedVector2Array, room: Vector2, area: Rect2, boxes: Array[Rect2]
) -> Rect2:
	for point in points:
		var box := Rect2(point - room * 0.5, room)
		var free := area.encloses(box)
		for other in boxes:
			free = free and not box.intersects(other)
		if free:
			return box
	return Rect2()


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not _rings.is_empty() and camera != null and camera.global_transform != _camera_transform:
		queue_redraw()


func _draw() -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or _rings.is_empty():
		return
	_camera_transform = camera.global_transform
	var area: Rect2 = clear_area.call() if clear_area.is_valid() else Rect2(Vector2.ZERO, size)
	var boxes: Array[Rect2] = []
	if taken.is_valid():
		boxes.append_array(taken.call())
	for ring in _rings:
		var text: String = ring["text"]
		var points := PackedVector2Array()
		for point: Vector3 in ring["points"]:
			if not camera.is_position_behind(point):
				points.append(camera.unproject_position(point))
		var room := Vector2(
			HudPaint.text_width(text, FONT_SIZE) + HudSize.px(6.0), HudSize.px(FONT_SIZE + 4.0)
		)
		var box := place(points, room, area, boxes)
		if not box.has_area():
			continue
		boxes.append(box)
		var middle := box.get_center()
		var base := HudPaint.centred_baseline(middle.y, FONT_SIZE)
		var align := HudPaint.Align.CENTER
		HudPaint.text(self, Vector2(middle.x, base), text, FONT_SIZE, HudColors.ICE, false, align)
