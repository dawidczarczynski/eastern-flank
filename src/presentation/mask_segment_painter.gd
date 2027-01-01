class_name MaskSegmentPainter
extends RefCounted
## The segment rule of the vegetation masks on the GPU (TASK-275g): the road and river ribbons of
## VegetationMasks (habitat codes) and of the forest keep-off mask (LandCoverForestMaskSource)
## painted by a compute pass instead of a GDScript loop over every texel of every segment's box.
## A texel whose centre lies within a segment's near reach gets the near code, within its far reach
## the far code; the codes combine like VegetationMasks.paint (keep-off 255 wins, else the larger
## code, the base byte's flags kept). The bytes are identical to VegetationMasks._paint_segment
## (mask_segments.glsl says why); tests/unit/test_mask_segment_painter.gd compares them on the GPU.
##
## Usage (a worker thread may do all of it): `var painter := MaskSegmentPainter.new(area,
## per_unit, size)`, add_line / add_segment for every segment, then `paint(bytes)`, which returns
## the painted bytes. Without a RenderingDevice (headless, Compatibility) or when the pass fails,
## `paint` paints on the CPU with the reference rule (same bytes) and `used_gpu` stays false:
## silently when available() never started the GPU thread (headless tests run this batched path),
## with a warning naming the cause when a started GPU pass fails.
## The passes run on one local RenderingDevice owned by one GPU thread for one map build (started
## by available(), freed by release() once the build's masks are made – TASK-275p – or when the
## scene tree goes away): its shaders and pipelines are made once per build, never a device per
## pass, and it never touches the frame's device.
## A pass waits for its one readback (load time only). Every request gets its answer (a result,
## empty on a failure, or empty when the thread stops), so a caller never waits for a gone thread.

const SEGMENTS_SHADER := "res://assets/shaders/mask_segments.glsl"
const RESOLVE_SHADER := "res://assets/shaders/mask_resolve.glsl"
const GROUP := 64
## Segments per dispatch (the workgroup count limit of one dimension).
const MAX_GROUPS := 65535

## The shaders' SPIR-V, loaded by available() on the main thread (a resource load on a worker waits
## for the main thread, which is busy building the map then).
static var _segments_spirv: RDShaderSPIRV
static var _resolve_spirv: RDShaderSPIRV
## The GPU thread and its request queue ({painter, bytes, done: Semaphore, result}); `_thread`
## and `_stopping` (set before the quit request: no new request is queued) under `_mutex`.
static var _thread: Thread
static var _stopping := false
static var _mutex := Mutex.new()
static var _wake := Semaphore.new()
static var _queue: Array[Dictionary] = []
## GPU thread only: the device, the shaders, the pipelines (paint without / with the forest
## filter, resolve); `_device_failed` (with `_device_error`) once making them failed or a pass hit
## a device error: later passes paint on the CPU.
static var _rd: RenderingDevice
static var _shaders: Array[RID] = []
static var _pipelines: Array[RID] = []
static var _device_failed := false
static var _device_error := ""

## Whether the last paint ran on the GPU, its wall time (ms, request to result, on the caller) and
## the GPU's own part (submit to sync).
var used_gpu := false
var gpu_ms := 0.0
var gpu_busy_ms := 0.0
## Why the last GPU pass failed (empty when it ran or was not tried).
var fail_reason := ""

var _area := Rect2()
var _per_unit := 1.0
var _size := Vector2i.ONE
## Per segment a.x, a.y, b.x, b.y (float32).
var _points := PackedFloat32Array()
## Per segment near reach squared, far reach squared, far reach (doubles, as the reference).
var _limits := PackedFloat64Array()
## Per segment near code | far code << 8.
var _codes := PackedInt32Array()
## The forest filter (set_forest_filter): the cover's raster and the CPU rule.
var _filter_look: CoverLook
var _filter_cpu := Callable()


func _init(area: Rect2, per_unit: float, size: Vector2i) -> void:
	_area = area
	_per_unit = per_unit
	_size = size


