# gdlint: disable=max-public-methods,max-file-lines
class_name UnitView
extends Node3D
## Visual representation of a unit: primitive model, faction marker on the ground and a HUD
## label. Holds no game state – only unit_id and appearance.

## Durations match EventQueue.base_duration() so the burst speed estimate stays accurate
## (a move lasts MoveAnimation.duration(), i.e. EventQueue.move_seconds of its path).
## The wreck death's flash sits this far above the unit's feet and comes up this fast (s).
const FLASH_OFFSET := Vector3(0.0, 0.3, 0.0)
const FLASH_FADE_IN := 0.04
const HIT_DURATION := EventQueue.ATTACK_DURATION
const HIT_SHAKE := 0.12
const HIT_FLASH_ALPHA := 0.8
const DIE_DARKEN_DURATION := 0.25
const DIE_DARKEN_ALPHA := 0.6
const DIE_DURATION := EventQueue.DEATH_DURATION - DIE_DARKEN_DURATION
## Wreck death (TASK-065) uses the same total time as the plain death (EventQueue.DEATH_DURATION).
const WRECK_DURATION := EventQueue.DEATH_DURATION
## Marker design values (scene.js placeMarker / markerFill).
const RING_INNER := 0.6
const RING_OUTER := 0.72
const RING_OUTER_SELECTED := 0.8
const RING_LIFT := 0.035
const RING_ALPHA := 0.8
const RING_ALPHA_DONE := 0.45
const FILL_SCALE := 0.6
const FILL_LIFT := 0.03
const FILL_ALPHA := 0.06
const FILL_ALPHA_HOVERED := 0.2
const FILL_ALPHA_SELECTED := 0.32
const RING_SEGMENTS := 5
## Instance transparency of a carried unit (55 % opacity).
const GHOST_TRANSPARENCY := 0.45
const FILL_SUBDIVISIONS := 4
## Whether the selected unit's hex shows its ring and fill. Temporarily off (human 2026-12-05):
## the selected unit is marked only by its label; the other units keep their hex markers.
const SELECTED_HEX_MARKER := false

## One unlit white material shared by every hit flash (events play one at a time).
static var _flash_material: StandardMaterial3D

## Graphics quality switches (GraphicsQuality.features), set by BattleController before use.
var quality: Dictionary = {}
## The battle's shared effect pools (TASK-233, set by BattleController before setup; null = the
## view owns its own light / emitters, as the tests and the catalog do).
var light_pool: FireLightPool
var motion_pool: MotionFxPool
## Vehicle-level battle (TASK-293, set by BattleController before setup; null = company level): the
## damage look of the unit, see UnitCondition.
var condition: UnitCondition
## (x: float, z: float) -> Terrain.Type under a point, set by BattleController (dust colour).
var terrain_at: Callable
## (x: float, z: float) -> height of the ground the player sees, set by BattleController on ULTRA:
## the unit stands on it with its own wheels and feet (UnitFooting), not on the hex-sized slope.
var footing: Callable
var on_step := Callable()  # called after every step of a move
var unit_id: int
## The unit's definition id (e.g. &"homar_k"): the model and the salvo profile (SalvoTiming).
var definition_id: StringName
## The unit is there but the player may not know it (the enemy during the deployment phase): no
## label, no damage smoke, nothing to pick. Set before setup(); reveal() ends it. The owner hides
## the node itself (`visible`) once the renderer is warm.
var concealed := false

var _pivot: Node3D  # holds the model; shaken on hit
var _meshes: Array[MeshInstance3D] = []
var _model_box := AABB()  # the model's visible meshes in _pivot space (the marker clears it)
var _death_material: StandardMaterial3D
var _ghost_material: StandardMaterial3D
## The hit flash or death fade being shown (null = none): an overlay pass on the separate parts,
## the `overlay` instance uniform on the merged meshes (ModelMerge), whose detached parts an overlay
## pass would draw as ghosts.
var _overlay: StandardMaterial3D
var _label: UnitLabel
var _ring := MeshInstance3D.new()
var _fill := MeshInstance3D.new()
## A model of a company group other than its lead: no hex marker, no label (hide_markers).
var _marker_hidden := false
var _unit: Unit  # kept for reveal() while concealed
var _is_ghost := false
var _ring_material := _marker_material()
var _fill_material := _marker_material(false)
var _ground_height: Callable
var _marker_origin := Vector3.INF  # where the marker geometry was last built
var _marker_selected := false  # selected state the ring geometry was built for
var _ring_thin := 1.0  # share of the ring band's width kept close up (_thin_ring)
var _owner_color := Color.WHITE
var _selected := false
var _hovered := false
var _done := false
var _move_tween: Tween
var _move_points := PackedVector3Array()  # world points of the running move
var _move_elapsed := 0.0
var _move_duration := 0.0
var _move_start_yaw := 0.0  # heading when a steered (wheeled) move began
var _move_plan := {}  # HeavyMove.plan of a vehicle's running move
var _move_height: Callable  # (x, z) -> ground height the unit walks on
var _model: Node3D  # the "Model" node locomotion poses
var _fx: MotionFx  # dust and exhaust of a driving vehicle; null without particles
var _is_tracked := false  # pivots in place before driving (HeavyMove)
var _is_vehicle := false  # uses wheel / hull locomotion (UnitModels.is_vehicle)
var _footing: UnitFooting  # null without `footing`
var _wheel_distance := 0.0  # accumulated across moves, never reset
var _hit_tween: Tween
var _hp := 0  # the HP the label shows (events play in order: the HP before the next hit)
var _max_hp := 0
var _dying := false
var _burn_meshes: Array[MeshInstance3D] = []  # camo-shaded parts that burn black (wreck death)
var _turret: Node3D
var _turret_rest := Transform3D.IDENTITY
var _death_flash: OmniLight3D  # only without a light_pool
var _launcher_pose := Vector2.ZERO  # last set_launcher_pose (traverse, elevation)


