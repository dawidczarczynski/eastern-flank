# gdlint: disable=max-public-methods
class_name DamageField
extends RefCounted
## The damage field (TASK-238, ADR 0036 decision 7): one RGBA8 texture over the map – R scorch,
## G crater depth, B vegetation destroyed / burnt, A run over by vehicles (`lanes`, battle look) –
## that the terrain, the near heights and every vegetation layer read (assets/shaders/
## damage_field.gdshaderinc). Destruction costs a stamp per event, never a node or a per-frame
## loop: a stamp (DamageStamp) is drawn into the texture by a compute pass
## (assets/shaders/damage_stamp.glsl) once, so a field of 5 000 craters draws at the cost of an
## empty one.
##
## The reference: the same stamps folded per texel in GDScript (DamageStamp.apply, lazily, only
## for the texels a query touches, cached) answers the CPU queries – the crater depth under a unit,
## NearHeightCache.height_at, the forest reference – and the tests; it needs no GPU. Without a
## RenderingDevice (headless, Compatibility) the globals stay off and the view draws no damage.
## The stamps are kept in order (stamps()), so a rebuilt map or a replay re-stamps the same picture
## (DamageHistory). Lanes (channel A) are look only and grow with every move, so they never enter
## the reference: they wait in a list of their own (lane_stamps()) for a rebuild, no query walks
## them.

## Real metres per texel (the field covers the map rect it is made for).
const TEXEL_M := 4.0
## The deepest crater floor the G channel holds (world units); overlapping craters add up to it.
const DEPTH_MAX := 0.06
const SHADER_PATH := "res://assets/shaders/damage_stamp.glsl"
const GROUP := 8
## Bytes of one stamp's push constant (damage_stamp.glsl `Stamp`).
const PUSH_BYTES := 64
## Texels per side of a bin of the reference's stamp index.
const BIN := 8
## DAMAGE_VERIFY=1 compares the GPU texture with the reference after each flush (prints).
const VERIFY_ENV := "DAMAGE_VERIFY"
const VERIFY_STAMPS := 300
## Stamps sent to the GPU per drawn frame at most: a rebuild of thousands of stamps (a replay, a
## quality change) is spread over frames instead of one long hitch; a live event adds 1-5.
const STAMPS_PER_FRAME := 192
## Cached reference texels kept at most (the cache is cleared beyond).
const CACHE_MAX := 65536
## Lanes kept for a rebuild at most: past it the oldest quarter is forgotten (still on the GPU).
const LANES_MAX := 20000

static var _added: Dictionary = {}
static var _dummy: ImageTexture
## Told of every new crater: Callable(center: Vector2, reach: float) (TerrainNear); invalid: nobody.
var crater_listener := Callable()

## World x, z of the first texel's corner, world units per texel, texels.
var origin := Vector2.ZERO
var texel := 1.0
var size := Vector2i.ONE
## Whether the vegetation reads channel A (TASK-317f, battle look; set before start()): damage_on is
## 2 and the channel is cleared first, as its content is undefined after the upload (see _verify).
var lanes := false

var _stamps: Array[Dictionary] = []
## Vector2i bin -> PackedInt32Array of stamp indices (ascending).
var _bins: Dictionary = {}
## Vector2i texel -> Vector4i bytes (the reference's folded texels).
var _cache: Dictionary = {}
var _lane_stamps: Array[Dictionary] = []
## The strips of `_lane_stamps`, so that a way driven again is stamped once.
var _lane_keys: Dictionary = {}

## GPU side. Main thread: stamps not yet sent, whether the GPU side was asked for and is known to
## exist (set from the render thread through call_deferred), the globals' wrapper. `_gpu` is
## written and read only on the render thread (its calls run in the order they were queued).
var _pending: Array[Dictionary] = []
var _gpu_wanted := false
var _created := false
var _gpu: Gpu
var _wrapper: Texture2DRD
var _bound := false


## The render-thread side: the texture, the stamp pass, whether it was made (and not yet freed).
class Gpu:
	extends RefCounted
	var texture := RID()
	var shader := RID()
	var pipeline := RID()
	var uniform_set := RID()
	var ready := false