## Whether the GPU pass can run here: a RenderingDevice (Forward+ / Mobile) and the imported
## shaders. Call on the main thread (prepare) and pass the answer to the jobs.
static func available() -> bool:
	# MASK_GPU_OFF=1: the CPU path (before / after runs).
	if OS.get_environment("MASK_GPU_OFF") == "1":
		return false
	if RenderingServer.get_rendering_device() == null:
		return false
	if _segments_spirv != null and _resolve_spirv != null:
		_start_thread()
		return true
	for path in [SEGMENTS_SHADER, RESOLVE_SHADER]:
		if not ResourceLoader.exists(path) or not load(path) is RDShaderFile:
			return false
	_segments_spirv = (load(SEGMENTS_SHADER) as RDShaderFile).get_spirv()
	_resolve_spirv = (load(RESOLVE_SHADER) as RDShaderFile).get_spirv()
	if _segments_spirv == null or _resolve_spirv == null:
		return false
	_start_thread()
	return true


## Starts the GPU thread (main thread, once); it stops when the scene tree's root leaves.
static func _start_thread() -> void:
	_mutex.lock()
	if _thread != null or _stopping:
		_mutex.unlock()
		return
	_thread = Thread.new()
	_thread.start(_gpu_loop)
	_mutex.unlock()
	# The device, shaders and pipelines are made at once, while the jobs gather their segments.
	_post({"warm": true})
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null and not tree.root.tree_exiting.is_connected(_stop_thread):
		tree.root.tree_exiting.connect(_stop_thread, CONNECT_ONE_SHOT)


## Frees the GPU mask device once the map build no longer paints (TASK-275p): stops the thread
## (requests queued before are answered, later passes paint on the CPU with the same bytes), so no
## second device stays alive while the battle plays. The next load's available() starts a new one.
## Main thread.
static func release() -> void:
	var had := _gpu_started()
	var start := Time.get_ticks_usec()
	_stop_thread()
	if had and OS.get_environment("MASK_GPU_VERIFY") == "1":
		print(
			(
				"Mask GPU device released: thread joined, device freed in %.1f ms"
				% ((Time.get_ticks_usec() - start) / 1000.0)
			)
		)


## Stops the GPU thread: requests queued before the quit are answered (passes still run, later
## ones are answered empty), requests after it are refused by _post (the CPU paints them).
static func _stop_thread() -> void:
	_mutex.lock()
	var thread := _thread
	if thread == null or _stopping:
		_mutex.unlock()
		return
	_stopping = true
	_queue.append({"quit": true})
	_mutex.unlock()
	_wake.post()
	thread.wait_to_finish()
	_mutex.lock()
	_thread = null
	_stopping = false
	_mutex.unlock()


## Queues a request for the GPU thread; false (nothing queued) when no thread runs or it stops.
static func _post(request: Dictionary) -> bool:
	_mutex.lock()
	if _thread == null or _stopping:
		_mutex.unlock()
		return false
	_queue.append(request)
	_mutex.unlock()
	_wake.post()
	return true


## Whether available() started the GPU thread (it may be stopping: _post then refuses, and the
## caller warns and paints on the CPU).
static func _gpu_started() -> bool:
	_mutex.lock()
	var started := _thread != null
	_mutex.unlock()
	return started


static func _gpu_loop() -> void:
	while true:
		_wake.wait()
		_mutex.lock()
		var request: Dictionary = _queue.pop_front() if not _queue.is_empty() else {}
		_mutex.unlock()
		if request.is_empty():
			continue
		if request.get("quit", false):
			break
		if request.get("warm", false):
			_make_device()
			continue
		var painter: MaskSegmentPainter = request["painter"]
		if _make_device():
			request["result"] = painter._dispatch(_rd, request["bytes"])
			if painter.fail_reason != "":
				# A device error: no more passes on this device.
				_device_error = painter.fail_reason
				_free_device()
				_device_failed = true
		else:
			painter.fail_reason = "no GPU device (%s)" % _device_error
		(request["done"] as Semaphore).post()
	# Anything still queued is answered empty (its caller paints on the CPU).
	_mutex.lock()
	var left := _queue.duplicate()
	_queue.clear()
	_mutex.unlock()
	for request: Dictionary in left:
		if request.has("done"):
			(request["painter"] as MaskSegmentPainter).fail_reason = "the GPU thread stopped"
			(request["done"] as Semaphore).post()
	_free_device()