## `faction` is the owner's faction (colours; null = neutral); `ground_height` is a Callable
## (x: float, z: float) -> float for draping the marker; `hud_root` receives the unit's label.
func setup(
	unit: Unit,
	faction: FactionDefinition,
	world_position: Vector3,
	hud_root: Control,
	ground_height: Callable
) -> void:
	unit_id = unit.id
	definition_id = unit.definition.id
	position = world_position
	_ground_height = ground_height
	_owner_color = UiPalette.color_of(faction)
	_max_hp = unit.definition.element_hp if condition != null else unit.definition.max_hp
	_hp = unit.hp

	_pivot = Node3D.new()
	_pivot.name = "Body"
	add_child(_pivot)
	var model_id := unit.definition.id
	var model := UnitModels.build(model_id, unit.owner_id, faction, unit.id)
	# Facing lives on the pivot so moves can turn the whole model (TASK-022).
	_pivot.rotation.y = model.rotation.y
	model.rotation.y = 0.0
	_pivot.add_child(model)
	_model = model.get_node("Model")
	_is_vehicle = UnitModels.is_vehicle(unit.definition)
	_is_tracked = UnitModels.is_tracked(unit.definition)
	if footing.is_valid():
		_footing = UnitFooting.new(footing, _model, _pivot, _is_vehicle)
		position = _ground_point(position)
	_apply_rest_pose()
	_collect_meshes(_pivot)
	_model_box = _measure_model()
	if quality.get("particles", false) and MotionEffects.emits(unit.definition.unit_class):
		_fx = MotionFx.new()
		var wind := Wind.DIRECTION.normalized() * Wind.strength()
		_fx.setup(model, _model, unit.definition.unit_class, wind, motion_pool)

	for marker: MeshInstance3D in [_ring, _fill]:
		marker.top_level = true  # vertices are in world space
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(marker)
	_ring.material_override = _ring_material
	_fill.material_override = _fill_material

	_label = UnitLabel.new()
	hud_root.add_child(_label)
	hud_root.move_child(_label, 0)  # below the other HUD panels
	_label.setup(
		tr(unit.definition.short_name), _owner_color, _hp, _max_hp, unit.definition.unit_class
	)
	_refresh_markers()
	_update_label()
	if concealed:
		_unit = unit
	else:
		_setup_condition(unit)


func _setup_condition(unit: Unit) -> void:
	if condition != null:
		var c := _model_box.get_center()
		var top := Vector3(c.x, _model_box.end.y, c.z) if _model_box.has_volume() else Vector3.INF
		condition.setup(self, _model, unit, top, unit.hp)


func _process(_delta: float) -> void:
	if _dying:
		return
	if _ring.visible and global_position != _marker_origin:
		_rebuild_marker_geometry()  # the unit is sliding: keep the marker on the ground
	_update_label()


## The player may see the unit from now on.
func reveal() -> void:
	if not concealed:
		return
	concealed = false
	visible = true
	_setup_condition(_unit)
	_unit = null
	_update_label()


## Ghost look while the player carries the unit to a new place (README §10): see-through, tinted
## `tint` when its place is not legal (alpha 0 = no tint), without a marker and not to be picked.
func set_ghost(on: bool, tint := Color(0, 0, 0, 0)) -> void:
	if on != _is_ghost:
		_is_ghost = on
		_marker_hidden = on
		_set_markers_visible(not on)
		for instance in _meshes:
			instance.transparency = GHOST_TRANSPARENCY if on else 0.0
	if on and _ghost_material == null:
		_ghost_material = StandardMaterial3D.new()
		_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if on and tint.a > 0.0:
		_ghost_material.albedo_color = tint
		_set_overlay(_ghost_material)
	elif _overlay == _ghost_material:
		_set_overlay(null)


## Stands the unit at world point `at` (its feet) with heading `yaw`, at once.
func set_place(at: Vector3, yaw: float) -> void:
	_finish_move()
	position = at
	set_facing_yaw(yaw)
	if _ring.visible:
		_rebuild_marker_geometry()
	_update_label()


## Re-places the HUD label after a camera jump while _process is off (screenshot tool).
func refresh_label() -> void:
	_update_label()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _fx != null:
		_fx.end()  # a pooled vehicle gives its emitter set back, in or outside the tree


func _exit_tree() -> void:
	if light_pool != null and is_instance_valid(light_pool):
		light_pool.remove_source(get_instance_id())
	if _label != null and is_instance_valid(_label):
		_label.queue_free()


