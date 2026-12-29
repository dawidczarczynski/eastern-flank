class_name WreckView
extends SmokeSource
## The burnt-out hulk a destroyed vehicle leaves behind (TASK-065): the unit's body (already
## charred, turret askew) plus a smoke column and, during the first turn, a flickering fire.
## Pure scenery: no collision, never picked, not in the units dictionary. WreckLife decides when
## the smoke thins / stops and when the wreck is hidden; this node only shows it.
## The smoke and the glow are pooled (TASK-233): the WreckSmokePool lends an emitter to the wrecks
## nearest the camera and shows a cheap column on the others, the FireLightPool lends one of its
## few lights; the wreck only reports its smoke point, rate and fire energy to them.

const SMOKE_LIFETIME := 4.0
const SMOKE_MAX := 24
const SMOKE_ALPHA := 0.55
const SMOKE_DARK := Color("2b2a28")
const SMOKE_LIGHT := Color("6b6965")
const FIRE_DURATION := 6.0
const FIRE_ENERGY := 0.8
const FIRE_FLICKER := 0.4
const FIRE_RANGE := 2.0
const FIRE_COLOR := Color("ff8a3a")
const FADE_DURATION := 0.5
## A fire light takes this long to come up when the pool lends it.
const FIRE_FADE_IN := 0.6

var unit_id := -1
var life: WreckLife
var _body: Node3D
var _smoke_pool: WreckSmokePool
var _light_pool: FireLightPool
var _smoke_local := Vector3.ZERO  # smoke and fire point in this wreck's space
var _fire_on := false
var _fire_time := 0.0
var _fade_tween: Tween
var _length := 0.0  # longest side of the body at scale 1 (ModelSizeFloor)


## `body` is the unit's model pivot with its local transform kept (the wreck stands at the
## unit's position, metre point `at`, on the ground of `radius_m` it covered); `quality` is
## GraphicsQuality.features (smoke and fire need `particles` and the pools; without them the wreck
## is just the burnt hull).
func setup(
	id: int,
	at: Vector2,
	radius_m: float,
	body: Node3D,
	quality: Dictionary,
	smoke_pool: WreckSmokePool = null,
	light_pool: FireLightPool = null
) -> void:
	unit_id = id
	life = WreckLife.new(at, radius_m)
	_body = body
	add_child(body)
	_length = ModelSizeFloor.length_of(MotionFx.model_bounds(body))
	_smoke_local = _hull_top()
	if quality.get("particles", false):
		_smoke_pool = smoke_pool
		_light_pool = light_pool
		if _smoke_pool != null:
			_smoke_pool.register(self)
		_fire_on = _light_pool != null
		_publish_fire(FIRE_ENERGY)


func is_hidden() -> bool:
	return life.hidden


## The pooled emitter currently lent to this wreck, or null.
func smoke_emitter() -> GPUParticles3D:
	return _smoke_pool.emitter_of(self) if _smoke_pool != null else null


## The pooled light currently lent to this wreck's fire, or null.
func fire_light() -> OmniLight3D:
	return _light_pool.light_of(get_instance_id()) if _light_pool != null else null


## Where the smoke rises and the fire burns (global).
func smoke_point() -> Vector3:
	return to_global(_smoke_local) if is_inside_tree() else position + _smoke_local


## Smoke rate factor (0 when the smoke has stopped or the wreck is hidden).
func smoke_factor() -> float:
	return life.smoke_factor()


func body() -> Node3D:
	return _body


## A turn started: the smoke thins after the first, stops after the third.
func on_turn_started() -> void:
	life.on_turn_started()
	_apply_smoke()
	if not life.fire_active():
		_stop_fire()


## A living unit covering `radius_m` finished a move at `to`: standing on this wreck, it hides it.
func on_unit_moved(to: Vector2, radius_m: float) -> void:
	if life.on_unit_moved(to, radius_m):
		_apply_smoke()
		_stop_fire()
		_fade_out()


func _process(delta: float) -> void:
	_apply_size_floor()
	if not _fire_on:
		return
	_fire_time += delta
	if _fire_time >= FIRE_DURATION or not life.fire_active():
		_stop_fire()
		return
	var flicker := sin(_fire_time * 23.0) * sin(_fire_time * 7.3)
	_publish_fire(FIRE_ENERGY + FIRE_FLICKER * flicker)