## GPU thread: the device, shaders and pipelines, made at the first pass; false when that failed.
static func _make_device() -> bool:
	if _rd != null:
		return true
	if _device_failed:
		return false
	_device_failed = true
	_rd = RenderingServer.create_local_rendering_device()
	if _rd == null:
		_device_error = "no local RenderingDevice"
		return false
	var segments := ComputeShaders.make(_rd, _segments_spirv, SEGMENTS_SHADER)
	var resolve := ComputeShaders.make(_rd, _resolve_spirv, RESOLVE_SHADER)
	_shaders = [segments, resolve]
	if not segments.is_valid() or not resolve.is_valid():
		_device_error = "the mask shaders did not compile"
		_free_device()
		return false
	for filter: bool in [false, true]:
		var constant := RDPipelineSpecializationConstant.new()
		constant.constant_id = 0
		constant.value = filter
		_pipelines.append(_rd.compute_pipeline_create(segments, [constant]))
	_pipelines.append(_rd.compute_pipeline_create(resolve))
	for pipeline in _pipelines:
		if not pipeline.is_valid():
			_device_error = "a mask pipeline could not be made"
			_free_device()
			return false
	_device_failed = false
	return true


static func _free_device() -> void:
	if _rd == null:
		return
	var rids: Array[RID] = []
	rids.append_array(_shaders)
	rids.append_array(_pipelines)
	# Pipelines before their shaders.
	rids.reverse()
	for rid in rids:
		if rid.is_valid():
			_rd.free_rid(rid)
	_shaders.clear()
	_pipelines.clear()
	_rd.free()
	_rd = null


## Paint a segment only where it runs through or next to forest of `look`
## (LandCoverForestMaskSource._near_forest_cover: `cpu_rule`, Callable(a, b) -> bool, is that rule
## for the CPU path; the GPU evaluates the same with CoverLook.has_forest_weight's arithmetic).
func set_forest_filter(look: CoverLook, cpu_rule: Callable) -> void:
	_filter_look = look
	_filter_cpu = cpu_rule


## Number of segments added.
func count() -> int:
	return _codes.size()


## A polyline with per-point half widths, as VegetationMasks._paint_line: texels within half width
## + `inner` get `inner_code`, within half width + `outer` (if larger) `outer_code`.
func add_line(
	line: PackedVector2Array,
	halves: PackedFloat32Array,
	inner: float,
	inner_code: int,
	outer: float,
	outer_code: int
) -> void:
	for k in line.size() - 1:
		var half := maxf(halves[k], halves[k + 1]) if halves.size() > k + 1 else 0.0
		var near := half + inner
		add_segment(line[k], line[k + 1], near, inner_code, maxf(near, half + outer), outer_code)


## One segment a-b: `near_code` within `near`, `far_code` within `far` (>= near; 0 = no code).
func add_segment(
	a: Vector2, b: Vector2, near: float, near_code: int, far: float, far_code: int
) -> void:
	_points.append(a.x)
	_points.append(a.y)
	_points.append(b.x)
	_points.append(b.y)
	_limits.append(near * near)
	_limits.append(far * far)
	_limits.append(far)
	_codes.append(near_code | (far_code << 8))


## The bytes (L8, `size` texels over `area`) with every segment painted over them; `gpu` false
## paints on the CPU, as does a painter whose GPU thread available() never started (no warning).
func paint(bytes: PackedByteArray, gpu := true) -> PackedByteArray:
	used_gpu = false
	fail_reason = ""
	if _codes.is_empty():
		return bytes
	if gpu and _gpu_started():
		var start := Time.get_ticks_usec()
		var result := _paint_gpu(bytes)
		if result.size() == bytes.size():
			used_gpu = true
			gpu_ms = (Time.get_ticks_usec() - start) / 1000.0
			if OS.get_environment("MASK_GPU_VERIFY") == "1":
				_verify(bytes, result)
			return result
		if fail_reason == "":
			fail_reason = "readback of %d bytes, expected %d" % [result.size(), bytes.size()]
		push_warning("MaskSegmentPainter: GPU pass failed (%s), painting on the CPU" % fail_reason)
	return paint_cpu(bytes)


