class_name FarSunShadow
extends RefCounted
## The baked far sun shadow (TASK-234, ADR 0036 decision 4, ADR 0030 amendment). The sun is fixed
## for a battle (ADR 0030 decision 5), so once per battle, behind the loading screen, a compute pass
## (assets/shaders/far_shadow_bake.glsl) bakes the light heights of the drawn casters – the relief
## and the forest canopy (FarShadowMap, its GDScript reference) – into two R32F levels: the playable
## mesh at `far_shadow_texel_m` and the whole baked area (the ring's tree band) at
## `far_shadow_ring_texel_m`. Terrain, canopy shell and impostors read them through the global
## uniforms of assets/shaders/far_shadow.gdshaderinc beyond the hand-over band, and the real
## cascades then reach only `shadow_near_distance_true_m` (GraphicsQuality.apply_sun).
##
## Nothing runs per texel on the CPU. Without a RenderingDevice (headless, Compatibility) or off
## the `true` preset nothing is baked: the globals stay off and the cascades keep their far range.
## FAR_SHADOW_VERIFY=1 compares texels of the GPU result with FarShadowMap and prints the result.

const SHADER_PATH := "res://assets/shaders/far_shadow_bake.glsl"
const VERIFY_ENV := "FAR_SHADOW_VERIFY"
## The texels the GPU check compares with the reference (spread over the near level).
const VERIFY_SAMPLES := 600
const PARAMS_BYTES := 112
const GROUP := 8

static var _added: Dictionary = {}
static var _dummy: ImageTexture

var _map: FarShadowMap
var _metres_per_unit := 1.0
## Per level {"origin": Vector2, "size": Vector2i, "texel": float, "steps": int, "bias": float,
## "floor": float}.
var _levels: Array[Dictionary] = []
var _inputs: Array[ImageTexture] = []
var _textures: Array[RID] = []
var _wrappers: Array[Texture2DRD] = []
var _readback := PackedByteArray()
var _done := false
var _ok := false
var _bake_ms := 0.0


## Whether the bake can run here: a RenderingDevice and the imported compute shader.
static func available() -> bool:
	if RenderingServer.get_rendering_device() == null:
		return false
	return ResourceLoader.exists(SHADER_PATH) and load(SHADER_PATH) is RDShaderFile