## Walks the unit along `world_points` (the first one being where it stands) at a constant speed
## through every corner (MoveAnimation), turning to face each segment; it keeps the last heading.
## `ground_height` is a Callable (x, z) -> float the unit's feet follow (the terrain surface). The
## marker is hidden on the way and reappears at the destination. Returns the tween (the caller may
## scale its speed and wait for `finished`), or null when nothing is animated.
func move_along(world_points: PackedVector3Array, ground_height: Callable) -> Tween:
	if _dying or world_points.is_empty():
		return null
	_finish_move()
	_move_points = world_points
	_move_height = ground_height
	_move_elapsed = 0.0
	_move_start_yaw = _pivot.rotation.y
	_set_markers_visible(false)
	if _fx != null:
		_fx.begin()
	_move_tween = create_tween()
	# The tween drives `elapsed`; its speed scale (burst speed) therefore also speeds up turning.
	_move_plan = HeavyMove.plan(world_points, _pivot.rotation.y) if _is_tracked else {}
	_move_duration = (
		_move_plan["duration"] if _is_tracked else MoveAnimation.duration(world_points)
	)
	_move_tween.tween_method(_step_move, 0.0, _move_duration, _move_duration)
	_move_tween.tween_callback(_end_move)
	return _move_tween


func _step_move(elapsed: float) -> void:
	var dt := maxf(0.0, elapsed - _move_elapsed)
	_move_elapsed = elapsed
	if _is_tracked:
		_step_heavy(elapsed, dt)
		return
	# Path time runs slower at the start and end: the unit accelerates and brakes.
	var accel := MoveAnimation.WHEELED_ACCEL_TIME if _is_vehicle else MoveAnimation.ACCEL_TIME
	var path_time := MoveAnimation.path_time(elapsed, _move_duration, accel)
	var p := _ground_point(MoveAnimation.sample(_move_points, path_time))
	var target := MoveAnimation.segment_target(_move_points, path_time)
	var heading_error := 0.0
	if _is_vehicle and _move_points.size() > 1:
		# Steered: the heading follows the path; the starting error fades while it pulls out.
		var along := MoveAnimation.steered_yaw(_move_points, path_time)
		var fade := 1.0 - smoothstep(0.0, MoveAnimation.WHEELED_STEER_IN, elapsed)
		var start_error := MoveAnimation.wrap_angle(_move_start_yaw - along)
		heading_error = start_error * fade
		_pivot.rotation.y = along + heading_error
	elif Vector2(target.x - p.x, target.z - p.z).length_squared() > 0.000001:
		var yaw := MoveAnimation.facing_yaw(p, target)
		_pivot.rotation.y = MoveAnimation.turn_towards(_pivot.rotation.y, yaw, dt)
	if _fx != null and dt > 0.0:
		var speed := Vector2(p.x - position.x, p.z - position.z).length() / dt
		var terrain: int = terrain_at.call(p.x, p.z) if terrain_at.is_valid() else 0
		_fx.update(elapsed, speed, heading_error, terrain)
	position = p
	var ramp := accel if _is_vehicle else Locomotion.ENVELOPE_RAMP
	_pose_moving(path_time, Locomotion.envelope(elapsed, _move_duration, ramp))


## A vehicle pivots in place to each new heading, then drives the straight run (HeavyMove).
func _step_heavy(elapsed: float, dt: float) -> void:
	var pose := HeavyMove.pose(_move_plan, elapsed)
	var p := _ground_point(MoveAnimation.sample(_move_points, pose["path_time"]))
	_pivot.rotation.y = pose["yaw"]
	if _fx != null and dt > 0.0:
		var speed := Vector2(p.x - position.x, p.z - position.z).length() / dt
		var terrain: int = terrain_at.call(p.x, p.z) if terrain_at.is_valid() else 0
		_fx.update(elapsed, speed, pose["turn_left"], terrain)
	position = p
	var env := 0.0
	if pose["driving"]:
		env = Locomotion.envelope(
			pose["run_t"], pose["run_duration"], MoveAnimation.HEAVY_ACCEL_TIME
		)
	_pose_moving(pose["path_time"], env)


## Dust and exhaust of a vehicle driving on the spot (the unit catalog's Drive): `speed` world units
## per second, `since_start` seconds after it pulled away; a speed of 0 switches them off. No-op
## without particles or for a class that raises none.
func drive_effects(since_start: float, speed: float) -> void:
	if _fx == null:
		return
	if speed <= 0.0:
		_fx.end()
		return
	_fx.begin()
	_fx.update(since_start, speed, 0.0, Terrain.Type.PLAINS)


func _ground_point(p: Vector3) -> Vector3:
	if _footing != null:
		p = _footing.point(p, _pivot.rotation.y)
	elif _move_height.is_valid():
		p.y = _move_height.call(p.x, p.z)
	return p


## Locomotion pose for the path time reached (distance and envelope derive from the move's
## animation time only, so the burst speed scale applies automatically).
func _pose_moving(path_time: float, env: float) -> void:
	var distance := MoveAnimation.travelled(_move_points, path_time)
	if _is_vehicle:
		UnitModels.pose_tank(_model, _wheel_distance + distance, env, _slope())
	else:
		UnitModels.pose_infantry(_model, distance, env, true, _soldier_steps())
	if on_step.is_valid():
		on_step.call()