## The reference rule on the CPU (VegetationMasks._paint_segment for every segment).
func paint_cpu(bytes: PackedByteArray) -> PackedByteArray:
	var result := bytes.duplicate()
	for s in _codes.size():
		var a := Vector2(_points[s * 4], _points[s * 4 + 1])
		var b := Vector2(_points[s * 4 + 2], _points[s * 4 + 3])
		if _filter_cpu.is_valid() and not _filter_cpu.call(a, b):
			continue
		var far := _limits[s * 3 + 2]
		var lo := ((a.min(b) - Vector2.ONE * far - _area.position) * _per_unit).floor()
		var hi := ((a.max(b) + Vector2.ONE * far - _area.position) * _per_unit).ceil()
		var x0 := maxi(int(lo.x), 0)
		var z0 := maxi(int(lo.y), 0)
		var x1 := mini(int(hi.x), _size.x - 1)
		var z1 := mini(int(hi.y), _size.y - 1)
		var ab := b - a
		var length_squared := ab.length_squared()
		var near_squared := _limits[s * 3]
		var far_squared := _limits[s * 3 + 1]
		var near_code := _codes[s] & 0xFF
		var far_code := (_codes[s] >> 8) & 0xFF
		for pz in range(z0, z1 + 1):
			var cz := _area.position.y + (pz + 0.5) / _per_unit
			var row := pz * _size.x
			for px in range(x0, x1 + 1):
				var c := Vector2(_area.position.x + (px + 0.5) / _per_unit, cz)
				var t := 0.0
				if length_squared > 0.0:
					t = clampf((c - a).dot(ab) / length_squared, 0.0, 1.0)
				var d := c.distance_squared_to(a + ab * t)
				if d < near_squared:
					result[row + px] = VegetationMasks.paint(result[row + px], near_code)
				elif d < far_squared and far_code != 0:
					result[row + px] = VegetationMasks.paint(result[row + px], far_code)
	return result


## MASK_GPU_VERIFY=1: the GPU bytes against the CPU reference, printed (`Mask GPU verify: ...`).
func _verify(bytes: PackedByteArray, gpu_result: PackedByteArray) -> void:
	var start := Time.get_ticks_usec()
	var reference := paint_cpu(bytes)
	var cpu_ms := (Time.get_ticks_usec() - start) / 1000.0
	var differ := 0
	var changed := 0
	for k in reference.size():
		if reference[k] != gpu_result[k]:
			differ += 1
		if reference[k] != bytes[k]:
			changed += 1
	print(
		(
			(
				"Mask GPU verify: %d segments, %d texels, %d painted, %d differ;"
				+ " GPU pass %.1f ms (busy %.1f ms), CPU %.1f ms"
			)
			% [_codes.size(), reference.size(), changed, differ, gpu_ms, gpu_busy_ms, cpu_ms]
		)
	)


## Hands the pass to the GPU thread and waits for it; empty when it failed (or no thread runs).
func _paint_gpu(bytes: PackedByteArray) -> PackedByteArray:
	var request := {"painter": self, "bytes": bytes, "done": Semaphore.new()}
	if not _post(request):
		fail_reason = "the GPU thread is not running (stopped with the scene tree)"
		return PackedByteArray()
	(request["done"] as Semaphore).wait()
	return request.get("result", PackedByteArray())