## A field over `rect` (world x, z) with texels of `texel_units` world units (default TEXEL_M).
func _init(rect: Rect2, texel_units := 0.0) -> void:
	texel = texel_units if texel_units > 0.0 else MapScale.to_units(TEXEL_M)
	origin = rect.position
	size = Vector2i(maxi(1, ceili(rect.size.x / texel)), maxi(1, ceili(rect.size.y / texel)))


## Registers the global uniforms with the field off (before any world material is drawn).
static func register_off() -> void:
	if _dummy == null:
		var blank := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		blank.fill(Color(0.0, 0.0, 0.0, 0.0))
		_dummy = ImageTexture.create_from_image(blank)
	_global(&"damage_on", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
	_global(&"damage_map", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _dummy)
	_global(&"damage_rect", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(0, 0, 1, 1))
	_global(&"damage_depth_max", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)


static func _global(param: StringName, type_id: int, value: Variant) -> void:
	# global_shader_parameter_get_list() is editor-only, so remember what was added.
	if _added.has(param):
		RenderingServer.global_shader_parameter_set(param, value)
	else:
		RenderingServer.global_shader_parameter_add(param, type_id, value)
		_added[param] = true


## The field of a rebuilt map over `rect`: `old`'s stamps drawn again (a quality change in the
## arena), its GPU side freed; started on the GPU when one is there. `with_lanes`: `lanes`.
static func replace(old: DamageField, rect: Rect2, with_lanes := false) -> DamageField:
	var field := DamageField.new(rect)
	field.lanes = with_lanes
	if old != null:
		for stamp in old.stamps() + old.lane_stamps():
			field.add(stamp)
		old.free_all()
	field.start()
	return field


## Whether the GPU stamp pass can run here: a RenderingDevice and the imported compute shader.
static func available() -> bool:
	if RenderingServer.get_rendering_device() == null:
		return false
	return ResourceLoader.exists(SHADER_PATH) and load(SHADER_PATH) is RDShaderFile


## The shader rect: x, z of the first texel's corner, texels per unit, units per texel.
func rect_vector() -> Vector4:
	return Vector4(origin.x, origin.y, 1.0 / texel, texel)


# --- Stamps and the reference ---


## Adds a stamp (DamageStamp.make); it reaches the GPU at the next process().
func add(stamp: Dictionary) -> void:
	if stamp["kind"] == DamageStamp.Kind.LANE:
		_add_lane(stamp)
		return
	var index := _stamps.size()
	_stamps.append(stamp)
	var rect := texel_rect(stamp)
	if rect.has_area():
		var first := Vector2i(rect.position.x / BIN, rect.position.y / BIN)
		var last := Vector2i((rect.end.x - 1) / BIN, (rect.end.y - 1) / BIN)
		for bj in range(first.y, last.y + 1):
			for bi in range(first.x, last.x + 1):
				var key := Vector2i(bi, bj)
				var list: PackedInt32Array = _bins.get(key, PackedInt32Array())
				list.append(index)
				_bins[key] = list  # packed arrays are values: store the grown copy
	_forget_cached(rect)
	if stamp["kind"] == DamageStamp.Kind.CRATER and crater_listener.is_valid():
		crater_listener.call(stamp["center"], DamageStamp.bound_radius(stamp))
	if _gpu_wanted:
		_pending.append(stamp)


func _add_lane(stamp: Dictionary) -> void:
	var key := [stamp["center"], stamp["along"], stamp["radius"]]
	if _lane_keys.has(key):
		return
	if _lane_stamps.size() >= LANES_MAX:
		@warning_ignore("integer_division")
		_lane_stamps = _lane_stamps.slice(LANES_MAX / 4)
		_lane_keys.clear()
		for kept in _lane_stamps:
			_lane_keys[[kept["center"], kept["along"], kept["radius"]]] = true
	_lane_keys[key] = true
	_lane_stamps.append(stamp)
	if _gpu_wanted:
		_pending.append(stamp)


## Drops the cached reference texels inside `rect` (all of them past CACHE_MAX).
func _forget_cached(rect: Rect2i) -> void:
	if _cache.is_empty() or not rect.has_area():
		return
	if _cache.size() > CACHE_MAX:
		_cache.clear()
	elif rect.get_area() < _cache.size():
		for j in range(rect.position.y, rect.end.y):
			for i in range(rect.position.x, rect.end.x):
				_cache.erase(Vector2i(i, j))
	else:
		for t: Vector2i in _cache.keys():
			if rect.has_point(t):
				_cache.erase(t)


## Adds the field kinds (crater, scorch, burnt) of GroundMarks `marks`; returns how many.
func add_marks(marks: Array[Dictionary]) -> int:
	var count := 0
	for mark in marks:
		if not DamageStamp.is_field_kind(mark["kind"]):
			continue
		add(DamageStamp.from_mark(mark, DEPTH_MAX))
		count += 1
	return count


## The stamps in the order they were drawn, without the lanes.
func stamps() -> Array[Dictionary]:
	return _stamps


## The lanes in the order they were drawn (they only write A, so their place among the others does
## not matter).
func lane_stamps() -> Array[Dictionary]:
	return _lane_stamps


## Channel A at world `p` by the lanes' own formula, not by texels (walks every lane: tests only).
func lane_at(p: Vector2) -> float:
	var value := Vector4.ZERO
	for stamp in _lane_stamps:
		value = DamageStamp.apply(stamp, p, value)
	return value.w


## The texels a stamp can change (clipped to the field; may be empty).
func texel_rect(stamp: Dictionary) -> Rect2i:
	if stamp["kind"] == DamageStamp.Kind.BLANK:
		return Rect2i(Vector2i.ZERO, size)
	var center: Vector2 = stamp["center"]
	var reach := DamageStamp.bound_radius(stamp)
	var lo := ((center - Vector2.ONE * reach - origin) / texel).floor()
	var hi := ((center + Vector2.ONE * reach - origin) / texel).ceil()
	var first := Vector2i(clampi(int(lo.x), 0, size.x), clampi(int(lo.y), 0, size.y))
	var end := Vector2i(clampi(int(hi.x), 0, size.x), clampi(int(hi.y), 0, size.y))
	return Rect2i(first, end - first)


## World x, z of a texel's centre.
func texel_center(t: Vector2i) -> Vector2:
	return origin + (Vector2(t) + Vector2(0.5, 0.5)) * texel


## The bytes of texel `t` (0..255 each; zero off the field): every stamp that reaches it, in order;
## A stays 0 (lane_at).
func texel_bytes(t: Vector2i) -> Vector4i:
	if t.x < 0 or t.y < 0 or t.x >= size.x or t.y >= size.y:
		return Vector4i.ZERO
	if _cache.has(t):
		return _cache[t]
	var indices: PackedInt32Array = _bins.get(Vector2i(t.x / BIN, t.y / BIN), PackedInt32Array())
	var value := Vector4i.ZERO
	if not indices.is_empty():
		var q := texel_center(t)
		var v := Vector4.ZERO
		for n in indices:
			var stamp := _stamps[n]
			if not texel_rect(stamp).has_point(t):
				continue
			v = Vector4(DamageStamp.quantize(DamageStamp.apply(stamp, q, v))) / 255.0
		value = DamageStamp.quantize(v)
	_cache[t] = value
	return value


## The field at world (x, z), 0..1 per channel, bilinear between texel centres (damage_sample).
func sample(p: Vector2) -> Vector4:
	var f := (p - origin) / texel - Vector2(0.5, 0.5)
	var i := Vector2i(floori(f.x), floori(f.y))
	var t := f - Vector2(i)
	var a := Vector4(texel_bytes(i)) / 255.0
	var b := Vector4(texel_bytes(i + Vector2i(1, 0))) / 255.0
	var c := Vector4(texel_bytes(i + Vector2i(0, 1))) / 255.0
	var d := Vector4(texel_bytes(i + Vector2i(1, 1))) / 255.0
	return a.lerp(b, t.x).lerp(c.lerp(d, t.x), t.y)


## The crater depth at world (x, z), world units (damage_depth).
func depth_at(x: float, z: float) -> float:
	if _stamps.is_empty():
		return 0.0
	return sample(Vector2(x, z)).y * DEPTH_MAX


## The state of a vegetation item of `cell` standing at `p` (damage_item_at).
func item_at(p: Vector2, cell: Vector2i) -> int:
	if _stamps.is_empty():
		return DamageStamp.INTACT
	return DamageStamp.item_state(sample(p).z, DamageStamp.item_threshold(cell))


## The reference texels of `rect` (row-major RGBA8; tests, the GPU check).
func raster(rect: Rect2i) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(rect.size.x * rect.size.y * 4)
	var at := 0
	for j in range(rect.position.y, rect.end.y):
		for i in range(rect.position.x, rect.end.x):
			var v := texel_bytes(Vector2i(i, j))
			bytes[at] = v.x
			bytes[at + 1] = v.y
			bytes[at + 2] = v.z
			bytes[at + 3] = v.w
			at += 4
	return bytes


## The union of the texels every stamp can change (empty without stamps).
func touched_rect() -> Rect2i:
	var result := Rect2i()
	for stamp in _stamps:
		var rect := texel_rect(stamp)
		if not rect.has_area():
			continue
		result = rect if not result.has_area() else result.merge(rect)
	return result


# --- GPU ---


## Creates the texture and the stamp pass on the render thread (cleared, every stamp so far queued
## again); false without a RenderingDevice. The globals point at it from the first process()
## after the render thread made it.
func start() -> bool:
	if not available():
		return false
	_gpu_wanted = true
	_pending = _stamps + _lane_stamps
	if lanes:
		_pending.push_front(DamageStamp.make(DamageStamp.Kind.BLANK, Vector2.ZERO, 1.0, 0.0, 0))
	_gpu = Gpu.new()
	RenderingServer.call_on_render_thread(_create.bind(_gpu, size, _on_created))
	# Every drawn frame, also while the scene is paused (screenshot runs).
	RenderingServer.frame_pre_draw.connect(process)
	return true


## Render thread only: the field's RenderingDevice texture (valid in any render-thread call queued
## after start(), until free_all()); an invalid RID before, without a GPU or after it.
func rd_texture() -> RID:
	return _gpu.texture if _gpu != null and _gpu.ready else RID()


## The values a compute pass's block carries (the uniforms of damage_field.gdshaderinc by name).
func block_values() -> Dictionary:
	return {
		&"damage_on": _on_value() if _gpu_wanted else 0.0,
		&"damage_rect": rect_vector(),
		&"damage_depth_max": DEPTH_MAX,
	}


## Main thread, before every drawn frame (RenderingServer.frame_pre_draw): binds the globals once
## the texture exists and sends up to STAMPS_PER_FRAME of the pending stamps to the GPU (one
## compute list; nothing when none is pending).
func process() -> void:
	if not _gpu_wanted or not _created:
		return
	if not _bound:
		_bound = true
		_wrapper = Texture2DRD.new()
		_wrapper.texture_rd_rid = _gpu.texture  # made before _created was set (call_deferred)
		_global(&"damage_map", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _wrapper)
		_global(&"damage_rect", RenderingServer.GLOBAL_VAR_TYPE_VEC4, rect_vector())
		_global(&"damage_depth_max", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, DEPTH_MAX)
		_global(&"damage_on", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, _on_value())
	if _pending.is_empty():
		return
	var bytes := PackedByteArray()
	var groups := PackedInt32Array()
	var sent := mini(_pending.size(), STAMPS_PER_FRAME)
	for n in sent:
		var stamp := _pending[n]
		var rect := texel_rect(stamp)
		if not rect.has_area():
			continue
		bytes.append_array(push_constant(stamp, rect))
		groups.append(ceili(rect.size.x / float(GROUP)))
		groups.append(ceili(rect.size.y / float(GROUP)))
	_pending = _pending.slice(sent)
	if groups.is_empty():
		return
	var verify := Callable()
	if _pending.is_empty() and OS.get_environment(VERIFY_ENV) != "":
		verify = _print_verify
	RenderingServer.call_on_render_thread(_flush.bind(_gpu, bytes, groups, verify))


## damage_on: 1 a field, 2 one whose lanes count.
func _on_value() -> float:
	return 2.0 if lanes else 1.0


## Stamps not yet sent to the GPU (process() sends STAMPS_PER_FRAME per frame).
func pending_count() -> int:
	return _pending.size()


## The push constant of one stamp over `rect` (damage_stamp.glsl `Stamp`).
func push_constant(stamp: Dictionary, rect: Rect2i) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(PUSH_BYTES)
	var center: Vector2 = stamp["center"]
	var phases := DamageStamp.edge_phases(stamp["seed"])
	var along: Vector2 = stamp.get("along", Vector2.ZERO)
	var at := CompactedScatterLayer.put_f4(b, 0, Vector4(origin.x, origin.y, texel, 0.0))
	at = CompactedScatterLayer.put_f4(
		b, at, Vector4(center.x, center.y, stamp["radius"], stamp["strength"])
	)
	at = CompactedScatterLayer.put_f4(b, at, Vector4(phases.x, phases.y, along.x, along.y))
	CompactedScatterLayer.put_i4(
		b, at, rect.position.x, rect.position.y, int(stamp["kind"]), rect.size.x
	)
	return b


## Render thread: the texture (cleared), the pipeline and its uniform set into `gpu`; tells the
## main thread through `done` (call_deferred) when they exist.
static func _create(gpu: Gpu, texels: Vector2i, done: Callable) -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		return
	var file := load(SHADER_PATH) as RDShaderFile
	var spirv := file.get_spirv() if file != null else null
	if spirv == null or spirv.compile_error_compute != "":
		push_error("damage_stamp.glsl: %s" % (spirv.compile_error_compute if spirv else "none"))
		return
	gpu.shader = ComputeShaders.make(rd, spirv, SHADER_PATH)
	gpu.pipeline = rd.compute_pipeline_create(gpu.shader) if gpu.shader.is_valid() else RID()
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	format.width = texels.x
	format.height = texels.y
	format.usage_bits = (
		RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
		| RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	)
	var zero := PackedByteArray()
	zero.resize(texels.x * texels.y * 4)  # all channels 0 (texture_clear left A at 1 on the RX 580)
	gpu.texture = rd.texture_create(format, RDTextureView.new(), [zero])
	if not gpu.texture.is_valid() or not gpu.pipeline.is_valid():
		push_error("DamageField: no %dx%d RGBA8 storage texture or pipeline" % [texels.x, texels.y])
		return
	var image := RDUniform.new()
	image.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	image.binding = 0
	image.add_id(gpu.texture)
	gpu.uniform_set = rd.uniform_set_create([image], gpu.shader, 0)
	gpu.ready = gpu.uniform_set.is_valid()
	if gpu.ready:
		done.call_deferred(gpu)


## Main thread: the render thread made `gpu` (ignored when the field was freed or restarted since).
func _on_created(gpu: Gpu) -> void:
	if gpu == _gpu and _gpu_wanted:
		_created = true


## Render thread: one dispatch per stamp, a barrier between them (a stamp reads what the one
## before it wrote); with `verify`, the texture is read back and handed to it (main thread).
static func _flush(
	gpu: Gpu, bytes: PackedByteArray, groups: PackedInt32Array, verify: Callable
) -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd == null or not gpu.ready:
		return
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, gpu.pipeline)
	rd.compute_list_bind_uniform_set(list, gpu.uniform_set, 0)
	for n in groups.size() / 2:
		if n > 0:
			rd.compute_list_add_barrier(list)
		var push := bytes.slice(n * PUSH_BYTES, (n + 1) * PUSH_BYTES)
		rd.compute_list_set_push_constant(list, push, PUSH_BYTES)
		rd.compute_list_dispatch(list, groups[n * 2], groups[n * 2 + 1], 1)
	rd.compute_list_end()
	if verify.is_valid():
		verify.call_deferred(rd.texture_get_data(gpu.texture, 0))