## Rest pose: no bob / sway / lean, kneelers kneel, vehicle hull follows the slope at its tile.
func _apply_rest_pose() -> void:
	if _is_vehicle:
		UnitModels.pose_tank(_model, _wheel_distance, 0.0, _slope())
	else:
		UnitModels.pose_infantry(_model, 0.0, 0.0, false, _soldier_steps())


## The lean of the hull on the ground (Locomotion.slope_tilt).
func _slope() -> Vector2:
	if _footing != null:
		return _footing.slope(position, _pivot.rotation.y)
	return Locomotion.slope_tilt(_ground_height, position, _pivot.rotation.y)


func _soldier_steps() -> PackedFloat32Array:
	return UnitFooting.steps_of(_footing, position, _pivot.rotation.y)


## The model's box before any turn (x: length, z: width; world units).
func model_box() -> AABB:
	return _model_box


## The ground under a unit at rest changed (a crater of the damage field, TASK-238): it stands
## on `ground_height` (x, z) -> height again; a moving or dying unit is left alone (its move
## follows the ground itself).
func settle(ground_height: Callable) -> void:
	if not _move_points.is_empty() or _dying:
		return
	if _footing != null:
		position = _ground_point(position)
	else:
		position.y = ground_height.call(position.x, position.z)
	_apply_rest_pose()


## Arrival: snap to the last point, keep the facing, show the marker there.
func _end_move() -> void:
	if _fx != null:
		_fx.end()
	if not _move_points.is_empty():
		var last := _move_points[_move_points.size() - 1]
		if MoveAnimation.length_of(_move_points) > 0.0:
			# The heading of the core (Unit.facing): a squad is still turning after a short last
			# leg.
			_pivot.rotation.y = MoveAnimation.steered_yaw(_move_points, INF)
		position = _ground_point(last)
		_wheel_distance += MoveAnimation.travelled(
			_move_points, MoveAnimation.duration(_move_points)
		)
	_move_points = PackedVector3Array()
	_apply_rest_pose()
	if not _dying:
		_set_markers_visible(true)


## Stops a running move and puts the unit at its destination.
func _finish_move() -> void:
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
		_end_move()
	_move_tween = null


## For a model of a company group that is not its lead (TASK-136 draws one marker per unit; the
## frame suite's stress battle, BattleController.debug_stress): no hex marker and no label, ever.
func hide_markers() -> void:
	_marker_hidden = true
	_set_markers_visible(false)
	_label.visible = false


func _set_markers_visible(markers_visible: bool) -> void:
	markers_visible = markers_visible and not _marker_hidden
	markers_visible = markers_visible and (SELECTED_HEX_MARKER or not _selected)
	_ring.visible = markers_visible
	_fill.visible = markers_visible
	if markers_visible and global_position != _marker_origin:
		_rebuild_marker_geometry()


## World positions of the launch tubes (the "Mouth" nodes under the model's "Pod"), or empty
## for units without a launcher.
func launch_points() -> Array[Vector3]:
	var points: Array[Vector3] = []
	for mouth in _mouths():
		points.append(UnitModels.world_transform(mouth).origin)
	return points


## Launch direction of each tube in launch_points() order: the pod's world +X (the tube axis),
## normalised; empty without tubes.
func launch_directions() -> Array[Vector3]:
	var directions: Array[Vector3] = []
	var mouths := _mouths()
	if mouths.is_empty():
		return directions
	var axis := UnitModels.world_transform(UnitModels.launcher_pod(_model)).basis.x.normalized()
	for mouth in mouths:
		directions.append(axis)
	return directions


func _mouths() -> Array[Node3D]:
	var mouths: Array[Node3D] = []
	var pod := UnitModels.launcher_pod(_model)
	if pod != null:
		for child in pod.get_children():
			if (child as Node3D) != null and child.name.begins_with("Mouth"):
				mouths.append(child as Node3D)
	return mouths


## Yaw (pivot rotation.y) that makes the model face the world point `target`.
func yaw_towards(target: Vector3) -> float:
	return MoveAnimation.facing_yaw(global_position, target)


## Whether the launcher turns and elevates before a volley (instead of the whole vehicle turning).
func has_launcher() -> bool:
	return UnitModels.has_launcher(_model)


## How the launcher points at the world point `target` from the current facing: x = body yaw
## change (non-zero only for a limited traverse), y = turntable angle (see UnitModels.launcher_aim).
func launcher_aim_towards(target: Vector3) -> Vector2:
	return UnitModels.launcher_aim(_model, facing_yaw(), yaw_towards(target))


## Whether the launcher's traverse is limited (the vehicle may have to turn first).
func launcher_limited() -> bool:
	return UnitModels.launcher_limited(_model)


## Elevation (rad) the launcher fires at.
func launcher_elevation() -> float:
	return UnitModels.launcher_elevation(_model)


func set_launcher_pose(traverse: float, elevation: float) -> void:
	_launcher_pose = Vector2(traverse, elevation)
	if not _dying:
		UnitModels.pose_launcher(_model, traverse, elevation)


