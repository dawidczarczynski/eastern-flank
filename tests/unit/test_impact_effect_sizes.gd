extends TestCase
## Real sizes of the rocket impact, the infantry fire and the tracer glows (TASK-302) at 144.34 m
## per unit, +-5 %, their pixel floor and the unchanged particle budget.

## Particles one impact emits per layer, as before TASK-302 (frame budget: must not grow).
const IMPACT_PARTICLES := {&"fire": 8, &"smoke": 5, &"debris": 7, &"dust": 8, &"blast": 0}

var _nodes: Array[Node] = []


func before_each() -> void:
	MapScale.reset()
	VisualScale.reset()


func after_each() -> void:
	for node in _nodes:
		if is_instance_valid(node):
			node.free()
	_nodes.clear()
	MapScale.reset()


func _m(units: float) -> float:
	return units * MapScale.metres_per_unit


func _near(actual_m: float, expected_m: float) -> bool:
	return absf(actual_m - expected_m) <= expected_m * 0.05


func _in_range(metres: float, lo: float, hi: float) -> bool:
	return metres >= lo * 0.95 and metres <= hi * 1.05


## Extent (m) of a cloud of `layer` puffs thrown out to both sides at `speed_mps`: the drag stops
## a puff after speed / drag.
func _cloud_m(layer: StringName, speed_mps: float, puff_scale := 1.0) -> float:
	var config := SalvoFxPool.layer_config(layer)
	return _m(config["size_end"]) * puff_scale + 2.0 * speed_mps / float(config["drag"])


func test_impact_fireball_is_15_to_25_metres() -> void:
	var across := _cloud_m(&"fire", SalvoFxPool.FIREBALL_SPREAD_MPS)
	assert_true(_in_range(across, 15.0, 25.0), "fireball %.1f m" % across)
	assert_true(_near(_m(SalvoFxPool.layer_config(&"fire")["size_end"]), EffectSizes.FIRE_END_M))


func test_impact_smoke_is_30_to_60_metres() -> void:
	var config := SalvoFxPool.layer_config(&"smoke")
	assert_true(_near(_m(config["size_end"]), EffectSizes.IMPACT_SMOKE_END_M))
	for puff_scale: float in [SalvoFxPool.SMOKE_SCALE.x, SalvoFxPool.SMOKE_SCALE.y]:
		var across := _cloud_m(&"smoke", SalvoFxPool.SMOKE_SPREAD_MPS, puff_scale)
		assert_true(_in_range(across, 30.0, 60.0), "smoke %.1f m across" % across)
	# The column: a puff rises with the drift for its life.
	var height := _m(config["rise"]) * float(config["lifetime"])
	assert_true(_in_range(height, 30.0, 60.0), "column %.1f m" % height)


func test_debris_falls_with_real_gravity() -> void:
	var config := SalvoFxPool.layer_config(&"debris")
	assert_true(_near(_m(config["gravity"]), 9.81))
	assert_true(_in_range(_m(config["size_end"]), 3.0, 6.0))
	# Thrown a few tank lengths up, not over the hex.
	var top := SalvoFxPool.DEBRIS_SPEED_MPS.y
	assert_true(_in_range(top * top / (2.0 * 9.81), 15.0, 40.0))


func test_every_layer_moves_and_grows_in_metres() -> void:
	for layer: StringName in SalvoFxPool.LAYER_AMOUNTS:
		var config := SalvoFxPool.layer_config(layer)
		assert_true(_m(config["size_end"]) <= 30.0, "%s size" % layer)
		assert_true(_m(config["rise"]) <= 15.0, "%s rise" % layer)
		assert_true(_m(config["soft"]) <= 10.0, "%s soft edge" % layer)
		MapScale.metres_per_unit = MapScale.DEFAULT_METRES_PER_UNIT * 2.0
		var half := SalvoFxPool.layer_config(layer)
		for key: String in ["size_start", "size_end", "rise", "soft"]:
			assert_true(absf(half[key] - config[key] * 0.5) < 0.00001, "%s %s" % [layer, key])
		MapScale.reset()


func test_puffs_keep_a_pixel_floor_in_the_shader() -> void:
	var pool := SalvoFxPool.new()
	_nodes.append(pool)
	for layer: GPUParticles3D in pool.find_children("*", "GPUParticles3D", true, false):
		var draw := layer.draw_pass_1.surface_get_material(0) as ShaderMaterial
		assert_true(float(draw.get_shader_parameter("min_pixels")) >= 2.0, layer.name)
		var process := layer.process_material as ShaderMaterial
		assert_eq(draw.get_shader_parameter("floor_size"), process.get_shader_parameter("size_end"))
	var fire := SalvoFxPool.layer_config(&"fire")
	assert_eq(fire["min_pixels"], EffectSizes.FLASH_MIN_PIXELS)


