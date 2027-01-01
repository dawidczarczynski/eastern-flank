class_name WaterMirror
extends Node
## The planar mirror of the lakes with the battle look (TASK-317e, ADR 0052): a second camera
## mirrored on the level of the lake nearest to the view draws banks, trees and houses into a small
## picture, which water_lake_scene.gdshader lays over the mirrored clouds. The picture is drawn
## without light (Viewport.DEBUG_DRAW_UNSHADED: no shadow cascades, no second light pass) on a clear
## background, so its alpha is the outline of what stands before the sky. Off while no lake is near
## and in view. A mirrored camera would turn the picture inside out; this one is the mirrored camera
## turned upside down, so the shader reads it with V flipped and front faces stay front faces.

const NODE := "WaterMirror"
## The mirror sees this much more than the screen, for ripples at its edge.
const WIDER := 1.06
## Seconds the mirror takes to come and go.
const FADE_S := 0.4
## Another lake must be this much nearer to take the mirror over.
const KEEP := 0.7
## Height in the view (radians, about 3 % of it) from which a lake is worth a mirror.
const LEAST_SEEN := 0.03
## The warm-up ends by itself after this many frames (a map view without a loading screen).
const WARM_FRAMES := 900
## Frames between two searches for new nodes, and the width of the look from above (world units).
const WARM_SCAN := 8
const WARM_SPAN := 2000.0
## The lakes' own visual layer: the mirror must not see the water.
const WATER_VISUAL_LAYER := 11
const WATER_LAYER_MASK := 1 << (WATER_VISUAL_LAYER - 1)
## The sun's layer while the mirror is there: a camera without the light's layer draws no shadow
## cascades for it (two thirds of the mirror's cost; without light the picture needs none).
const SUN_VISUAL_LAYER := 12
const SUN_LAYER_MASK := 1 << (SUN_VISUAL_LAYER - 1)
## What the mirror shows: the ground (its own layer) and the nodes that ask for it (seen_layers):
## trees and houses. All else (units, effects, rings, the hex grid, order and range overlays, small
## props, grass, decks, what stands beyond mirror_far_m) is never in the water: every kind of thing
## drawn again takes room in the frame's sampler heap (ADR 0052).
const SEEN_VISUAL_LAYER := 13
const SEEN_LAYER_MASK := 1 << (SEEN_VISUAL_LAYER - 1)
## Height over the lake (metres) of the ground and of a tree's middle up to which the mirrored trees
## are kept by the scatter culling (ScatterCull.with_mirror).
const GROUND_RISE_M := 30.0
const TREE_RISE_M := 15.0

## The level for the ground's shader (project.godot): it hides what lies under the water.
const LEVEL_GLOBAL := &"scene_mirror_level"
const NO_LEVEL := -1000000.0

var _settings: SceneWater
var _water: WaterTerrain
var _material: ShaderMaterial
var _viewport: SubViewport
var _camera: Camera3D
## Per lake: its bounds at its level (world units).
var _lakes: Array[AABB] = []
var _current := -1
var _strength := 0.0
## Behind the loading screen every pose draws the mirror, so its pipelines compile there.
var _warming := true
var _warm_frames := 0
## The kinds (_kind_of) drawn without their range so far, and the nodes that stand so now with their
## ranges.
var _opened: Dictionary[String, bool] = {}
var _open: Dictionary[GeometryInstance3D, Vector2] = {}
## The suns moved to SUN_VISUAL_LAYER and the layers they had.
var _suns: Dictionary[DirectionalLight3D, int] = {}


## Adds the mirror for the lakes of `water` to `parent`, before the map's meshes are made: the
## engine compiles a mesh's pipelines for the kinds of picture it knows by then. Null (nothing is
## made) without the look, with the mirror switched off or without a lake big enough.
static func add_to(parent: Node3D, water: WaterTerrain) -> WaterMirror:
	var scene := SceneGround.water()
	if scene == null or scene.mirror_scale <= 0.0 or water == null:
		return null
	var found := lakes_of(water, scene.mirror_min_area_m2)
	if found.is_empty():
		return null
	var mirror := WaterMirror.new()
	mirror.name = NODE
	mirror._settings = scene
	mirror._water = water
	mirror._lakes = found
	parent.add_child(mirror)
	return mirror


## The layers a node adds to its own to be seen in the lakes; 0 while no look has a mirror.
static func seen_layers() -> int:
	var scene := SceneGround.water()
	return SEEN_LAYER_MASK if scene != null and scene.mirror_scale > 0.0 else 0


## Takes the lake mesh of WaterSurfaces under the parent (the end of the map's build) and the suns
## of the battle: from now on the mirror draws.
func bind() -> void:
	var lakes := (
		get_parent().get_node_or_null(NodePath(WaterSurfaces.NODE + "/Lakes")) as MeshInstance3D
	)
	if lakes == null:
		return
	lakes.layers = WATER_LAYER_MASK
	_material = lakes.mesh.surface_get_material(0) as ShaderMaterial
	_material.set_shader_parameter(&"mirror_map", _viewport.get_texture())
	_material.set_shader_parameter(&"mirror_wider", WIDER)
	take_suns(_scene_root())