## Recoil of the pod (TASK-074): the last set_launcher_pose with `offset` (rad) added to the
## elevation; 0 restores that pose exactly.
func set_launcher_jolt(offset: float) -> void:
	if not _dying:
		UnitModels.pose_launcher(_model, _launcher_pose.x, _launcher_pose.y + offset)


## Whether the turret turns and the gun elevates before a direct-fire attack.
func has_turret() -> bool:
	return UnitModels.has_turret(_model)


## Slot of the anti-tank launcher gunner of a squad model, -1 without one (TASK-188b).
func at_slot() -> int:
	return UnitModels.at_slot(_model)


## World muzzle of the anti-tank launcher; the view's origin without one.
func at_muzzle_point() -> Vector3:
	var muzzle := UnitModels.at_muzzle_of(_model, UnitModels.at_slot(_model))
	return UnitModels.world_transform(muzzle).origin if muzzle != null else global_position


## World rifle muzzles of the squad's soldiers without slot `skip` (empty for a non-squad model).
func squad_muzzles(skip := -1) -> Array[Vector3]:
	return UnitModels.squad_muzzles(_model, skip)


## Whether the gun recoils and flashes when it fires (TASK-048).
func has_gun_recoil() -> bool:
	return UnitModels.has_gun_recoil(_model)


## Slides the barrel back by `t` (0..1) of its recoil stroke; 0 is the built pose.
func set_gun_recoil(t: float) -> void:
	if not _dying:
		UnitModels.pose_recoil(_model, t)


## World position of the muzzle (`Turret/Gun/Muzzle`); without one, 0.15 above the view origin.
func muzzle_point() -> Vector3:
	var muzzle := _model.get_node_or_null("Turret/Gun/Muzzle") as Node3D
	if muzzle == null:
		return global_position + Vector3(0.0, 0.15, 0.0)
	return muzzle.global_position


## World direction the gun points along (the Gun's +X, normalised); the view's facing without a gun.
func bore_direction() -> Vector3:
	var gun := _model.get_node_or_null("Turret/Gun") as Node3D
	if gun == null:
		return global_transform.basis.x.normalized()
	return gun.global_transform.basis.x.normalized()


## How the turret points at the world point `target` from the current facing: x = body yaw change
## (non-zero only for a limited traverse), y = turret angle (see UnitModels.turret_aim).
func turret_aim_towards(target: Vector3) -> Vector2:
	return UnitModels.turret_aim(_model, facing_yaw(), yaw_towards(target))


## Whether the turret's traverse is limited (the vehicle may have to turn first).
func turret_limited() -> bool:
	return UnitModels.turret_limited(_model)


## Gun elevation (rad) towards the world point `target` from the gun hinge, within the limits.
func gun_elevation_towards(target: Vector3) -> float:
	var gun := _model.get_node_or_null("Turret/Gun") as Node3D
	if gun == null:
		return 0.0
	return UnitModels.gun_elevation(_model, gun.global_position, target)


## `angle` (rad) limited to the gun's elevation range.
func clamp_gun_elevation(angle: float) -> float:
	return UnitModels.clamp_gun_elevation(_model, angle)


## Poses the turret (about Y) and the gun (elevation) relative to their built pose.
func set_turret_pose(traverse: float, elevation: float) -> void:
	if not _dying:
		UnitModels.pose_turret(_model, traverse, elevation)


## Whether the vehicle lowers jacks / closes shields before a volley.
func has_deployables() -> bool:
	return UnitModels.has_deployables(_model)


## Deploy step pose: 0 = stowed, 1 = jacks down and shields closed.
func set_deploy_pose(t: float) -> void:
	if not _dying:
		UnitModels.pose_deployables(_model, t)


func facing_yaw() -> float:
	return _pivot.rotation.y


## The "Model" node that locomotion and the mechanisms pose (the catalog poses it directly).
func model() -> Node3D:
	return _model


func set_facing_yaw(yaw: float) -> void:
	if not _dying:
		_pivot.rotation.y = yaw
		if _footing != null and _move_points.is_empty():
			position = _ground_point(position)
		_apply_rest_pose()  # slope tilt depends on the heading


## The HP the label shows right now.
func shown_hp() -> int:
	return _hp


## Shows `hp` on the label without the hit reaction (a rocket salvo's HP steps, TASK-074).
func set_shown_hp(hp: int, max_hp := -1) -> void:
	if _dying:
		return
	_hp = hp
	if max_hp >= 0:
		_max_hp = max_hp
	_label.set_hp(hp, _max_hp)
	if condition != null:
		condition.show(hp)


## Short "got hit" reaction: sideways shake of the model plus a white flash, then the new HP.
## Returns the tween, or null when nothing is animated.
func play_hit(hp: int) -> Tween:
	if _dying:
		return null
	_reset_hit()
	_hp = hp
	_label.set_hp(hp, _max_hp)
	if condition != null:
		condition.show(hp)
	var flash := _get_flash_material()
	_set_overlay(flash)
	_set_alpha(flash, 0.0)
	var step := HIT_DURATION / 4.0
	_hit_tween = create_tween()
	_hit_tween.tween_property(_pivot, "position:x", HIT_SHAKE, step)
	_hit_tween.parallel().tween_method(_set_flash_alpha, 0.0, HIT_FLASH_ALPHA, step)
	_hit_tween.tween_property(_pivot, "position:x", -HIT_SHAKE, step * 2.0)
	_hit_tween.parallel().tween_method(_set_flash_alpha, HIT_FLASH_ALPHA, 0.0, step * 3.0)
	_hit_tween.tween_property(_pivot, "position:x", 0.0, step)
	_hit_tween.tween_callback(_set_overlay.bind(null))
	return _hit_tween


