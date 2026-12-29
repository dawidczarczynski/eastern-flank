class_name MovePreview
extends Node3D
## The planned move of the selected unit on the map (TASK-210): the staff map's armed order line
## (StaffMapRouteRibbon, StaffMapRouteMarks; docs/design/operational_map "Order gesture") along the
## track of MovePreviewModel with its cost at the end, or a red cross and the reason. Display only.

const _OFF_SCREEN := Vector2(-10000.0, -10000.0)

var _ribbon := StaffMapRouteRibbon.new("MoveRibbon")
var _marks := StaffMapRouteMarks.new()
var _place: Callable  # (Vector2 metres) -> Vector3 on the ground
var _camera_transform := Transform3D()
var _camera: Camera3D


func _init() -> void:
	name = "MovePreview"
	add_child(_ribbon)


## `hud_root` receives the screen-space marks; `place` puts a metre point on the ground.
func setup(hud_root: Control, place: Callable) -> void:
	_place = place
	_marks.name = "MoveMarks"
	_marks.amber = UiPalette.AMBER
	_marks.alert = UiPalette.HP_LOW
	_marks.ink = UiPalette.INK
	_marks.panel = UiPalette.PANEL_STRONG
	_marks.text_colour = UiPalette.HUD_TEXT
	_marks.muted = UiPalette.HUD_MUTED
	_marks.set_projector(_project)
	hud_root.add_child(_marks)
	hud_root.move_child(_marks, 0)  # below the panels


## Shows a MovePreviewModel.build() result in the side's `colour`; one without a text and a track
## (the unit's own place) clears the preview.
func show_model(model: Dictionary, colour: Color) -> void:
	if not model["ok"]:
		_ribbon.clear()
		if model["text"] == "":
			_marks.clear()
		else:
			_marks.show_unreachable(_place.call(model["target"]), tr(model["text"]).to_upper())
		return
	var points := PackedVector3Array()
	for p in MovePreviewModel.track(model["path"]):
		points.append(_place.call(p))
	_ribbon.show_groups({StaffMapRouteRibbon.Kind.DASHED: [points]}, colour)
	_ribbon.set_flowing(true)
	_marks.colour = colour
	var label := cost_text(model)
	var last := points.size() - 1
	_marks.show_route(
		PackedVector3Array(),
		[] as Array[Dictionary],
		points[last],
		label,
		points[maxi(last - 1, 0)],
		StaffMapRoute.style(&"march", false)
	)


## The red cross at metre point `at` with `text` (a translation key): where a move was stopped.
func show_stop(at: Vector2, text: String) -> void:
	_ribbon.clear()
	_marks.show_unreachable(_place.call(at), tr(text).to_upper())


## "1.4 / 3 MP" of a model.
static func cost_text(model: Dictionary) -> String:
	var cost := MovePreviewModel.points_text(model["cost"])
	var left := MovePreviewModel.points_text(model["left"])
	return (TranslationServer.translate("%s / %s MP") % [cost, left]).to_upper()


func clear() -> void:
	_ribbon.clear()
	_marks.clear()


func is_shown() -> bool:
	return _marks.visible


func marks() -> StaffMapRouteMarks:
	return _marks


func ribbon() -> StaffMapRouteRibbon:
	return _ribbon


## Keeps the marks on their ground points and the dash pitch constant; once per frame, does work
## only while a preview is shown and the camera moved.
func follow(camera: Camera3D, distance: float) -> void:
	if camera == null or not is_shown():
		_camera_transform = Transform3D()
		return
	if camera == _camera and camera.global_transform == _camera_transform:
		return
	_camera = camera
	_camera_transform = camera.global_transform
	var height := get_viewport().get_visible_rect().size.y
	_ribbon.set_scale_px(height / (2.0 * tan(deg_to_rad(camera.fov) / 2.0) * maxf(distance, 0.01)))
	_marks.refresh()


func _project(point: Vector3) -> Vector2:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or camera.is_position_behind(point):
		return _OFF_SCREEN
	return camera.unproject_position(point)