func test_vehicle_puffs_have_no_floor() -> void:
	var config := SalvoFxPool.layer_config(&"dust")
	config.erase("min_pixels")
	config.erase("soft")
	config["amount"] = 1
	config["wind"] = Vector3.ZERO
	var emitter := ParticleFx.puff_emitter(config)
	_nodes.append(emitter)
	var draw := emitter.draw_pass_1.surface_get_material(0) as ShaderMaterial
	assert_eq(draw.get_shader_parameter("min_pixels"), null, "the shader default: off")
	assert_eq(draw.get_shader_parameter("soft_distance"), null)


func test_an_impact_emits_no_more_particles_than_before() -> void:
	var pool := SalvoFxPool.new()
	_nodes.append(pool)
	pool.emit_impact(Vector3.ZERO, Color.WHITE)
	for layer: StringName in IMPACT_PARTICLES:
		assert_eq(pool.emitted[layer], IMPACT_PARTICLES[layer], layer)
	var total := 0
	for layer: StringName in SalvoFxPool.LAYER_AMOUNTS:
		total += SalvoFxPool.LAYER_AMOUNTS[layer]
	assert_eq(total, 1088)


func test_motor_flame_and_lights_have_real_sizes() -> void:
	assert_true(_in_range(_m(SalvoFxPool.plume_length()), 8.0, 15.0))
	assert_true(_in_range(EffectSizes.IMPACT_LIGHT_RANGE_M, 40.0, 100.0))
	assert_true(_in_range(EffectSizes.LAUNCH_LIGHT_RANGE_M, 20.0, 60.0))


func test_rocket_and_shell_glows_have_real_sizes_and_a_floor() -> void:
	assert_true(_in_range(EffectSizes.ROCKET_GLOW_M, 1.0, 3.0))
	assert_true(_near(_m(RocketVolley.SHELL_GLOW_SIZE), EffectSizes.SHELL_GLOW_M))
	var volley := RocketVolley.new()
	_nodes.append(volley)
	volley.setup(
		[Vector3.ZERO] as Array[Vector3],
		[Vector3.UP] as Array[Vector3],
		[Vector3(4, 0, 0)] as Array[Vector3],
		0.5,
		1.0
	)
	volley.update(0.1)
	var glow := volley.find_child("Glow", true, false) as MeshInstance3D
	assert_true(glow.visible)
	assert_true(_near(_m(glow.scale.x), EffectSizes.ROCKET_GLOW_M))
	var size := EffectSizes.units(EffectSizes.SHELL_GLOW_M)
	var far := EffectSizes.pixel_floor(size, 24.0, 45.0, 1080.0, EffectSizes.GLOW_MIN_PIXELS)
	var px_per_unit := 1080.0 / (2.0 * 24.0 * tan(deg_to_rad(22.5)))
	assert_true(absf(far * px_per_unit - EffectSizes.GLOW_MIN_PIXELS) < 0.01, "visible from afar")


func test_infantry_flashes_and_tracers_have_real_sizes() -> void:
	var fx := InfantryFire.new()
	_nodes.append(fx)
	fx.setup(true, null)
	assert_true(_near(_m(fx._muzzle_fx[0].size), EffectSizes.RIFLE_FLASH_M))
	assert_true(_near(_m(fx._puff_fx[0].size), EffectSizes.BULLET_PUFF_M))
	assert_true(_near(_m(fx._rocket_flash.size), EffectSizes.AT_LAUNCH_FLASH_M))
	assert_true(_near(_m(fx._blast_flash.size), EffectSizes.AT_BLAST_M))
	assert_true(_in_range(EffectSizes.RIFLE_FLASH_M, 0.5, 1.0))
	assert_true(_in_range(_m(fx._blast_light.omni_range), 20.0, 60.0))
	assert_true(_in_range(_m(fx._light.omni_range), 5.0, 20.0))
	var muzzles: Array[Vector3] = [Vector3.ZERO]
	fx._begin(TracerPlan.rifle_shots(muzzles, Vector3(4, 0, 0), 1), {})
	fx.pose(0.2)
	var shown := fx._streaks[0].transform.basis.get_scale()
	assert_true(_near(_m(shown.z), EffectSizes.TRACER_LENGTH_M), "length %.2f m" % _m(shown.z))
	assert_true(_near(_m(shown.x), EffectSizes.TRACER_WIDTH_M), "width %.2f m" % _m(shown.x))


