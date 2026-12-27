class_name UnitModels
extends RefCounted
## Registry of the unit miniatures: loads src/presentation/models/<unit_id>.gd (one file per
## unit, `static func build(faction) -> Node3D`), wraps the result in a root with facing and
## scale, and poses squads / vehicles. No mesh-building code here (see ModelParts).
## Models face +X and stand on y = 0 of their root.
## Every pose_* ends with ModelMerge.sync (the merged meshes follow the pivots); code that moves or
## hides a model's pivot itself calls it too.

## The model scale comes from VisualScale.unit_model_scale() (preset `current` = 1.3).
## 1 model unit = 10 m before that scale.
const Soldier := preload("res://src/presentation/models/parts/soldier.gd")
const METERS_PER_UNIT := 10.0
const MODEL_PATH := "res://src/presentation/models/%s.gd"
## Mobility of the units driven by vehicle locomotion (wheel spin, hull rocking, slope tilt)
## instead of a march.
const VEHICLE_MOBILITY: Array[StringName] = [&"wheeled", &"tracked"]
## Unit class whose attacks play as a rocket volley.
const VOLLEY_CLASS := &"mlrs"
## Unit class whose attacks play as a barrage of a few shells (barrel artillery).
const BARRAGE_CLASS := &"sp_artillery"
## Soldiers in a squad model (Soldier0..4) and wheel pivots a vehicle may have (Wheel0..19).
const SQUAD_SIZE := 5
## Model units per metre of a soldier at soldier scale 1 (models/parts/soldier.gd `M`).
const SOLDIER_METRE := 0.1
## Rifle muzzle in a Soldier node's local frame (x along the bore); the squads carry no muzzle
## marker on rifles, only the anti-tank launcher has one (TASK-188b).
const RIFLE_MUZZLE := Vector3(0.06, 0.115, 0.0)
const MAX_WHEELS := 20
## Params of the `launcher` mechanism a model doesn't declare (= the defaults in
## docs/design/units/mechanisms.json; a test keeps them equal).
const LAUNCHER_DEFAULTS := {"traverse_deg": "full", "max_elevation_deg": 40, "stowed": "rear"}
## Params of the `turret_traverse` mechanism a model doesn't declare (= the defaults in
## docs/design/units/mechanisms.json; a test keeps them equal).
const TURRET_DEFAULTS := {"traverse_deg": "full", "elevation_deg": [-8, 20]}
## Params of the `gun_recoil` mechanism a model doesn't declare (= the defaults in
## docs/design/units/mechanisms.json; a test keeps them equal).
const RECOIL_DEFAULTS := {"recoil_m": 0.5}
## Two traverse limits whose body turns differ by less than this (rad) count as a tie.
const TRAVERSE_TIE := 0.000001
## Hydraulic actuators a launcher may have (Actuator0.., see pose_launcher).
const MAX_ACTUATORS := 4
## Two-state parts that move in the deploy step before a volley (Stabiliser0.., BlastShield0..):
## contiguous direct children of the model, see pose_deployables.
const DEPLOYABLE_PREFIXES: Array[String] = ["Stabiliser", "BlastShield"]
const MAX_DEPLOYABLES := 8
## Label anchor height above the unit's feet for a model file without a LABEL_HEIGHT constant.
const DEFAULT_LABEL_HEIGHT := 0.5
## Range and resolution of `wear_seed` (the shader adds multiples of it to its noise coordinates).
const WEAR_SEED_RANGE := 64.0
const WEAR_SEED_STEPS := 4096


## Yaw of a model root: player 0 faces east (+X), player 1 faces west.
static func facing_yaw(owner_id: int) -> float:
	return 0.0 if owner_id == 0 else PI


## Whether the unit drives (wheeled or tracked) rather than marches, whatever its id.
static func is_vehicle(definition: UnitDefinition) -> bool:
	return definition != null and definition.mobility in VEHICLE_MOBILITY


## Whether the unit runs on tracks (pivots in place, see HeavyMove) rather than wheels.
static func is_tracked(definition: UnitDefinition) -> bool:
	return definition != null and definition.mobility == &"tracked"


## Whether the unit's attacks play as a rocket volley (every MLRS, whatever its id).
static func fires_volley(definition: UnitDefinition) -> bool:
	return definition != null and definition.unit_class == VOLLEY_CLASS