## Death animation: darkens and shrinks the unit, then frees the node (queue_free is deferred,
## so the returned tween still emits `finished`). Marker and label go away at once.
## A vehicle with a valid `on_wreck` Callable (UnitView -> void) instead flashes, burns black and
## twists its turret over the same time, then calls `on_wreck` (which takes the body, see
## take_body) before the node is freed. Returns null if the unit is already dying.
func play_death(on_wreck := Callable()) -> Tween:
	if _dying:
		return null
	_begin_death()
	if condition != null:
		condition.die()  # damage smoke off; a wreck's own smoke takes over
	if on_wreck.is_valid() and _is_vehicle:
		return _play_wreck_death(on_wreck)
	_death_material = StandardMaterial3D.new()
	_death_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_death_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_death_material.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	_set_overlay(_death_material)
	var tween := create_tween()
	tween.tween_method(_set_death_alpha, 0.0, DIE_DARKEN_ALPHA, DIE_DARKEN_DURATION)
	var shrink := tween.tween_property(self, "scale", Vector3.ONE * 0.01, DIE_DURATION)
	shrink.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)
	return tween


func _begin_death() -> void:
	_dying = true
	# Defensive: a unit may die while its move tween is still running – snap to its target.
	_finish_move()
	_reset_hit()
	_ring.queue_free()
	_fill.queue_free()
	_label.queue_free()


## Prepares the wreck death: the burn targets, the turret pose to start from, the flash and the
## fire burst. `set_wreck_time` then plays it.
func _play_wreck_death(on_wreck: Callable) -> Tween:
	_prepare_wreck_death()
	var tween := create_tween()
	tween.tween_method(set_wreck_time, 0.0, WRECK_DURATION, WRECK_DURATION)
	tween.tween_callback(
		func() -> void:
			on_wreck.call(self)
			queue_free()
	)
	return tween


func _prepare_wreck_death() -> void:
	_burn_meshes.clear()
	_collect_camo_meshes(_pivot)
	_turret = _model.get_node_or_null("Turret") as Node3D
	if _turret != null:
		_turret_rest = _turret.transform
	if light_pool != null:
		_publish_flash(WreckPlan.FLASH_ENERGY)
	else:
		_death_flash = OmniLight3D.new()
		_death_flash.light_color = WreckPlan.FLASH_COLOR
		_death_flash.omni_range = WreckPlan.FLASH_RANGE
		_death_flash.light_energy = WreckPlan.FLASH_ENERGY
		_death_flash.shadow_enabled = false
		_death_flash.position = FLASH_OFFSET
		add_child(_death_flash)
	if quality.get("particles", false):
		_add_death_burst()


## The death flash is a source of the shared FireLightPool (the pool decides who gets a light).
func _publish_flash(energy: float) -> void:
	var at := to_global(FLASH_OFFSET) if is_inside_tree() else position + FLASH_OFFSET
	light_pool.set_source(
		get_instance_id(), at, energy, WreckPlan.FLASH_COLOR, WreckPlan.FLASH_RANGE, FLASH_FADE_IN
	)


func _add_death_burst() -> void:
	var burst := (
		ParticleFx
		. emitter(
			{
				"lifetime": 0.8,
				"max_particles": WreckPlan.BURST_PARTICLES,
				"direction": Vector3.UP,
				"spread": 70.0,
				"velocity_min": 0.4,
				"velocity_max": 1.4,
				"gravity": Vector3(0.0, 0.3, 0.0),
				"damping": 1.0,
				"size_start": 0.15,
				"size_end": 0.6,
				"alpha": 0.9,
				"tint": Color("e0803a"),
			}
		)
	)
	burst.name = "DeathBurst"
	burst.position = Vector3(0.0, 0.3, 0.0)
	burst.one_shot = true
	burst.explosiveness = 1.0
	add_child(burst)
	burst.amount_ratio = 1.0
	burst.emitting = true


## Poses the wreck death `t` seconds in (0..WRECK_DURATION): flash, burnt hull, turret knocked
## askew. Public so tests can jump to any moment.
func set_wreck_time(t: float) -> void:
	var burnt := WreckPlan.burnt_at(t)
	for mesh in _burn_meshes:
		mesh.set_instance_shader_parameter(&"burnt", burnt)
	if _death_flash != null:
		_death_flash.light_energy = WreckPlan.flash_energy(t)
	elif light_pool != null:
		if t >= WreckPlan.FLASH_DURATION:
			light_pool.remove_source(get_instance_id())
		else:
			_publish_flash(WreckPlan.flash_energy(t))
	if _turret != null:
		var p := WreckPlan.turret_progress(t)
		var twist := Basis(Vector3.UP, WreckPlan.turret_yaw(unit_id) * p)
		var tilt := Basis(Vector3.BACK, WreckPlan.turret_tilt(unit_id) * p)
		_turret.transform = Transform3D(
			twist * tilt * _turret_rest.basis,
			_turret_rest.origin + Vector3.UP * WreckPlan.TURRET_LIFT * p
		)
		ModelMerge.sync(_model)
	if t >= WreckPlan.TURRET_END:
		UnitModels.pose_launcher(_model, 0.0, 0.0)  # launcher pods drop to their stowed pose
		UnitModels.pose_deployables(_model, 0.0)


