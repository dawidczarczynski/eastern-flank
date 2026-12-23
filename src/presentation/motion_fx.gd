class_name MotionFx
extends RefCounted
## The dust and exhaust emitters of one driving vehicle (TASK-064). They sit on the model's root
## (so they follow the hull's heading), emit into world space and so leave a cloud that hangs
## behind the vehicle and thins out on its own. UnitView calls begin() / update() / end() while
## a move plays; the numbers come from MotionEffects. Emission strength is `amount_ratio`.
## The puffs are ParticleFx.puff_emitter ones (drag towards the wind drift, sun-lit soft puffs);
## a puff keeps the colour it was born with, so the cloud's colour changes along the way.

const DUST_LIFETIME := 2.4
const DUST_MAX := 40
## Puff sizes are real (TASK-137, EffectSizes: dust 5 m growing to 15 m, exhaust 1.5 m to 6 m):
## small puffs kicked up behind the tracks / wheels that grow into a low, narrow trail. Their
## speeds below are metres per second, turned into world units through MapScale.
const DUST_ALPHA := 0.5
const DUST_SPEED_MPS := Vector2(6.0, 18.0)
const DUST_RISE_MPS := 3.0
const DUST_JITTER_M := 2.0
const EXHAUST_LIFETIME := 2.0
const EXHAUST_MAX := 120
const EXHAUST_SPEED_MPS := Vector2(4.0, 9.0)
const EXHAUST_RISE_MPS := 8.0
const EXHAUST_JITTER_M := 0.8
## Exhaust colour: dark puffs at full engine load (the pull-away blast), thin grey when cruising.
const EXHAUST_BLACK := Color("1c1b19", 0.75)
const EXHAUST_GREY := Color("77756f", 0.3)
## Opacity over a puff's life (it multiplies the tint).
const DUST_RAMP := [
	0.0,
	Color(1, 1, 1, 0.0),
	0.08,
	Color(1, 1, 1, 1.0),
	0.4,
	Color(1, 1, 1, 0.65),
	1.0,
	Color(1, 1, 1, 0.0)
]
const EXHAUST_RAMP := [
	0.0,
	Color(1, 1, 1, 0.0),
	0.04,
	Color(1, 1, 1, 1.0),
	0.3,
	Color(1, 1, 1, 0.6),
	1.0,
	Color(1, 1, 1, 0.0)
]
## Fallback placement from the model bounds: rear of the hull, wheels / tracks at ±40 % width,
## the engine deck at 60 % of the height.
const DUST_SIDE := 0.4
const EXHAUST_HEIGHT := 0.6

var unit_class: StringName
var _dust: Array[GPUParticles3D] = []
var _exhaust: GPUParticles3D
var _tint := Color(0, 0, 0, 0)
var _dust_factor := 1.0
# Pooled mode (TASK-233): no nodes of its own; a MotionFxPool lends a set of emitters while the
# vehicle moves and is near the camera.
var _pool: MotionFxPool
var _root: Node3D
var _moving := false
var _set: Dictionary = {}  # the leased emitter set, empty = none
var _dust_config: Dictionary = {}
var _exhaust_config: Dictionary = {}
var _dust_local: Array[Vector3] = []
var _exhaust_local := Vector3.ZERO


## Builds the emitters under `root` (the model root, facing +X); `model` is the "Model" child
## whose `Exhaust` / `Dust_L` / `Dust_R` anchors are used when present. `wind` is the world
## drift direction (XZ) of the clouds, ZERO without wind.
func setup(
	root: Node3D,
	model: Node3D,
	unit_class_id: StringName,
	wind := Vector2.ZERO,
	pool: MotionFxPool = null
) -> void:
	unit_class = unit_class_id
	_pool = pool
	_root = root
	var bounds := model_bounds(model)
	var model_scale := model.scale.x
	var size_factor := MotionEffects.cloud_size(unit_class_id)
	var rear := bounds.position.x
	var side_offset := bounds.size.z * DUST_SIDE
	var configs := configs_for(size_factor, wind)
	_dust_config = configs["dust"]
	_exhaust_config = configs["exhaust"]
	var feet := bounds.position.y
	for side in [["Dust_L", -1.0], ["Dust_R", 1.0]]:
		var anchor := model.get_node_or_null(side[0] as String) as Node3D
		var local := Vector3(rear, feet, side[1] * side_offset)
		var at := model.transform * anchor.position if anchor != null else local * model_scale
		_dust_local.append(at)
		if _pool == null:
			var dust := ParticleFx.puff_emitter(_dust_config)
			dust.name = side[0]
			dust.position = at
			root.add_child(dust)
			_dust.append(dust)
	var exhaust_anchor := model.get_node_or_null("Exhaust") as Node3D
	if exhaust_anchor != null:
		_exhaust_local = model.transform * exhaust_anchor.position
	else:
		var y := bounds.position.y + bounds.size.y * EXHAUST_HEIGHT
		_exhaust_local = Vector3(rear, y, 0.0) * model_scale
	if _pool == null:
		_exhaust = ParticleFx.puff_emitter(_exhaust_config)
		_exhaust.name = "Exhaust"
		_exhaust.position = _exhaust_local
		root.add_child(_exhaust)