## Whether the unit's attacks play as a barrel-artillery barrage (every self-propelled gun).
static func fires_barrage(definition: UnitDefinition) -> bool:
	return definition != null and definition.unit_class == BARRAGE_CLASS


## Weathering seed of a unit (camo shader `wear_seed`): a view-local, deterministic hash of its id
## (same id -> same value, different ids differ), in [0, WEAR_SEED_RANGE).
static func wear_seed(unit_id: Variant) -> float:
	return float(str(unit_id).hash() % WEAR_SEED_STEPS) / WEAR_SEED_STEPS * WEAR_SEED_RANGE


## `faction` colours the model (null = neutral grey); `owner_id` only sets the facing. `unit_id`
## (the unit instance, any value with a stable string form) seeds the weathering so units of one
## type differ; without it the definition id is used.
static func build(
	definition_id: StringName, owner_id: int, faction: FactionDefinition, unit_id: Variant = null
) -> Node3D:
	var root := Node3D.new()
	root.rotation.y = facing_yaw(owner_id)
	var seed_key: Variant = definition_id if unit_id == null else unit_id
	var model := _build_model(definition_id, faction, wear_seed(seed_key))
	model.name = "Model"
	model.scale = Vector3.ONE * model_scale(definition_id)
	root.add_child(model)
	return root


## Scale of a unit's model: VisualScale.unit_model_scale(), or (TASK-110)
## the one that makes this model real-size (its own model units per metre, model_units_per_metre).
static func model_scale(definition_id: StringName) -> float:
	return 1.0 / (MapScale.metres_per_unit * model_units_per_metre(definition_id))


## Model units per real metre of a model built at scale 1: the model file's `K` (vehicles), its
## soldier scale times the soldier's metre factor (squads, SOLDIER_SCALE x 0.1), or the nominal
## VisualScale.NOMINAL_MODEL_UNITS_PER_METRE.
static func model_units_per_metre(definition_id: StringName) -> float:
	if has_model(definition_id):
		var script := load(MODEL_PATH % definition_id) as GDScript
		if script != null:
			var constants := script.get_script_constant_map()
			if constants.has(&"K"):
				return constants[&"K"]
			if constants.has(&"SOLDIER_SCALE"):
				return constants[&"SOLDIER_SCALE"] * SOLDIER_METRE
	return VisualScale.NOMINAL_MODEL_UNITS_PER_METRE


## Starts compiling the model scripts of `definition_ids` (and what they preload) on loader threads,
## so the later `load` in `build` finds them ready: the battle loading screen calls it before the
## map is built, and the compile overlaps with that.
static func request_scripts(definition_ids: Array) -> void:
	for id: StringName in definition_ids:
		var path: String = MODEL_PATH % id
		if ResourceLoader.exists(path):
			ResourceLoader.load_threaded_request(path)


## Whether a model file exists for the unit id.
static func has_model(definition_id: StringName) -> bool:
	return ResourceLoader.exists(MODEL_PATH % definition_id)


## Label anchor height above the unit's feet (world units): the model file's `LABEL_HEIGHT`,
## or DEFAULT_LABEL_HEIGHT when there is no model file or the constant is missing.
static func label_height(model_id: StringName) -> float:
	if has_model(model_id):
		var script := load(MODEL_PATH % model_id) as GDScript
		if script != null:
			return script.get_script_constant_map().get(&"LABEL_HEIGHT", DEFAULT_LABEL_HEIGHT)
	return DEFAULT_LABEL_HEIGHT


## The unit's own model (cached per unit and faction), or the magenta placeholder when there is
## no model file yet, so new units are playable before they are modelled.
static func _build_model(
	definition_id: StringName, faction: FactionDefinition, wear: float
) -> Node3D:
	if has_model(definition_id):
		var script := load(MODEL_PATH % definition_id) as GDScript
		if script != null:
			var faction_id: StringName = faction.id if faction != null else &""
			var model := ModelParts.cached(
				"%s:%s" % [definition_id, faction_id], Callable(script, "build").bind(faction), wear
			)
			if model != null:
				return model
	push_warning("UnitModels: no model for '%s', using a placeholder box" % definition_id)
	return ModelParts.placeholder()


## Root may be the built root or its "Model" child.
static func _model_of(node: Node3D) -> Node3D:
	var inner := node.get_node_or_null("Model") as Node3D
	return inner if inner != null else node