## Registers the global uniforms with the bake off (before any world material is drawn).
static func register_off() -> void:
	if _dummy == null:
		var image := Image.create(1, 1, false, Image.FORMAT_RF)
		image.set_pixel(0, 0, Color(FarShadowMap.NONE, 0.0, 0.0))
		_dummy = ImageTexture.create_from_image(image)
	_global(&"far_shadow_on", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
	_global(&"far_shadow_near", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _dummy)
	_global(&"far_shadow_ring", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _dummy)
	_global(&"far_shadow_near_rect", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(0, 0, 1, 1))
	_global(&"far_shadow_ring_rect", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(0, 0, 1, 1))
	_global(&"far_shadow_band", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(1e9, 2e9, 1, 0))
	_global(&"far_shadow_sun_dir", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.UP)
	_global(&"far_shadow_canopy_rise", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
	_global(&"far_shadow_sun_light", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.ZERO)


static func _global(param: StringName, type_id: int, value: Variant) -> void:
	# global_shader_parameter_get_list() is editor-only, so remember what was added.
	if _added.has(param):
		RenderingServer.global_shader_parameter_set(param, value)
	else:
		RenderingServer.global_shader_parameter_add(param, type_id, value)
		_added[param] = true


## The hand-over band (view depth, world units) of a near range `near` and Godot's shadow fade
## start `fade_start`: the real shadow fades out over it (Godot) and the baked one in.
static func band(near: float, fade_start: float) -> Vector2:
	return Vector2(near * minf(fade_start, 0.999), near)


## The casters of a built map: the forest's ground (the lattice and, under the ring, its tree
## band) with the stand mask lifted by canopy_lift(), or the lattice alone.
static func casters_of(lattice: TerrainLattice, forest: ForestField) -> FarShadowMap:
	var ground := forest.ground()
	if ground == null:
		ground = ForestGround.of_lattice(lattice)
	var fill := forest.fill()
	var mask: Image = fill.mask_image() if fill != null else null
	return FarShadowMap.of(
		ground.image,
		ground.origin,
		TerrainLattice.STEP,
		ground.cells,
		TerrainSurface.WATER_SURFACE,
		mask,
		fill.area.position if fill != null else Vector2.ZERO,
		ForestFill.MASK_PER_UNIT,
		canopy_lift() if mask != null else 0.0,
		LookPreset.sun_toward(LookPreset.sun())
	)


## The forest's caster height above the ground (world units): LookPreset.vegetation()
## far_shadow_canopy_share of the mean tree height.
static func canopy_lift() -> float:
	var share := float(LookPreset.vegetation()["far_shadow_canopy_share"])
	return MapScale.to_units(float(VisualScale.TRUE_HEIGHTS_M[&"tree"]) * share)


## far_shadow_canopy_rise: the caster `lift` above the shell plus the soft ramp (world units); 0
## without a forest.
static func canopy_rise(lift: float, metres_per_unit: float) -> float:
	if lift <= 0.0:
		return 0.0
	return maxf(lift - ForestShell.lift_units(), 0.0) + FarShadowMap.SOFT_M / metres_per_unit


## Starts the bake of a built map (`lattice`, `forest`) when it applies: the `true` preset, the
## quality's `far_shadow` and a RenderingDevice. False: no bake (the cascades keep their range).
## `buildings` (TASK-195a, BuildingField.far_shadow_roofs: {"image", "origin", "per_unit"}; empty:
## none) adds the roof tops to the casters.
func start_for(
	lattice: TerrainLattice, forest: ForestField, quality: Dictionary, buildings := {}
) -> bool:
	if not VisualScale.is_true_size() or not quality.get("far_shadow", false) or lattice == null:
		return false
	if not available():
		return false
	var map := casters_of(lattice, forest)
	if not buildings.is_empty():
		map.set_roofs(buildings["image"], buildings["origin"], buildings["per_unit"])
	var ground := forest.ground()
	var area := (
		Rect2(ground.origin, Vector2(ground.cells) * TerrainLattice.STEP)
		if ground != null
		else lattice.rect()
	)
	return start(
		map,
		lattice.rect(),
		area,
		float(quality["far_shadow_texel_m"]),
		float(quality["far_shadow_ring_texel_m"]),
		MapScale.metres_per_unit
	)


## After the bake ran: binds it for `sun`, whose cascades will reach `near` world units and fade
## out from `fade_start` of it, and prints it. False when nothing was baked.
func bind(sun: DirectionalLight3D, near: float, fade_start: float) -> bool:
	if not is_done():
		return false
	var light := sun.light_color.srgb_to_linear() * sun.light_energy
	var result := finish(near, fade_start, LookPreset.sun_toward(LookPreset.sun()), light)
	var verify: String = result["verify"]
	print(
		(
			"Far sun shadow: ok=%s, %.1f ms, levels %s%s"
			% [
				result["ok"],
				result["ms"],
				result["levels"],
				"; verify: " + verify if verify else ""
			]
		)
	)
	return result["ok"]


## Starts the bake of `map` over `near_rect` (the playable mesh) and `ring_rect` (the whole baked
## area; empty or equal: one level) with texels of `texel_m` / `ring_texel_m` metres. The work
## runs on the render thread: call finish() after the next drawn frame. False = not available.
func start(
	map: FarShadowMap,
	near_rect: Rect2,
	ring_rect: Rect2,
	texel_m: float,
	ring_texel_m: float,
	metres_per_unit: float
) -> bool:
	free_all()
	if not available():
		return false
	_map = map
	_metres_per_unit = metres_per_unit
	var floor_y := map.floor_height(metres_per_unit)
	var rects: Array[Rect2] = [near_rect]
	var texels: Array[float] = [texel_m / metres_per_unit]
	var ring := ring_rect.merge(near_rect) if ring_rect.has_area() else near_rect
	rects.append(ring)
	texels.append((ring_texel_m if ring != near_rect else texel_m) / metres_per_unit)
	for n in rects.size():
		var level := FarShadowMap.level_of(rects[n], texels[n])
		var texel: float = level["texel"]
		level["steps"] = map.march_steps(texel)
		level["bias"] = map.bias(texel, metres_per_unit)
		level["floor"] = floor_y
		_levels.append(level)
	_inputs = [ImageTexture.create_from_image(map.height_image), _mask_texture(map)]
	var roofs := map.roofs_image
	if roofs == null:
		roofs = Image.create(1, 1, false, Image.FORMAT_RF)
	_inputs.append(ImageTexture.create_from_image(roofs))
	RenderingServer.call_on_render_thread(_run)
	return true


static func _mask_texture(map: FarShadowMap) -> ImageTexture:
	if map.mask_image != null:
		return ImageTexture.create_from_image(map.mask_image)
	return ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_L8))