## The dust and exhaust emitter configs (ParticleFx.puff_emitter) of a vehicle: `size_factor`
## scales the real-size puffs (1 for a tank, less for a wheeled launcher), `wind` is the world
## drift (XZ).
static func configs_for(size_factor: float, wind: Vector2) -> Dictionary:
	var dust_speed := Vector2(
		EffectSizes.units(DUST_SPEED_MPS.x), EffectSizes.units(DUST_SPEED_MPS.y)
	)
	var exhaust_speed := Vector2(
		EffectSizes.units(EXHAUST_SPEED_MPS.x), EffectSizes.units(EXHAUST_SPEED_MPS.y)
	)
	var wind_push := Vector3(wind.x, 0.0, wind.y) * 0.1
	var dust_config := {
		"amount": DUST_MAX,
		"lifetime": DUST_LIFETIME,
		"drag": 1.8,
		"rise": EffectSizes.units(DUST_RISE_MPS),
		"wind": wind_push,
		"size_start": EffectSizes.units(EffectSizes.DUST_START_M) * size_factor,
		"size_end": EffectSizes.units(EffectSizes.DUST_END_M) * size_factor,
		"grow": 2.0,
		"ramp": DUST_RAMP,
		"look": "vehicle_dust",
		"direction": Vector3(-1.0, 0.8, 0.0),
		"spread": 35.0,
		"speed": dust_speed * size_factor,
		"jitter": EffectSizes.units(DUST_JITTER_M) * size_factor,
		"size": Vector2(0.8, 1.2),
		"life": Vector2(0.7, 1.0),
		"tint": Color(MotionEffects.DUST_PLAINS, DUST_ALPHA),
	}
	var exhaust_config := {
		"amount": EXHAUST_MAX,
		"lifetime": EXHAUST_LIFETIME,
		"drag": 2.2,
		"rise": EffectSizes.units(EXHAUST_RISE_MPS),
		"wind": wind_push,
		"size_start": EffectSizes.units(EffectSizes.EXHAUST_START_M) * size_factor,
		"size_end": EffectSizes.units(EffectSizes.EXHAUST_END_M) * size_factor,
		"grow": 2.0,
		"ramp": EXHAUST_RAMP,
		"look": "vehicle_exhaust",
		"direction": Vector3(-0.6, 1.0, 0.0),
		"spread": 12.0,
		"speed": exhaust_speed * size_factor,
		"jitter": EffectSizes.units(EXHAUST_JITTER_M) * size_factor,
		"size": Vector2(0.8, 1.2),
		"life": Vector2(0.7, 1.0),
		"tint": EXHAUST_GREY,
	}
	return {"dust": dust_config, "exhaust": exhaust_config}


func dust_emitters() -> Array[GPUParticles3D]:
	return _dust


func exhaust_emitter() -> GPUParticles3D:
	return _exhaust


## A move starts: the emitters switch on (their strength follows update()).
func begin() -> void:
	_moving = true
	if _pool != null:
		_acquire()
	for dust in _dust:
		dust.emitting = true
	if _exhaust != null:
		_exhaust.emitting = true