## The mechanisms the model declares (id -> params, copied from the unit's catalog entry by
## ModelParts.declare_mechanisms); empty for a model without metadata. Read-only.
static func mechanisms(model: Node3D) -> Dictionary:
	return _model_of(model).get_meta(&"mechanisms", {})


## Params of one declared mechanism; empty if the model doesn't declare it (or it has no params).
static func mechanism(model: Node3D, id: String) -> Dictionary:
	return mechanisms(model).get(id, {})


## Whether the model declares the mechanism.
static func has_mechanism(model: Node3D, id: String) -> bool:
	return mechanisms(model).has(id)


## Poses a squad: `moving` makes kneelers stand, the body bobs and the two leg pivots swing in
## opposite directions (no sway of body, arms or weapon); at env 0 / not moving every Rig and leg
## is exactly the identity transform.
static func pose_infantry(
	model: Node3D, distance: float, env: float, moving: bool, steps := PackedFloat32Array()
) -> void:
	var m := _model_of(model)
	for i in SQUAD_SIZE:
		var rig := m.get_node_or_null("Soldier%d/Rig" % i) as Node3D
		if rig == null:
			continue
		var kneel := rig.get_node_or_null("Kneel") as Node3D
		if kneel != null:
			kneel.visible = not moving
			(rig.get_node("Stand") as Node3D).visible = moving
		var walking := moving and env > 0.0
		var phase := Locomotion.step_phase(i)
		# The Rig is built at the identity (Soldier), which is also its rest transform in the
		# merged model (ModelMerge): a squad standing still folds back into one draw.
		rig.transform = Transform3D.IDENTITY
		if walking:
			rig.position = Vector3(0.0, Locomotion.step_bob(distance, phase) * env, 0.0)
		if i < steps.size():
			rig.position.y += steps[i]
		var swing := Locomotion.leg_swing(distance, phase) * env if walking else 0.0
		var legs := rig.get_node_or_null("Stand") as Node3D
		if legs == null:
			legs = rig
		for j in 2:
			var leg := legs.get_node_or_null(NodePath(Soldier.LEG_NODES[j])) as Node3D
			if leg != null:
				leg.rotation = Vector3(0.0, 0.0, swing if j == 0 else -swing)
	ModelMerge.sync(m)


## Slot (0..SQUAD_SIZE-1) of the soldier with the anti-tank launcher, -1 when the model has none.
static func at_slot(model: Node3D) -> int:
	for i in SQUAD_SIZE:
		if at_muzzle_of(model, i) != null:
			return i
	return -1


## The launcher's `Muzzle` marker of soldier `slot` (kneeling or standing posture), or null.
static func at_muzzle_of(model: Node3D, slot: int) -> Node3D:
	var rig := _model_of(model).get_node_or_null("Soldier%d/Rig" % slot) as Node3D
	if rig == null:
		return null
	var found := rig.get_node_or_null("Kneel/AtLauncher/Muzzle") as Node3D
	return found if found != null else rig.get_node_or_null("AtLauncher/Muzzle") as Node3D


## World rifle muzzles of the squad's soldiers, in slot order, without slot `skip` (-1 = none);
## empty for a model without Soldier nodes.
static func squad_muzzles(model: Node3D, skip: int) -> Array[Vector3]:
	var muzzles: Array[Vector3] = []
	var m := _model_of(model)
	for i in SQUAD_SIZE:
		var soldier := m.get_node_or_null("Soldier%d" % i) as Node3D
		if soldier != null and i != skip:
			muzzles.append(world_transform(soldier) * RIFLE_MUZZLE)
	return muzzles


## Whether the model's launcher turns and elevates ("Launcher" turntable with the "Pod" on it);
## fixed launchers have the "Pod" directly on the model.
static func has_launcher(model: Node3D) -> bool:
	return _model_of(model).get_node_or_null("Launcher") is Node3D


## `node`'s world transform; outside the scene tree (headless tests, a stage not yet added) the
## product of the local transforms up its Node3D parents.
static func world_transform(node: Node3D) -> Transform3D:
	if node.is_inside_tree():
		return node.global_transform
	var result := node.transform
	var parent := node.get_parent() as Node3D
	while parent != null:
		result = parent.transform * result
		parent = parent.get_parent() as Node3D
	return result