func is_done() -> bool:
	return _done


## The baked levels ({"origin", "size", "texel", "steps", "bias", "floor"}; near, then ring).
func levels() -> Array[Dictionary]:
	return _levels


## The light heights of level `index` read back from the GPU (row-major; empty before a finished
## bake). Main thread, with the rendering server on it (the GPU test).
func read_level(index: int) -> PackedFloat32Array:
	var rd := RenderingServer.get_rendering_device()
	if not _ok or rd == null or index >= _textures.size():
		return PackedFloat32Array()
	return rd.texture_get_data(_textures[index], 0).to_float32_array()


## After the bake ran: binds the levels to the shaders' globals (with the band of `near` world
## units and the sun's `fade_start`, the sun `toward` and its linear `light` colour x energy) and
## returns {"ok": bool, "ms": float, "levels": Array of sizes, "verify": String}.
func finish(near: float, fade_start: float, toward: Vector3, light: Color) -> Dictionary:
	var result := {"ok": _ok, "ms": _bake_ms, "levels": [], "verify": ""}
	if not _ok:
		return result
	for level in _levels:
		(result["levels"] as Array).append(level["size"])
	for rid in _textures:
		var wrapper := Texture2DRD.new()
		wrapper.texture_rd_rid = rid
		_wrappers.append(wrapper)
	_global(&"far_shadow_near", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _wrappers[0])
	_global(&"far_shadow_ring", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _wrappers[1])
	_global(&"far_shadow_near_rect", RenderingServer.GLOBAL_VAR_TYPE_VEC4, _rect_of(_levels[0]))
	_global(&"far_shadow_ring_rect", RenderingServer.GLOBAL_VAR_TYPE_VEC4, _rect_of(_levels[1]))
	var hand_over := band(near, fade_start)
	_global(
		&"far_shadow_band",
		RenderingServer.GLOBAL_VAR_TYPE_VEC4,
		Vector4(hand_over.x, hand_over.y, FarShadowMap.SOFT_M / _metres_per_unit, 0.0)
	)
	_global(&"far_shadow_sun_dir", RenderingServer.GLOBAL_VAR_TYPE_VEC3, toward.normalized())
	# The darkening is negative emission of this light (far_shadow_emission), fixed here: it
	# assumes the sun's colour, energy and direction do not change during the battle (ADR 0030
	# decision 5). A sun that moves or dims needs a rebind (and, if it moves, a new bake).
	_global(
		&"far_shadow_sun_light",
		RenderingServer.GLOBAL_VAR_TYPE_VEC3,
		Vector3(light.r, light.g, light.b)
	)
	_global(
		&"far_shadow_canopy_rise",
		RenderingServer.GLOBAL_VAR_TYPE_FLOAT,
		canopy_rise(_map.lift, _metres_per_unit)
	)
	_global(&"far_shadow_on", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0)
	if OS.get_environment(VERIFY_ENV) != "":
		result["verify"] = verify()
	_readback = PackedByteArray()
	return result


static func _rect_of(level: Dictionary) -> Vector4:
	var origin: Vector2 = level["origin"]
	var size: Vector2i = level["size"]
	var extent := Vector2(size) * float(level["texel"])
	return Vector4(origin.x, origin.y, 1.0 / extent.x, 1.0 / extent.y)


