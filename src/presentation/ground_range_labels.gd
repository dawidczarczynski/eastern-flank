class_name GroundRangeLabels
extends Control
## The small distance labels of the range rings ("1 km"), drawn on the screen at a fixed bearing of
## each ring (TASK-211). Redrawn only when the camera moves.

const BEARING := -1.25  # radians from east towards south: north-north-east
const FONT_SIZE := 10
const OUTLINE := 4

var _points: Array[Vector3] = []
var _texts := PackedStringArray()
var _camera_transform := Transform3D()


func _init() -> void:
	name = "RangeLabels"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## `points` (world, on the ground) with their `texts`; empty clears.
func show_labels(points: Array[Vector3], texts: PackedStringArray) -> void:
	_points = points
	_texts = texts
	queue_redraw()


func texts() -> PackedStringArray:
	return _texts


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not _points.is_empty() and camera != null and camera.global_transform != _camera_transform:
		queue_redraw()


func _draw() -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return
	_camera_transform = camera.global_transform
	var font := HudTheme.mono(400)
	for i in _points.size():
		if camera.is_position_behind(_points[i]):
			continue
		var text := _texts[i]
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		var at := camera.unproject_position(_points[i]) - Vector2(width * 0.5, 3.0)
		draw_string_outline(
			font,
			at,
			text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			FONT_SIZE,
			OUTLINE,
			Color(0.016, 0.094, 0.165, 0.75)
		)
		draw_string(
			font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(0.87, 0.945, 1.0)
		)