func test_an_anti_tank_rocket_blast_is_smaller_than_an_artillery_rocket() -> void:
	var fireball := _cloud_m(&"fire", SalvoFxPool.FIREBALL_SPREAD_MPS) * EffectSizes.AT_IMPACT_SCALE
	assert_true(_in_range(fireball, 6.0, 12.0), "%.1f m" % fireball)


## TASK-307: drawn sizes at the 700 m and 3.5 km views (camera units 5 and 24) and close up.
func _pixels(metres: float, distance: float, min_pixels: float) -> float:
	var size := EffectSizes.units(metres)
	var shown := EffectSizes.pixel_floor(size, distance, 45.0, 1080.0, min_pixels)
	return shown * 1080.0 / (2.0 * distance * tan(deg_to_rad(22.5)))


func test_gun_shot_glows_from_700_m() -> void:
	var real := _pixels(EffectSizes.FLASH_M, 5.0, 0.0)
	var glow := _pixels(EffectSizes.FLASH_M, 5.0, EffectSizes.GUN_GLOW_MIN_PIXELS)
	assert_true(glow >= 40.0, "%.1f px" % glow)
	assert_eq(MuzzleFlash.glow_share(glow / real), 1.0, "fully there")
	assert_true(MuzzleFlash.GLOW_TIME > 2.0 * MuzzleFlash.FLASH_TIME, "outlasts its light")
	assert_true(MuzzleFlash.GLOW_TIME < EventQueue.ATTACK_DURATION, "gone before the shot ends")
	assert_true(MuzzleFlash.GLOW_TIME < SalvoTiming.barrage_interval())
	# Close up (100 m) the flash is real size: no glow at all, and it comes in from nothing.
	var near := _pixels(EffectSizes.FLASH_M, 0.7, EffectSizes.GUN_GLOW_MIN_PIXELS)
	assert_eq(MuzzleFlash.glow_share(near / _pixels(EffectSizes.FLASH_M, 0.7, 0.0)), 0.0)
	assert_eq(MuzzleFlash.glow_share(MuzzleFlash.GLOW_FROM_GROWTH), 0.0)
	assert_true(MuzzleFlash.glow_share(MuzzleFlash.GLOW_FROM_GROWTH + 0.02) < 0.01)


func test_impact_smoke_reads_as_a_column_from_3_5_km() -> void:
	var config := SalvoFxPool.layer_config(&"smoke")
	var wide := _pixels(EffectSizes.IMPACT_SMOKE_END_M, 24.0, config["min_pixels"])
	assert_true(wide >= 24.0, "a puff %.1f px wide" % wide)
	# Its height over the ground grows by the same factor (lift_from), so it is taller than wide.
	var growth := wide / _pixels(EffectSizes.IMPACT_SMOKE_END_M, 24.0, 0.0)
	var rise := _m(config["rise"]) * float(config["lifetime"]) + SalvoFxPool.SMOKE_FROM_M
	assert_true(_pixels(rise, 24.0, 0.0) * growth > wide * 1.3, "column taller than a puff")
	var size := EffectSizes.units(EffectSizes.IMPACT_SMOKE_END_M)
	for distance: float in [1.2, 5.0]:
		assert_eq(
			EffectSizes.pixel_floor(size, distance, 45.0, 1080.0, config["min_pixels"]),
			size,
			"real size at %.1f" % distance
		)


## No jump while the camera zooms through the threshold.
func test_the_floor_starts_without_a_jump() -> void:
	for pair: Array in [
		[EffectSizes.FLASH_M, EffectSizes.GUN_GLOW_MIN_PIXELS],
		[EffectSizes.IMPACT_SMOKE_END_M, EffectSizes.SMOKE_MIN_PIXELS]
	]:
		var size := EffectSizes.units(pair[0])
		var before := size
		var distance := 0.3
		while distance < 30.0:
			var shown := EffectSizes.pixel_floor(size, distance, 45.0, 1080.0, pair[1])
			assert_true(shown >= before and shown <= before * 1.011, "at %.2f" % distance)
			before = shown
			distance *= 1.01


func test_only_the_impact_smoke_rises_with_its_floor() -> void:
	var pool := SalvoFxPool.new()
	_nodes.append(pool)
	for layer: GPUParticles3D in pool.find_children("*", "GPUParticles3D", true, false):
		var draw := layer.draw_pass_1.surface_get_material(0) as ShaderMaterial
		var lift: Variant = draw.get_shader_parameter("lift_from")
		if layer.name == &"Smoke":
			assert_eq(lift, EffectSizes.units(SalvoFxPool.SMOKE_FROM_M))
		else:
			assert_eq(lift, null, layer.name)