## The GPU check: VERIFY_SAMPLES texels of the near level against FarShadowMap; a texel passes
## when its light height is within one texel's rise (a shadow edge within one texel).
func verify() -> String:
	var level := _levels[0]
	var values := _readback.to_float32_array()
	var size: Vector2i = level["size"]
	if values.size() < size.x * size.y:
		return "no readback"
	var texel: float = level["texel"]
	var origin: Vector2 = level["origin"]
	var tolerance := texel * _map.tan_elevation + 1e-4
	var worst := 0.0
	var beyond := 0
	var shaded := 0
	var count := mini(VERIFY_SAMPLES, size.x * size.y)
	for n in count:
		var index := int(float(n) / count * size.x * size.y + n * 7919) % (size.x * size.y)
		var i := index % size.x
		var j := index / size.x
		var reference := _map.light_height(
			origin.x + (i + 0.5) * texel,
			origin.y + (j + 0.5) * texel,
			texel,
			int(level["steps"]),
			float(level["bias"]),
			float(level["floor"])
		)
		var gpu := values[index]
		var difference := absf(gpu - reference)
		worst = maxf(worst, difference)
		if difference > tolerance:
			beyond += 1
		if gpu > _map.lattice_height(origin.x + (i + 0.5) * texel, origin.y + (j + 0.5) * texel):
			shaded += 1
	return (
		"%d texels, %d beyond one texel, max difference %.5f (tolerance %.5f), %d shaded"
		% [count, beyond, worst, tolerance, shaded]
	)


## Render thread: the bake (_bake), then `_ok` and, last, `_done` – bind() reads `_ok` once it
## sees `_done`, so with a threaded RenderingServer it never sees a finished bake as failed.
func _run() -> void:
	var started := Time.get_ticks_usec()
	_ok = _bake()
	_bake_ms = (Time.get_ticks_usec() - started) / 1000.0
	_done = true


## The compute passes of both levels, then a wait for the GPU: a copy of one texel read back (so
## `_bake_ms` is the whole bake – recording, upload and GPU time), or under FAR_SHADOW_VERIFY the
## whole near level (for verify()). False with an error printed when a resource fails.
func _bake() -> bool:
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		return false
	var file := load(SHADER_PATH) as RDShaderFile
	var spirv := file.get_spirv() if file != null else null
	if spirv == null or spirv.compile_error_compute != "":
		push_error("far_shadow_bake.glsl: %s" % (spirv.compile_error_compute if spirv else "none"))
		return false
	var shader := rd.shader_create_from_spirv(spirv)
	if not shader.is_valid():
		push_error("FarSunShadow: the bake shader could not be created")
		return false
	var pipeline := rd.compute_pipeline_create(shader)
	var sampler_state := RDSamplerState.new()
	sampler_state.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sampler_state.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	var sampler := rd.sampler_create(sampler_state)
	var buffers: Array[RID] = []
	var ok := pipeline.is_valid()
	if not ok:
		push_error("FarSunShadow: the bake pipeline could not be created")
	for level in _levels:
		var size: Vector2i = level["size"]
		var texture := rd.texture_create(_format(size, false), RDTextureView.new()) if ok else RID()
		if not texture.is_valid():
			if ok:
				push_error("FarSunShadow: no %dx%d R32F level texture" % [size.x, size.y])
			ok = false
			break
		_textures.append(texture)
		var params := _params(level)
		var buffer := rd.storage_buffer_create(params.size(), params)
		buffers.append(buffer)
		_dispatch(rd, shader, pipeline, sampler, texture, buffer, size)
	ok = ok and _wait(rd)
	for buffer in buffers:
		rd.free_rid(buffer)
	rd.free_rid(sampler)
	rd.free_rid(shader)  # frees the pipeline and the uniform sets that depend on it
	if not ok:
		_free_textures(_textures)
		_textures.clear()
	return ok


## An R32F level texture of `size` (`probe`: the one-texel copy target of _wait).
static func _format(size: Vector2i, probe: bool) -> RDTextureFormat:
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
	format.width = size.x
	format.height = size.y
	format.usage_bits = (
		(
			RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		)
		if probe
		else (
			RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
			| RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		)
	)
	return format