## The pod holding the "Mouth*" tube ends, on the turntable or fixed on the model; null if none.
static func launcher_pod(model: Node3D) -> Node3D:
	var m := _model_of(model)
	var pod := m.get_node_or_null("Launcher/Pod") as Node3D
	return pod if pod != null else m.get_node_or_null("Pod") as Node3D


## The model's `launcher` mechanism params over LAUNCHER_DEFAULTS (a legacy "Launcher" model
## without metadata gets the defaults).
static func launcher_params(model: Node3D) -> Dictionary:
	var params := LAUNCHER_DEFAULTS.duplicate()
	params.merge(mechanism(model, "launcher"), true)
	return params


## Whether the launcher's traverse is limited to a range (not "full").
static func launcher_limited(model: Node3D) -> bool:
	return launcher_params(model)["traverse_deg"] is Array


## Elevation (rad) the launcher's pod is raised to for firing: its `max_elevation_deg`.
static func launcher_elevation(model: Node3D) -> float:
	return deg_to_rad(float(launcher_params(model)["max_elevation_deg"]))


## launcher_aim for `model`'s own launcher: x = body yaw change, y = turntable angle (rad), see
## traverse_aim.
static func launcher_aim(model: Node3D, facing_yaw: float, target_yaw: float) -> Vector2:
	var params := launcher_params(model)
	var stowed_offset := 0.0 if params["stowed"] == "front" else PI
	return traverse_aim(params["traverse_deg"], stowed_offset, facing_yaw, target_yaw)


## How a body with yaw `facing_yaw` and a turntable that traverses `traverse_deg` ("full" or
## [lo, hi] in degrees, relative to the stowed direction) points at the yaw `target_yaw`: x = the
## body's yaw change, y = the turntable angle (rad). The parts it aims (tube ends, a gun) face
## `stowed_offset` relative to the body at turntable angle 0 (PI = rear, 0 = front). Inside the
## range (or "full") the body doesn't turn and the turntable takes the shorter way; outside it the
## body turns so the turntable stops at the limit nearer to the target (a tie takes `lo`).
static func traverse_aim(
	traverse_deg: Variant, stowed_offset: float, facing_yaw: float, target_yaw: float
) -> Vector2:
	var desired := wrapf(target_yaw - facing_yaw - stowed_offset, -PI, PI)
	if not traverse_deg is Array:
		return Vector2(0.0, desired)
	var lo := deg_to_rad(float(traverse_deg[0]))
	var hi := deg_to_rad(float(traverse_deg[1]))
	if desired >= lo and desired <= hi:
		return Vector2(0.0, desired)
	var body_lo := wrapf(desired - lo, -PI, PI)
	var body_hi := wrapf(desired - hi, -PI, PI)
	if absf(body_hi) < absf(body_lo) - TRAVERSE_TIE:
		return Vector2(body_hi, hi)
	return Vector2(body_lo, lo)


## Turntable launcher pose: "Launcher" turns by `traverse` about its Y, its "Pod" turns up by
## `elevation` about the hinge (the Pod's local Z, from its built pose kept in the "rest" meta).
## Each "Actuator<i>" (cylinder, at its anchor on the turntable) and "ActuatorRod<i>" (piston)
## are aimed along their local Y at each other between the anchor and the Pod's
## "ActuatorMount<i>". No-op for models without a launcher; (0, 0) is the stowed pose.
static func pose_launcher(model: Node3D, traverse: float, elevation: float) -> void:
	var m := _model_of(model)
	var launcher := m.get_node_or_null("Launcher") as Node3D
	var pod := launcher_pod(m)
	if launcher == null or pod == null:
		return
	launcher.basis = Basis(Vector3.UP, traverse)
	var rest: Transform3D = pod.get_meta(&"rest", pod.transform)
	if not pod.has_meta(&"rest"):
		pod.set_meta(&"rest", rest)
	pod.transform = rest * Transform3D(Basis(Vector3.BACK, elevation), Vector3.ZERO)
	for i in MAX_ACTUATORS:
		var barrel := launcher.get_node_or_null("Actuator%d" % i) as Node3D
		var rod := launcher.get_node_or_null("ActuatorRod%d" % i) as Node3D
		var mount := pod.get_node_or_null("ActuatorMount%d" % i) as Node3D
		if barrel == null or rod == null or mount == null:
			continue
		var top := pod.transform * mount.position
		barrel.basis = _along(top - barrel.position)
		rod.position = top
		rod.basis = _along(barrel.position - top)
	ModelMerge.sync(m)