## Main thread (DAMAGE_VERIFY): prints the readback against the reference.
func _print_verify(data: PackedByteArray) -> void:
	print(_verify(data))


## The GPU texture `data` (RGBA8, whole field) against the reference at a few texels of every
## stamp (its centre and a ring around it, at most VERIFY_STAMPS stamps).
func _verify(data: PackedByteArray) -> String:
	if data.size() != size.x * size.y * 4 or _stamps.is_empty():
		return "Damage field verify: no data (%d bytes) or no stamps" % data.size()
	var worst := 0
	var off := 0
	var checked := 0
	var example := ""
	var alpha := Vector2i(255, 0)
	var step := maxi(1, _stamps.size() / VERIFY_STAMPS)
	for n in range(0, _stamps.size(), step):
		var stamp := _stamps[n]
		var center: Vector2 = stamp["center"]
		var radius: float = stamp["radius"]
		for k in 9:
			var p := center
			if k > 0:
				p += Vector2.from_angle(k * TAU / 8.0) * radius * (0.4 + 0.15 * k)
			var t := Vector2i(((p - origin) / texel).floor())
			if t.x < 0 or t.y < 0 or t.x >= size.x or t.y >= size.y:
				continue
			var reference := texel_bytes(t)
			var at := (t.y * size.x + t.x) * 4
			# R, G, B. A is read only with `lanes`, which clear it first: on the RX 580
			# (D3D12) texels no stamp wrote read A = 255 despite the zeroed upload, while a
			# stamp writing A = 0.5 reads back 128 (TASK-238 probe) – the readback is right, the
			# upload's alpha is not kept.
			for c in 3:
				var diff := absi(int(data[at + c]) - reference[c])
				worst = maxi(worst, diff)
				if diff > 2:
					off += 1
					if example == "":
						example = (
							"texel %s gpu %s ref %s" % [t, data.slice(at, at + 4), reference]
						)
			alpha = Vector2i(mini(alpha.x, data[at + 3]), maxi(alpha.y, data[at + 3]))
			checked += 1
	return (
		(
			"Damage field verify: %d stamps, %d texels checked, worst byte diff %d, %d channels"
			+ " off by > 2 %s; GPU alpha %d..%d"
		)
		% [_stamps.size(), checked, worst, off, example, alpha.x, alpha.y]
	)