## One level's compute pass: inputs (heights, stand mask), the level image and its parameters.
func _dispatch(
	rd: RenderingDevice,
	shader: RID,
	pipeline: RID,
	sampler: RID,
	texture: RID,
	buffer: RID,
	size: Vector2i
) -> void:
	var uniforms: Array[RDUniform] = []
	for n in _inputs.size():
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u.binding = n if n < 2 else n + 2  # heights 0, stand mask 1, roofs 4
		u.add_id(sampler)
		u.add_id(RenderingServer.texture_get_rd_texture(_inputs[n].get_rid()))
		uniforms.append(u)
	var image := RDUniform.new()
	image.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	image.binding = 2
	image.add_id(texture)
	uniforms.append(image)
	var block := RDUniform.new()
	block.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	block.binding = 3
	block.add_id(buffer)
	uniforms.append(block)
	var uniform_set := rd.uniform_set_create(uniforms, shader, 0)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	rd.compute_list_dispatch(list, ceili(size.x / float(GROUP)), ceili(size.y / float(GROUP)), 1)
	rd.compute_list_end()


## Waits for the GPU to finish the bake: reads back one texel copied from the near level (the
## main device has no sync(); a read waits for the work before it), or the whole near level under
## FAR_SHADOW_VERIFY. False when the read fails or the texel is not finite.
func _wait(rd: RenderingDevice) -> bool:
	if OS.get_environment(VERIFY_ENV) != "":
		_readback = rd.texture_get_data(_textures[0], 0)
		return not _readback.is_empty()
	var probe := rd.texture_create(_format(Vector2i.ONE, true), RDTextureView.new())
	if not probe.is_valid():
		push_error("FarSunShadow: no probe texture")
		return false
	rd.texture_copy(_textures[0], probe, Vector3.ZERO, Vector3.ZERO, Vector3(1, 1, 1), 0, 0, 0, 0)
	var texel := rd.texture_get_data(probe, 0)
	rd.free_rid(probe)
	return texel.size() == 4 and is_finite(texel.decode_float(0))


## The parameter block of one level (the shader's `Params`).
func _params(level: Dictionary) -> PackedByteArray:
	var map := _map
	var b := PackedByteArray()
	b.resize(PARAMS_BYTES)
	var origin: Vector2 = level["origin"]
	var size: Vector2i = level["size"]
	var texel: float = level["texel"]
	_f4(b, 0, Vector4(origin.x, origin.y, texel, float(level["steps"])))
	_f4(
		b, 16, Vector4(map.height_origin.x, map.height_origin.y, map.height_step, map.water_surface)
	)
	b.encode_s32(32, map.height_cells.x)
	b.encode_s32(36, map.height_cells.y)
	b.encode_s32(40, size.x)
	b.encode_s32(44, size.y)
	_f4(b, 48, Vector4(map.mask_origin.x, map.mask_origin.y, map.mask_per_unit, map.lift))
	_f4(b, 64, Vector4(map.sun_xz.x, map.sun_xz.y, map.tan_elevation, texel))
	_f4(b, 80, Vector4(float(level["bias"]), float(level["floor"]), 0.0, 0.0))
	var roofs_on := 0.0 if map.roofs.is_empty() else 1.0
	_f4(b, 96, Vector4(map.roofs_origin.x, map.roofs_origin.y, map.roofs_per_unit, roofs_on))
	return b


static func _f4(b: PackedByteArray, at: int, v: Vector4) -> void:
	b.encode_float(at, v.x)
	b.encode_float(at + 4, v.y)
	b.encode_float(at + 8, v.z)
	b.encode_float(at + 12, v.w)


## Switches the shaders' far shadow off and frees the baked levels a drawn frame later (a frame
## already queued may still sample them).
func free_all() -> void:
	if not _added.is_empty():
		register_off()
	if not _textures.is_empty():
		RenderingServer.frame_post_draw.connect(
			_free_after_frame.bind(_textures.duplicate(), _wrappers.duplicate()), CONNECT_ONE_SHOT
		)
	_wrappers.clear()
	_textures.clear()
	_levels.clear()
	_inputs.clear()
	_readback = PackedByteArray()
	_done = false
	_ok = false


## After the frame that switched the far shadow off: the `wrappers` (kept alive until then), then
## the levels on the render thread.
static func _free_after_frame(textures: Array[RID], wrappers: Array[Texture2DRD]) -> void:
	wrappers.clear()  # their server textures go first, queued before the call below
	RenderingServer.call_on_render_thread(_free_textures.bind(textures))


static func _free_textures(textures: Array[RID]) -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		return
	for rid in textures:
		if rid.is_valid():
			rd.free_rid(rid)