## Whether the model declares `turret_traverse` and has a `Turret` with a `Gun` hinge.
static func has_turret(model: Node3D) -> bool:
	return (
		has_mechanism(model, "turret_traverse")
		and _model_of(model).get_node_or_null("Turret/Gun") is Node3D
	)


## The model's `turret_traverse` params over TURRET_DEFAULTS.
static func turret_params(model: Node3D) -> Dictionary:
	var params := TURRET_DEFAULTS.duplicate()
	params.merge(mechanism(model, "turret_traverse"), true)
	return params


## Whether the turret's traverse is limited to a range (the vehicle then turns first).
static func turret_limited(model: Node3D) -> bool:
	return turret_params(model)["traverse_deg"] is Array


## traverse_aim for `model`'s turret (built pose = gun along the hull front): x = body yaw change,
## y = turret angle (rad).
static func turret_aim(model: Node3D, facing_yaw: float, target_yaw: float) -> Vector2:
	return traverse_aim(turret_params(model)["traverse_deg"], 0.0, facing_yaw, target_yaw)


## Gun elevation (rad) that points from `from` to `to` (world positions), clamped to the model's
## `elevation_deg` [depression, elevation]; positive = muzzle up.
static func gun_elevation(model: Node3D, from: Vector3, to: Vector3) -> float:
	var flat := Vector2(to.x - from.x, to.z - from.z).length()
	return clamp_gun_elevation(model, atan2(to.y - from.y, flat))


## `angle` (rad) limited to the elevation range of `model`'s gun.
static func clamp_gun_elevation(model: Node3D, angle: float) -> float:
	var limits: Array = turret_params(model)["elevation_deg"]
	return clampf(angle, deg_to_rad(float(limits[0])), deg_to_rad(float(limits[1])))


## Turret pose: "Turret" turns by `traverse` about its Y, its "Gun" rises by `elevation` about the
## trunnions (local Z); both relative to their built poses (kept in the "rest" meta on first use).
## No-op without `Turret/Gun`; (0, 0) is the built pose.
static func pose_turret(model: Node3D, traverse: float, elevation: float) -> void:
	var m := _model_of(model)
	var turret := m.get_node_or_null("Turret") as Node3D
	var gun := m.get_node_or_null("Turret/Gun") as Node3D
	if turret == null or gun == null:
		return
	for pivot: Node3D in [turret, gun]:
		if not pivot.has_meta(&"rest"):
			pivot.set_meta(&"rest", pivot.transform)
	var turret_rest: Transform3D = turret.get_meta(&"rest")
	var gun_rest: Transform3D = gun.get_meta(&"rest")
	turret.transform = turret_rest * Transform3D(Basis(Vector3.UP, traverse), Vector3.ZERO)
	gun.transform = gun_rest * Transform3D(Basis(Vector3.BACK, elevation), Vector3.ZERO)
	ModelMerge.sync(m)


## Whether the model declares `gun_recoil` and has a `Turret/Gun/Barrel` pivot.
static func has_gun_recoil(model: Node3D) -> bool:
	return (
		has_mechanism(model, "gun_recoil")
		and _model_of(model).get_node_or_null("Turret/Gun/Barrel") is Node3D
	)


## The model's `gun_recoil` params over RECOIL_DEFAULTS.
static func recoil_params(model: Node3D) -> Dictionary:
	var params := RECOIL_DEFAULTS.duplicate()
	params.merge(mechanism(model, "gun_recoil"), true)
	return params


## Gun recoil: the "Barrel" slides back along the bore (the Gun's local -X) by `t` (0..1,
## clamped) of the unit's recoil_m, from its built pose (kept in the "rest" meta on first use).
## No-op without the pivot or the declaration; t = 0 is the built pose.
static func pose_recoil(model: Node3D, t: float) -> void:
	if not has_gun_recoil(model):
		return
	var barrel := _model_of(model).get_node("Turret/Gun/Barrel") as Node3D
	if not barrel.has_meta(&"rest"):
		barrel.set_meta(&"rest", barrel.transform)
	var rest: Transform3D = barrel.get_meta(&"rest")
	var slide := clampf(t, 0.0, 1.0) * float(recoil_params(model)["recoil_m"]) / METERS_PER_UNIT
	barrel.transform = rest * Transform3D(Basis(), Vector3(-slide, 0.0, 0.0))
	ModelMerge.sync(_model_of(model))