## One animation step: `since_start` seconds into the move, ground `speed`, `heading_error`
## (radians the hull still has to turn), and the ground under the vehicle. Particles already in
## the air are not touched, so the cloud lingers.
func update(
	since_start: float,
	speed: float,
	heading_error: float,
	terrain: int,
	weights := PackedFloat32Array()
) -> void:
	if _pool != null:
		if _set.is_empty():
			if not _moving or not _acquire():
				return
		elif not _pool.in_range(_root_position(), true):
			_release()
			return
		_place()
	var tint := MotionEffects.dust_color(terrain, weights)
	_dust_factor = MotionEffects.dust_rate_factor(terrain, weights)
	if tint.a > 0.0 and tint != _tint:
		for dust in _dust:
			ParticleFx.set_puff_tint(dust, Color(tint, DUST_ALPHA))
		_tint = tint
	var dust_rate := MotionEffects.dust_rate(unit_class, speed) * _dust_factor
	var dust_ratio := 0.0
	if tint.a > 0.0:
		dust_ratio = dust_rate / float(_dust.size()) * DUST_LIFETIME / DUST_MAX
	for dust in _dust:
		dust.amount_ratio = clampf(dust_ratio, 0.0, 1.0)
	var engine_load := MotionEffects.exhaust_load(since_start, heading_error, speed)
	ParticleFx.set_puff_tint(_exhaust, EXHAUST_GREY.lerp(EXHAUST_BLACK, engine_load * engine_load))
	var exhaust_rate := MotionEffects.exhaust_rate(unit_class, engine_load)
	_exhaust.amount_ratio = clampf(exhaust_rate * EXHAUST_LIFETIME / EXHAUST_MAX, 0.0, 1.0)


## The move is over: no new particles, those emitted finish their life.
func end() -> void:
	_moving = false
	if _pool != null:
		_release()
		return
	for dust in _dust:
		dust.emitting = false
		dust.amount_ratio = 0.0
	_exhaust.emitting = false
	_exhaust.amount_ratio = 0.0


## Whether this vehicle holds a set of pooled emitters right now.
func has_lease() -> bool:
	return not _set.is_empty()


## Pooled mode: borrows a set of emitters when the vehicle is near the camera. True on success.
func _acquire() -> bool:
	if not _set.is_empty():
		return true
	var lent := _pool.lease(_root_position())
	if lent.is_empty():
		return false
	_set = lent
	_dust.clear()
	for dust: GPUParticles3D in lent["dust"]:
		ParticleFx.puff_configure(dust, _dust_config)
		_dust.append(dust)
	_exhaust = lent["exhaust"]
	ParticleFx.puff_configure(_exhaust, _exhaust_config)
	_tint = Color(0, 0, 0, 0)
	_place()
	for dust in _dust:
		dust.emitting = true
	_exhaust.emitting = true
	return true


func _release() -> void:
	if _set.is_empty():
		return
	for dust in _dust:
		dust.emitting = false
		dust.amount_ratio = 0.0
	if is_instance_valid(_exhaust):
		_exhaust.emitting = false
		_exhaust.amount_ratio = 0.0
	if is_instance_valid(_pool):
		_pool.release(_set)
	_set = {}
	_dust.clear()
	_exhaust = null


func _root_position() -> Vector3:
	return _root.global_position if _root.is_inside_tree() else _root.position


## Puts the leased emitters where the legacy ones sit: on the model root, at their anchors.
func _place() -> void:
	var base := _root.global_transform if _root.is_inside_tree() else _root.transform
	for i in _dust.size():
		MotionFxPool.place(_dust[i], base * Transform3D(Basis.IDENTITY, _dust_local[i]))
	MotionFxPool.place(_exhaust, base * Transform3D(Basis.IDENTITY, _exhaust_local))


## Bounds of all meshes below `node` in the space of `node` (its own transform excluded).
static func model_bounds(node: Node3D) -> AABB:
	var box := AABB()
	var found := false
	var stack: Array = [[node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var current: Node3D = item[0]
		var to_model: Transform3D = item[1]
		var instance := current as MeshInstance3D
		if instance != null and instance.mesh != null:
			var part := to_model * instance.mesh.get_aabb()
			box = part if not found else box.merge(part)
			found = true
		for child in current.get_children():
			var child3d := child as Node3D
			if child3d != null:
				stack.append([child3d, to_model * child3d.transform])
	return box