## How far over a lake the things stand that the mirror shows `camera` (world units); 0 without a
## lake to mirror.
func rise(camera: Camera3D) -> float:
	if _material == null or (_current < 0 and _wanted(camera) < 0):
		return 0.0
	return (
		_water.to_world_y(GROUND_RISE_M) - _water.to_world_y(0.0) + MapScale.to_units(TREE_RISE_M)
	)


## The bounds (world units, flat at their level) of the lakes of at least `min_area_m2`.
static func lakes_of(water: WaterTerrain, min_area_m2: float) -> Array[AABB]:
	var out: Array[AABB] = []
	var mpu := water.metres_per_unit
	for body in water.network.bodies:
		if body.kind != WaterGeometry.PolygonKind.STILL or body.box.get_area() < min_area_m2:
			continue
		var y := water.to_world_y(body.level)
		var at := body.box.position / mpu
		var size := body.box.size / mpu
		out.append(AABB(Vector3(at.x, y, at.y), Vector3(size.x, 0.0, size.y)))
	return out


## The camera's transform mirrored on the level `y`, turned upside down (see the class).
static func mirrored(camera: Transform3D, y: float) -> Transform3D:
	var flip := Vector3(1.0, -1.0, 1.0)
	var b := camera.basis
	var origin := camera.origin * flip + Vector3(0.0, 2.0 * y, 0.0)
	return Transform3D(Basis(b.x * flip, -(b.y * flip), b.z * flip), origin)


## The lake whose mirror the view needs: the nearest one in view (its bounds touch the frustum
## `planes`) within `reach` of the camera and at least `least` high in it (height_seen), `current`
## unless another is much nearer; -1 = none.
static func pick(
	lakes: Array[AABB],
	camera: Vector3,
	planes: Array[Plane],
	reach: float,
	current: int,
	least := 0.0
) -> int:
	var best := -1
	var best_distance := reach
	var kept := INF
	for i in lakes.size():
		var box := lakes[i]
		if camera.y <= box.position.y or not _touches(box, planes):
			continue
		var near := camera.clamp(box.position, box.end)
		var distance := camera.distance_to(near)
		if height_seen(box, camera) < least * (KEEP if i == current else 1.0):
			continue
		if i == current and distance <= reach:
			kept = distance
		if distance < best_distance:
			best = i
			best_distance = distance
	return current if kept < INF and best_distance > kept * KEEP else best


## How high the lake `box` stands in the view of `camera` (radians): next to nothing for a pond far
## off that is looked at from low down.
static func height_seen(box: AABB, camera: Vector3) -> float:
	var over := camera.y - box.position.y
	var near := camera.clamp(box.position, box.end)
	var off := Vector2(near.x - camera.x, near.z - camera.z).length()
	var deep := Vector2(box.size.x, box.size.z).length()
	return atan2(over, off) - atan2(over, off + deep)


static func _touches(box: AABB, planes: Array[Plane]) -> bool:
	for plane in planes:
		if plane.is_point_over(box.get_support(-plane.normal)):
			return false
	return true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000  # after the camera rig has moved
	_viewport = SubViewport.new()
	_viewport.name = "Picture"
	_viewport.transparent_bg = true
	_viewport.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_viewport.positional_shadow_atlas_size = 0
	_viewport.gui_disable_input = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.mesh_lod_threshold = 2.0
	_viewport.size = _picture_size()
	add_child(_viewport)
	_camera = Camera3D.new()
	_camera.cull_mask = SEEN_LAYER_MASK | MapView.TERRAIN_LAYER_MASK
	_camera.environment = Environment.new()
	_viewport.add_child(_camera)
	_camera.current = true


## The loading screen goes: from now on the mirror is drawn only with a lake in view.
func end_warm_up() -> void:
	_close_ranges()
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_warming = false
	RenderingServer.global_shader_parameter_set(LEVEL_GLOBAL, NO_LEVEL)


func _exit_tree() -> void:
	_close_ranges()
	return_suns()
	RenderingServer.global_shader_parameter_set(LEVEL_GLOBAL, NO_LEVEL)


## The scene the map stands in (the child of the tree's root above this node).
func _scene_root() -> Node:
	var node: Node = self
	while node.get_parent() != null and node.get_parent() != get_tree().root:
		node = node.get_parent()
	return node


## Moves the suns under `root` to their own layer; not those of a picture with a world of its own
## (the unit portraits).
func take_suns(root: Node) -> void:
	for sun: DirectionalLight3D in root.find_children("*", "DirectionalLight3D", true, false):
		if _suns.has(sun) or _in_own_world(sun, root):
			continue
		_suns[sun] = sun.layers
		sun.layers = SUN_LAYER_MASK


static func _in_own_world(node: Node, root: Node) -> bool:
	var at := node.get_parent()
	while at != null and at != root:
		if at is SubViewport and (at as SubViewport).own_world_3d:
			return true
		at = at.get_parent()
	return false


func return_suns() -> void:
	for sun: Variant in _suns:
		if is_instance_valid(sun):
			(sun as DirectionalLight3D).layers = _suns[sun]
	_suns.clear()


