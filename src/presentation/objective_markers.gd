class_name ObjectiveMarkers
extends Node3D
## Markers of the battle's objective zones (TASK-088, circles since TASK-212): a ring of the real
## capture radius draped round the objective's point, a small pennant on a pole just north of the
## point in the owner's faction colour (neutral when nobody holds it), and the goal's name ("Goal
## 1", as on the minimap) above the pole, visible through forest canopy: bold words without a plate,
## white, blue for NATO, red for Russia (docs/design/hud_v4/hud_and_map.html). One ring mesh + two
## primitive meshes and one material per objective, so the cost is a handful of draw calls. Markers
## are keyed by the objective's index in `state.objectives`; the battle controller recolours one
## when an `objective_captured` event is played back.

## Width of the ring's band in hex sizes; its outer edge lies on the capture radius.
const RING_WIDTH := 0.08
## Longest straight piece of the ring (hex sizes), so it follows the ground.
const RING_STEP := 0.1
const RING_MIN_SEGMENTS := 48
const RING_LIFT := 0.0  ## on the ground (TASK-355)
const RING_ALPHA := 0.85
## Pole position from the objective point, towards north (-Z), in hex sizes.
const POLE_OFFSET := Vector2(0.0, -0.66)
const POLE_HEIGHT := 0.42
const POLE_RADIUS := 0.012
const POLE_COLOR := Color("#2b2d27")
const FLAG_SIZE := Vector3(0.2, 0.12, 0.012)
const TAG_LIFT := 0.08  ## the name's bottom edge above the pole top, in hex sizes
const TAG_SIZE := 11

var _hex_size := 1.0
## Objective index -> {ring: ShaderMaterial, flag: StandardMaterial3D, tag: HudLabel or null,
## anchor: Vector3 (world point the name stands on)}
var _markers: Dictionary = {}
var _pole_mesh: CylinderMesh
var _pole_material: StandardMaterial3D
var _flag_mesh: BoxMesh


## Builds one marker per objective of `state`, coloured by its current owner. `ground` returns
## the drawn terrain height at (x, z) (MapView.mesh_height_at).
## `hud_root` (optional) receives the tags.
func build(state: GameState, hex_size: float, ground: Callable, hud_root: Control = null) -> void:
	_hex_size = hex_size
	for child in get_children():
		child.queue_free()
	for marker: Dictionary in _markers.values():
		if marker["tag"] != null:
			(marker["tag"] as Control).queue_free()
	_markers.clear()
	# The tags follow the camera; the screenshot tool disables the scene's processing.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_pole_mesh = CylinderMesh.new()
	_pole_mesh.top_radius = POLE_RADIUS * hex_size
	_pole_mesh.bottom_radius = POLE_RADIUS * hex_size
	_pole_mesh.height = POLE_HEIGHT * hex_size
	_pole_mesh.radial_segments = 6
	_pole_mesh.rings = 1
	_pole_material = StandardMaterial3D.new()
	_pole_material.albedo_color = POLE_COLOR
	_pole_material.roughness = 0.8
	_flag_mesh = BoxMesh.new()
	_flag_mesh.size = FLAG_SIZE * hex_size
	var units_per_metre := hex_size / state.map.metres_per_unit
	var radius := state.objectives.radius_m * units_per_metre
	for i in state.objective_owners.size():
		var color := FactionLook.color(state, state.objective_owners[i])
		_build_marker(i, state.objectives.points[i] * units_per_metre, radius, color, ground)
		if hud_root != null:
			_build_tag(i, _ink(state, state.objective_owners[i]), hud_root)


## An `objective_captured` event is being played back: the zone takes its new owner's colour.
func on_captured(state: GameState, event: Dictionary) -> void:
	set_color(event["index"], FactionLook.color(state, event["player"]))
	var tag := tag_of(event["index"])
	if tag != null:
		tag.set_ink(_ink(state, event["player"]))


## The name of objective `index` on the HUD, null without one.
func tag_of(index: int) -> HudLabel:
	return _markers.get(index, {}).get("tag")