## Grows the hulk like a living unit's model when it would project too small (ModelSizeFloor).
func _apply_size_floor() -> void:
	if _body == null or _body.get_parent() != self or not is_inside_tree():
		return
	var camera := get_viewport().get_camera_3d()
	var size := ModelSizeFloor.boost_for(camera, global_position, _length)
	if not is_equal_approx(size, _body.scale.x):
		_body.scale = Vector3.ONE * size
		_smoke_local = _hull_top()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_stop_fire()
		if _smoke_pool != null and is_instance_valid(_smoke_pool):
			_smoke_pool.unregister(self)


func _publish_fire(energy: float) -> void:
	if _light_pool != null and is_instance_valid(_light_pool):
		_light_pool.set_source(
			get_instance_id(), smoke_point(), energy, FIRE_COLOR, FIRE_RANGE, FIRE_FADE_IN
		)


## World size of a smoke puff at the end of its life (EffectSizes.SMOKE_END_M, 20 m).
static func smoke_size_end() -> float:
	return EffectSizes.units(EffectSizes.SMOKE_END_M)


## The emitter of one pooled smoke column: same look as the per-wreck emitter it replaces. The
## smoke is real-size (TASK-137): puffs of 5 m growing to 20 m in a column of 60-100 m that
## drifts with the wind.
static func make_smoke_emitter() -> GPUParticles3D:
	var drift := (
		Wind.DIRECTION.normalized()
		* Wind.strength()
		* EffectSizes.units(EffectSizes.SMOKE_WIND_MPS)
	)
	var smoke := (
		ParticleFx
		. emitter(
			{
				"lifetime": SMOKE_LIFETIME,
				"max_particles": SMOKE_MAX,
				"direction": Vector3.UP,
				"spread": 8.0,
				"velocity_min": EffectSizes.units(EffectSizes.SMOKE_RISE_MIN_MPS),
				"velocity_max": EffectSizes.units(EffectSizes.SMOKE_RISE_MAX_MPS),
				"gravity": Vector3(drift.x, 0.0, drift.y),
				"damping": 0.0,
				"size_start": EffectSizes.units(EffectSizes.SMOKE_START_M),
				"size_end": smoke_size_end(),
				"alpha": SMOKE_ALPHA,
				"tint": Color.WHITE,
			}
		)
	)
	smoke.name = "Smoke"
	(smoke.process_material as ParticleProcessMaterial).color_ramp = _smoke_ramp()
	return smoke


## Centre of the hull in the wreck's space, at three quarters of its height.
func _hull_top() -> Vector3:
	var box := MotionFx.model_bounds(_body)
	return _body.transform * (box.get_center() + Vector3.UP * box.size.y * 0.25)


## Dark soot fading in, turning light grey as it rises, fading out.
static func _smoke_ramp() -> GradientTexture1D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.12, 1.0])
	gradient.colors = PackedColorArray(
		[Color(SMOKE_DARK, 0.0), Color(SMOKE_DARK, SMOKE_ALPHA), Color(SMOKE_LIGHT, 0.0)]
	)
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	return texture


func _apply_smoke() -> void:
	if _smoke_pool != null:
		_smoke_pool.invalidate()


func _stop_fire() -> void:
	if _fire_on:
		_fire_on = false
		if _light_pool != null and is_instance_valid(_light_pool):
			_light_pool.remove_source(get_instance_id())


func _fade_out() -> void:
	if not is_inside_tree():
		visible = false
		return
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(_body, meshes)
	if _fade_tween != null:
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.tween_method(
		func(f: float) -> void:
			for mesh in meshes:
				mesh.transparency = f,
		0.0,
		1.0,
		FADE_DURATION
	)
	_fade_tween.tween_callback(func() -> void: visible = false)


static func _collect_meshes(node: Node, into: Array[MeshInstance3D]) -> void:
	var mesh := node as MeshInstance3D
	if mesh != null:
		into.append(mesh)
	for child in node.get_children():
		_collect_meshes(child, into)