## Starts a wreck death without a tween (tests): everything `play_death` sets up before the clock.
func begin_wreck_death() -> void:
	_begin_death()
	_prepare_wreck_death()


## The model pivot, detached from this view with its local transform kept: a WreckView adopts it
## when the unit's death animation ends. Null if already taken.
func take_body() -> Node3D:
	if _pivot == null or _pivot.get_parent() != self:
		return null
	var body := _pivot
	remove_child(body)
	_meshes.clear()
	_overlay = null
	return body


func _collect_camo_meshes(node: Node) -> void:
	for child in node.get_children():
		var instance := child as MeshInstance3D
		if instance != null:
			var shader := instance.material_override as ShaderMaterial
			if (
				shader != null
				and (shader.shader == ModelParts.CAMO_SHADER or ModelMerge.is_paint(shader))
			):
				_burn_meshes.append(instance)
		_collect_camo_meshes(child)


## Stops a running hit reaction and leaves no flash behind (the flash material is shared).
func _reset_hit() -> void:
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	_pivot.position.x = 0.0
	_set_flash_alpha(0.0)
	_set_overlay(null)


func set_selected(selected: bool) -> void:
	if _dying or selected == _selected:
		return
	_selected = selected
	_refresh_markers()


func set_hovered(hovered: bool) -> void:
	if _dying or hovered == _hovered:
		return
	_hovered = hovered
	_refresh_markers()


## `done`: the unit has nothing left to do on its owner's turn (dims ring and label).
func set_done(done: bool) -> void:
	if _dying or done == _done:
		return
	_done = done
	_refresh_markers()
	_label.set_done(done)


func _collect_meshes(node: Node) -> void:
	for child in node.get_children():
		var instance := child as MeshInstance3D
		if instance != null:
			_meshes.append(instance)
		_collect_meshes(child)


func _set_overlay(material: StandardMaterial3D) -> void:
	_overlay = material
	for instance in _meshes:
		if not ModelMerge.is_paint(instance.material_override):
			instance.material_overlay = material
	_tint_merged()


## Passes the overlay's colour and share to the merged meshes (linear, as the shader blends).
func _tint_merged() -> void:
	var tint := Color(0.0, 0.0, 0.0, 0.0)
	if _overlay != null:
		var color := _overlay.albedo_color
		tint = color.srgb_to_linear()
		tint.a = color.a
	for instance in _meshes:
		if ModelMerge.is_paint(instance.material_override):
			instance.set_instance_shader_parameter(&"overlay", tint)


static func _get_flash_material() -> StandardMaterial3D:
	if _flash_material == null:
		_flash_material = StandardMaterial3D.new()
		_flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flash_material.albedo_color = Color(1.0, 1.0, 1.0, 0.0)
	return _flash_material


static func _set_alpha(material: StandardMaterial3D, alpha: float) -> void:
	material.albedo_color.a = alpha


func _set_flash_alpha(alpha: float) -> void:
	_set_alpha(_get_flash_material(), alpha)
	if _overlay == _flash_material:
		_tint_merged()


func _set_death_alpha(alpha: float) -> void:
	_set_alpha(_death_material, alpha)
	if _overlay == _death_material:
		_tint_merged()


## The marker is anchored above the unit's ground point (its feet: tile centre at terrain height,
## or the terrain under it while it moves), lifted above the model's screen box when the camera is
## close enough for the model to reach past it (UnitLabel.anchor), so it never covers the model.
func _update_label() -> void:
	var camera := _camera()
	_apply_size_floor(camera)
	if _marker_hidden or concealed:
		_label.visible = false
		return
	_label.place(camera, ground_point(), model_top(camera))


## Grows the model when it would project too small to see (ModelSizeFloor); 1:1 close up.
func _apply_size_floor(camera: Camera3D) -> void:
	_thin_ring(camera)
	if _pivot == null or _pivot.get_parent() != self:
		return
	var length := ModelSizeFloor.length_of(_model_box)
	_pivot.scale = Vector3.ONE * ModelSizeFloor.boost_for(camera, ground_point(), length)


## Thins the hex ring's band when the camera is closer than 3 units (TASK-137,
## OverlayGeometry.ring_band_scale): the ring stays hex-sized; rebuilt only when the step changes.
func _thin_ring(camera: Camera3D) -> void:
	if camera == null or _ring == null or not _ring.visible:
		return
	var height := camera.get_viewport().get_visible_rect().size.y
	var distance := camera.global_position.distance_to(ground_point())
	var band := RING_OUTER - RING_INNER
	var thin := OverlayGeometry.ring_band_scale(distance, camera.fov, height, band)
	if not is_equal_approx(thin, _ring_thin):
		_ring_thin = thin
		_rebuild_marker_geometry()