## Switches the globals off and frees the GPU side on the render thread. The free is queued after
## the creation whatever happened on the main thread meanwhile (render-thread calls run in order),
## so nothing leaks when the field goes before the render thread made it, nor at exit. The globals'
## wrapper is dropped first: its server texture is freed before the RD texture it points at.
func free_all() -> void:
	if _bound:
		register_off()
	_bound = false
	if RenderingServer.frame_pre_draw.is_connected(process):
		RenderingServer.frame_pre_draw.disconnect(process)
	_gpu_wanted = false
	_created = false
	_pending.clear()
	_wrapper = null
	if _gpu != null:
		RenderingServer.call_on_render_thread(_free_gpu.bind(_gpu))
	_gpu = null


## Render thread: the uniform set, the pipeline, the texture and the shader (RenderingDevice
## defers the actual destruction until no frame in flight uses them).
static func _free_gpu(gpu: Gpu) -> void:
	gpu.ready = false
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		return
	# Dependants first: a uniform set or pipeline left over would be freed with its texture or
	# shader anyway, but explicitly is clearer (and no "leaked RID" at exit).
	if gpu.uniform_set.is_valid() and rd.uniform_set_is_valid(gpu.uniform_set):
		rd.free_rid(gpu.uniform_set)
	for rid: RID in [gpu.pipeline, gpu.texture, gpu.shader]:
		if rid.is_valid():
			rd.free_rid(rid)
	gpu.uniform_set = RID()
	gpu.pipeline = RID()
	gpu.texture = RID()
	gpu.shader = RID()