## The model's deployable pivots (see DEPLOYABLE_PREFIXES), in order.
static func _deployables(m: Node3D) -> Array[Node3D]:
	var result: Array[Node3D] = []
	for prefix in DEPLOYABLE_PREFIXES:
		for i in MAX_DEPLOYABLES:
			var pivot := m.get_node_or_null("%s%d" % [prefix, i]) as Node3D
			if pivot == null:
				break
			result.append(pivot)
	return result


## Whether the model has stabiliser jacks and / or blast shields (the volley then has a deploy
## and a stow step).
static func has_deployables(model: Node3D) -> bool:
	return not _deployables(_model_of(model)).is_empty()


## Deploy pose: each Stabiliser<i> / BlastShield<i> goes from its built (stowed) transform, kept in
## the "rest" meta, to the transform in its "deployed" meta (set by the model): t = 0 stowed,
## t = 1 deployed. No-op without such pivots.
static func pose_deployables(model: Node3D, t: float) -> void:
	for pivot in _deployables(_model_of(model)):
		var rest: Transform3D = pivot.get_meta(&"rest", pivot.transform)
		if not pivot.has_meta(&"rest"):
			pivot.set_meta(&"rest", rest)
		var deployed: Transform3D = pivot.get_meta(&"deployed", rest)
		pivot.transform = rest.interpolate_with(deployed, t)
	ModelMerge.sync(_model_of(model))


## Rotation whose Y axis points along `direction`; the hinge axis (Z) stays as close to the
## launcher's Z as possible.
static func _along(direction: Vector3) -> Basis:
	var y := direction.normalized()
	var x := y.cross(Vector3.BACK).normalized()
	return Basis(x, y, x.cross(y))


## Per soldier of the squad `model` his place (x, z) in the space of its ancestor `space` and what
## one unit of his own model measures there (y).
static func soldier_spots(model: Node3D, space: Node3D) -> PackedVector3Array:
	var m := _model_of(model)
	var out := PackedVector3Array()
	for i in SQUAD_SIZE:
		var soldier := m.get_node_or_null("Soldier%d" % i) as Node3D
		if soldier == null:
			break
		var xform := _in_space(soldier, space)
		out.append(Vector3(xform.origin.x, xform.basis.get_scale().y, xform.origin.z))
	return out


## The transform of `node` in the space of its ancestor `space`.
static func _in_space(node: Node3D, space: Node3D) -> Transform3D:
	var xform := Transform3D.IDENTITY
	while node != null and node != space:
		xform = node.transform * xform
		node = node.get_parent() as Node3D
	return xform


## Half the wheelbase and half the width (x, y) of the vehicle `model`, in the space of its ancestor
## `space`: where it touches the ground.
static func stance(model: Node3D, space: Node3D) -> Vector2:
	var m := _model_of(model)
	var xform := _in_space(m, space)
	var wheels: Array[Node3D] = []
	var low := INF
	for i in MAX_WHEELS:
		var wheel := m.get_node_or_null("Wheel%d" % i) as Node3D
		if wheel != null:
			wheels.append(wheel)
			low = minf(low, wheel.position.y)
	var reach := Vector2.ZERO
	for wheel in wheels:
		# The sprocket and the idler of a track hang above the ground.
		if wheel.position.y < low * 1.3:
			reach = reach.max(Vector2(absf(wheel.position.x), absf(wheel.position.z)))
	return reach * xform.basis.get_scale().x


## Spins the wheels to the accumulated `wheel_distance` and sets the hull's pitch/roll to the
## slope `tilt` (x pitch, y roll) plus the env-scaled rocking.
static func pose_tank(model: Node3D, wheel_distance: float, env: float, tilt: Vector2) -> void:
	var m := _model_of(model)
	var angle := Locomotion.wheel_angle(wheel_distance)
	for i in MAX_WHEELS:
		var pivot := m.get_node_or_null("Wheel%d" % i) as Node3D
		if pivot != null:
			pivot.rotation.z = angle
	var pitch := tilt.x
	var roll := tilt.y
	if env > 0.0:
		var bob := Locomotion.hull_bob(wheel_distance)
		pitch += bob.x * env
		roll += bob.y * env
	m.rotation = Vector3(roll, 0.0, pitch)
	ModelMerge.sync(m)