## GPU thread: one pass on `rd` with the shared shaders and pipelines.
func _dispatch(rd: RenderingDevice, bytes: PackedByteArray) -> PackedByteArray:
	var rids: Array[RID] = []
	var segments := _shaders[0]
	var resolve := _shaders[1]
	# The texel centres as the reference computes them (double, then float32 in the Vector2).
	var columns := PackedFloat32Array()
	columns.resize(_size.x)
	for px in _size.x:
		columns[px] = _area.position.x + (px + 0.5) / _per_unit
	var rows := PackedFloat32Array()
	rows.resize(_size.y)
	for pz in _size.y:
		rows[pz] = _area.position.y + (pz + 0.5) / _per_unit
	var total := _size.x * _size.y
	var words := ceili(total / 4.0)
	var padded := bytes.duplicate()
	padded.resize(words * 4)
	var filter := _filter_buffers()
	# Bindings: points, limits, codes, columns, rows, painted codes (cleared on the GPU, no
	# upload), bytes, filter cells / frame.
	var contents: Array[PackedByteArray] = [
		_points.to_byte_array(),
		_limits.to_byte_array(),
		_codes.to_byte_array(),
		columns.to_byte_array(),
		rows.to_byte_array(),
		PackedByteArray(),
		padded,
		filter[0],
		filter[1],
	]
	var buffers: Array[RID] = []
	for k in contents.size():
		var bytes_size := total * 4 if k == 5 else contents[k].size()
		var buffer := rd.storage_buffer_create(bytes_size, contents[k])
		buffers.append(buffer)
		rids.append(buffer)
		if not buffer.is_valid():
			fail_reason = ("storage buffer %d of %d bytes could not be allocated" % [k, bytes_size])
			_free(rd, rids)
			return PackedByteArray()
	rd.buffer_clear(buffers[5], 0, total * 4)
	var paint_uniforms: Array[RDUniform] = []
	for binding in 6:
		paint_uniforms.append(_uniform(binding, buffers[binding]))
	paint_uniforms.append(_uniform(6, buffers[7]))
	paint_uniforms.append(_uniform(7, buffers[8]))
	var paint_set := rd.uniform_set_create(paint_uniforms, segments, 0)
	var resolve_set := rd.uniform_set_create(
		[_uniform(0, buffers[5]), _uniform(1, buffers[6])], resolve, 0
	)
	var paint_pipeline := _pipelines[1 if _filter_look != null else 0]
	var resolve_pipeline := _pipelines[2]
	rids.append_array([paint_set, resolve_set])
	if not paint_set.is_valid() or not resolve_set.is_valid():
		fail_reason = "a uniform set could not be made"
		_free(rd, rids)
		return PackedByteArray()
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, paint_pipeline)
	rd.compute_list_bind_uniform_set(list, paint_set, 0)
	var count_segments := _codes.size()
	var first := 0
	while first < count_segments:
		var groups := mini(count_segments - first, MAX_GROUPS)
		# origin (2 floats), per_unit, size x / y, count, first, pad: 32 bytes.
		var block := (
			PackedFloat32Array([_area.position.x, _area.position.y, _per_unit]).to_byte_array()
		)
		block.append_array(
			PackedInt32Array([_size.x, _size.y, count_segments, first, 0]).to_byte_array()
		)
		rd.compute_list_set_push_constant(list, block, block.size())
		rd.compute_list_dispatch(list, groups, 1, 1)
		first += groups
	rd.compute_list_add_barrier(list)
	rd.compute_list_bind_compute_pipeline(list, resolve_pipeline)
	rd.compute_list_bind_uniform_set(list, resolve_set, 0)
	var resolve_block := PackedInt32Array([total, 0, 0, 0]).to_byte_array()
	rd.compute_list_set_push_constant(list, resolve_block, resolve_block.size())
	rd.compute_list_dispatch(list, ceili(float(words) / GROUP), 1, 1)
	rd.compute_list_end()
	var busy := Time.get_ticks_usec()
	rd.submit()
	rd.sync()
	gpu_busy_ms = (Time.get_ticks_usec() - busy) / 1000.0
	var result := rd.buffer_get_data(buffers[6])
	_free(rd, rids)
	result.resize(total)
	return result


## The forest filter's buffers: the raster kinds (padded to words) and its frame (Cover in
## mask_segments.glsl); 16 bytes each without a filter.
func _filter_buffers() -> Array[PackedByteArray]:
	var empty := PackedByteArray()
	empty.resize(16)
	if _filter_look == null:
		return [empty, empty.duplicate()]
	var raster := _filter_look.raster()
	var cells: PackedByteArray = (raster["cells"] as PackedByteArray).duplicate()
	cells.resize(maxi(16, ceili(cells.size() / 4.0) * 4))
	var origin: Vector2 = raster["origin"]
	var rect: Rect2 = raster["rect"]
	var floats := PackedFloat32Array(
		[origin.x, origin.y, rect.position.x, rect.position.y, rect.size.x, rect.size.y]
	)
	var frame := floats.to_byte_array()
	frame.append_array(PackedInt32Array([raster["width"], raster["height"]]).to_byte_array())
	frame.append_array(PackedFloat64Array([raster["inverse_cell"]]).to_byte_array())
	frame.append_array(PackedInt32Array([LandCover.Kind.FOREST, 0]).to_byte_array())
	return [cells, frame]


static func _uniform(binding: int, buffer: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	uniform.binding = binding
	uniform.add_id(buffer)
	return uniform


static func _free(rd: RenderingDevice, rids: Array[RID]) -> void:
	for k in range(rids.size() - 1, -1, -1):
		if rids[k].is_valid():
			rd.free_rid(rids[k])