## Bounding box (in the Body pivot's space) of the model's meshes visible at setup.
func _measure_model() -> AABB:
	var box := AABB()
	var first := true
	for instance in _meshes:
		if instance.mesh == null or not instance.visible:
			continue
		var xform := Transform3D.IDENTITY
		var node: Node3D = instance
		while node != null and node != _pivot:
			xform = node.transform * xform
			node = node.get_parent() as Node3D
		var part := xform * instance.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


## Topmost screen row of the model's box seen by `camera` (its corners in front of the camera),
## or INF without a camera or model.
func model_top(camera: Camera3D) -> float:
	if camera == null or not _model_box.has_volume():
		return INF
	var xform := _pivot.global_transform if is_inside_tree() else transform * _pivot.transform
	var top := INF
	for i in 8:
		var corner := xform * _model_box.get_endpoint(i)
		if not camera.is_position_behind(corner):
			top = minf(top, camera.unproject_position(corner).y)
	return top


## The point the marker is anchored at: the unit's feet on the terrain (its node origin).
func ground_point() -> Vector3:
	return _world_position()


func _camera() -> Camera3D:
	return get_viewport().get_camera_3d() if is_inside_tree() else null


## The unit's marker (HUD label); null once the unit is dying.
func label() -> UnitLabel:
	return _label if _label != null and is_instance_valid(_label) else null


## Distance (world units) from the active camera to the unit's ground point; INF without a camera.
## The group-drawing hook (CameraMath.draws_group, TASK-136) and the marker overlap order read it.
func distance_to_camera() -> float:
	var camera := _camera()
	return INF if camera == null else distance_from(camera.global_position)


## Distance (world units) from `point` (a camera position) to the unit's ground point.
func distance_from(point: Vector3) -> float:
	return point.distance_to(ground_point())


## The marker's unshifted screen rectangle this frame, or an empty Rect2 when it is not shown
## (dying, behind the camera, or hidden with the unit markers).
func marker_rect() -> Rect2:
	var camera := _camera()
	var tag := label()
	if _dying or tag == null or camera == null or camera.is_position_behind(ground_point()):
		return Rect2()
	if concealed or _marker_hidden:
		return Rect2()
	var ground := camera.unproject_position(ground_point())
	return tag.rect_at(UnitLabel.anchor(ground, model_top(camera)))


## Sets the marker's overlap shift (UnitLabel.overlap_shifts) and re-places it.
func set_marker_shift(pixels: float) -> void:
	var tag := label()
	if tag != null and not _dying:
		tag.shift = pixels
		_update_label()


## True when screen point `point` is on the marker as drawn (shift included).
func marker_hit(point: Vector2) -> bool:
	var tag := label()
	if _dying or tag == null or not tag.visible:
		return false
	return Rect2(tag.position, tag.size).has_point(point)


## Distance from `origin` along the ray (`direction` of length 1) to the model as drawn; INF when it
## misses or the unit is hidden or dying.
func model_hit(origin: Vector3, direction: Vector3) -> float:
	if _dying or concealed or _is_ghost or _pivot == null or not _model_box.has_volume():
		return INF
	var xform := _pivot.global_transform if is_inside_tree() else transform * _pivot.transform
	return BattleCursor.ray_box(origin, direction, _model_box, xform)


## global_position errors outside the tree (headless tests); the local position is the same there.
func _world_position() -> Vector3:
	return global_position if is_inside_tree() else position


## Alphas and ring width follow the selected / hovered / done state.
func _refresh_markers() -> void:
	var ring_alpha := RING_ALPHA_DONE if _done else RING_ALPHA
	GroundOverlay.set_color(_ring_material, Color(_owner_color, ring_alpha))
	var fill_alpha := FILL_ALPHA
	if _selected:
		fill_alpha = FILL_ALPHA_SELECTED
	elif _hovered:
		fill_alpha = FILL_ALPHA_HOVERED
	GroundOverlay.set_color(_fill_material, Color(_owner_color, fill_alpha))
	if _selected != _marker_selected or _marker_origin == Vector3.INF:
		_rebuild_marker_geometry()
	if not SELECTED_HEX_MARKER and _move_points.is_empty():
		_set_markers_visible(true)  # hides the selected unit's hex marker, shows the others


func _rebuild_marker_geometry() -> void:
	var center := _world_position()
	_marker_origin = center
	_marker_selected = _selected
	var c2 := Vector2(center.x, center.z)
	var outer := RING_OUTER_SELECTED if _selected else RING_OUTER
	outer = RING_INNER + (outer - RING_INNER) * _ring_thin
	var ring := OverlayGeometry.hex_ring(c2, RING_INNER, outer, RING_SEGMENTS)
	var fill := OverlayGeometry.hex_patch(c2, FILL_SCALE, FILL_SUBDIVISIONS)
	_ring.mesh = OverlayGeometry.draped_mesh(ring, _ground_height, RING_LIFT, center.y)
	_fill.mesh = OverlayGeometry.draped_mesh(fill, _ground_height, FILL_LIFT, center.y)


static func _marker_material(pulled := true) -> ShaderMaterial:
	return GroundOverlay.material(Color(1, 1, 1, 0), pulled)