func _wanted(camera: Camera3D) -> int:
	var reach := MapScale.to_units(_settings.mirror_reach_m)
	var eye := camera.global_position
	return pick(_lakes, eye, camera.get_frustum(), reach, _current, LEAST_SEEN)


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _material == null:
		return
	if _warming:
		_warm_frames += 1
		_warm(camera)
		if _warm_frames >= WARM_FRAMES:
			end_warm_up()
		return
	var at := camera.global_transform
	var wanted := _wanted(camera)
	if wanted != _current and _strength <= 0.0:
		_current = wanted
	if _current >= 0 and not _touches(_lakes[_current], camera.get_frustum()):
		# Out of view: nobody sees it go.
		_strength = 0.0
		_current = wanted
	var goal := 1.0 if wanted >= 0 and wanted == _current else 0.0
	_strength = move_toward(_strength, goal, delta / FADE_S)
	_material.set_shader_parameter(&"mirror_on", _strength)
	if _current < 0:
		if _viewport.render_target_update_mode != SubViewport.UPDATE_DISABLED:
			_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
			RenderingServer.global_shader_parameter_set(LEVEL_GLOBAL, NO_LEVEL)
		return
	var level := _lakes[_current].position.y
	_material.set_shader_parameter(&"mirror_level", level)
	RenderingServer.global_shader_parameter_set(LEVEL_GLOBAL, level)
	_draw(camera, mirrored(at, level))


## Behind the loading screen, so that every pipeline of the picture compiles now and not at the
## first look at a lake: the mirror draws by turns what the camera sees (the layers' warm-up specks
## included) and the whole map from above, where one node of each kind stands without its range.
func _warm(camera: Camera3D) -> void:
	if _warm_frames % 2 == 1:
		_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		var at := camera.global_transform
		_draw(camera, at if _warm_frames % 4 == 1 or _lakes.is_empty() else _over_a_lake(at))
		return
	_close_ranges()
	if _warm_frames % WARM_SCAN == 0:
		_open_ranges(get_parent())
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var above := camera.global_position + Vector3.UP * WARM_SPAN * 0.5
	_draw(camera, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), above))
	_camera.size = WARM_SPAN
	_camera.far = WARM_SPAN


## The mirrored look of a camera turned like `at`, close over one of the lakes (another every turn).
func _over_a_lake(at: Transform3D) -> Transform3D:
	@warning_ignore("integer_division")
	var box := _lakes[_warm_frames / 4 % _lakes.size()]
	RenderingServer.global_shader_parameter_set(LEVEL_GLOBAL, box.position.y)
	var eye := box.get_center() + Vector3(0.0, MapScale.to_units(60.0), 0.0) + at.basis.z * 0.5
	return mirrored(Transform3D(at.basis, eye), box.position.y)


## Takes the visibility range off one node per kind (class, mesh format, material) under `root` that
## was not drawn that way yet.
func _open_ranges(root: Node) -> void:
	for node: GeometryInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
		if node.visibility_range_begin <= 0.0 and node.visibility_range_end <= 0.0:
			continue
		if node.layers & _camera.cull_mask == 0 or not node.is_visible_in_tree():
			continue
		var kind := _kind_of(node)
		if kind == "" or _opened.has(kind):
			continue
		_opened[kind] = true
		_open[node] = Vector2(node.visibility_range_begin, node.visibility_range_end)
		node.visibility_range_begin = 0.0
		node.visibility_range_end = 0.0


func _close_ranges() -> void:
	for node: Variant in _open:
		if is_instance_valid(node):
			var ranges: Vector2 = _open[node]
			(node as GeometryInstance3D).visibility_range_begin = ranges.x
			(node as GeometryInstance3D).visibility_range_end = ranges.y
	_open.clear()


static func _kind_of(node: GeometryInstance3D) -> String:
	var mesh: Mesh = null
	if node is MeshInstance3D:
		mesh = (node as MeshInstance3D).mesh
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
		mesh = (node as MultiMeshInstance3D).multimesh.mesh
	if mesh == null or mesh.get_surface_count() == 0:
		return ""
	var parts := PackedStringArray([node.get_class()])
	for i in mesh.get_surface_count():
		var material := node.material_override
		if material == null:
			material = mesh.surface_get_material(i)
		var shaded: Resource = material
		if material is ShaderMaterial:
			shaded = (material as ShaderMaterial).shader
		var format := 0
		if mesh is ArrayMesh:
			format = (mesh as ArrayMesh).surface_get_format(i)
		parts.append("%d:%d" % [shaded.get_instance_id() if shaded != null else 0, format])
	return "|".join(parts)


func _draw(camera: Camera3D, from: Transform3D) -> void:
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var size := _picture_size()
	if _viewport.size != size:
		_viewport.size = size
	_camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(camera.fov) * 0.5) * WIDER))
	_camera.keep_aspect = camera.keep_aspect
	_camera.near = camera.near
	_camera.far = MapScale.to_units(_settings.mirror_far_m)
	_camera.global_transform = from


func _picture_size() -> Vector2i:
	return Vector2i((get_viewport().get_visible_rect().size * _settings.mirror_scale).ceil())