## Where the goal names stand on the screen now; the unit symbols make room for them.
func tag_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for marker: Dictionary in _markers.values():
		var tag: HudLabel = marker["tag"]
		if tag != null and tag.visible:
			rects.append(tag.get_rect())
	return rects


## The colour of the name of a goal held by `player` (-1 = nobody).
static func _ink(state: GameState, player: int) -> Color:
	if player < 0:
		return Color.WHITE
	return HudColors.side(BattleKnowledge.is_nato(state, player))


## Recolours the marker of objective `index` (no-op without such a marker).
func set_color(index: int, color: Color) -> void:
	var marker: Dictionary = _markers.get(index, {})
	if marker.is_empty():
		return
	GroundOverlay.set_color(marker["ring"], Color(color, RING_ALPHA))
	(marker["flag"] as StandardMaterial3D).albedo_color = color


## Current colour of the marker of objective `index` (Color(0, 0, 0, 0) without one).
func color_of(index: int) -> Color:
	var marker: Dictionary = _markers.get(index, {})
	if marker.is_empty():
		return Color(0, 0, 0, 0)
	return (marker["flag"] as StandardMaterial3D).albedo_color


## `center` (x, z) and `radius` in world units.
func _build_marker(
	index: int, center: Vector2, radius: float, color: Color, ground: Callable
) -> void:
	var root := Node3D.new()
	root.name = "Objective_%d" % index
	add_child(root)

	var segments := maxi(ceili(TAU * radius / (RING_STEP * _hex_size)), RING_MIN_SEGMENTS)
	var ring_points := OverlayGeometry.circle_ring(
		center, maxf(radius - RING_WIDTH * _hex_size, 0.0), radius, segments
	)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = OverlayGeometry.drape_with(ring_points, ground, RING_LIFT)
	var ring_mesh := ArrayMesh.new()
	ring_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var ring_material := GroundOverlay.material(Color(color, RING_ALPHA))
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	ring.mesh = ring_mesh
	ring.material_override = ring_material
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)

	var base_2d := center + POLE_OFFSET * _hex_size
	var base := Vector3(base_2d.x, float(ground.call(base_2d.x, base_2d.y)), base_2d.y)
	var pole := MeshInstance3D.new()
	pole.name = "Pole"
	pole.mesh = _pole_mesh
	pole.material_override = _pole_material
	pole.position = base + Vector3(0.0, _pole_mesh.height * 0.5, 0.0)
	root.add_child(pole)

	var flag_material := StandardMaterial3D.new()
	flag_material.albedo_color = color
	flag_material.roughness = 0.9
	var flag := MeshInstance3D.new()
	flag.name = "Flag"
	flag.mesh = _flag_mesh
	flag.material_override = flag_material
	var flag_size := _flag_mesh.size
	flag.position = (
		base
		+ Vector3(
			flag_size.x * 0.5 + POLE_RADIUS * _hex_size, _pole_mesh.height - flag_size.y * 0.5, 0.0
		)
	)
	root.add_child(flag)
	_markers[index] = {
		"ring": ring_material,
		"flag": flag_material,
		"tag": null,
		"anchor": base + Vector3.UP * (_pole_mesh.height + TAG_LIFT * _hex_size),
	}


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	for marker: Dictionary in _markers.values():
		var tag: Control = marker["tag"]
		if tag == null:
			continue
		var anchor: Vector3 = marker["anchor"]
		if camera == null or camera.is_position_behind(anchor):
			tag.visible = false
			continue
		tag.visible = true
		var screen := camera.unproject_position(anchor)
		tag.position = (screen - Vector2(tag.size.x / 2.0, tag.size.y)).round()


func _build_tag(index: int, ink: Color, hud_root: Control) -> void:
	var tag := HudLabel.new(tr("Goal %d") % (index + 1), TAG_SIZE, ink, true)
	tag.name = "ObjectiveTag_%d" % index
	tag.visible = false
	hud_root.add_child(tag)
	hud_root.move_child(tag, 0)  # below the HUD panels, like the unit labels
	_markers[index]["tag"] = tag


func _exit_tree() -> void:
	for marker: Dictionary in _markers.values():
		var tag: Control = marker["tag"]
		if tag != null and is_instance_valid(tag):
			tag.queue_free()
