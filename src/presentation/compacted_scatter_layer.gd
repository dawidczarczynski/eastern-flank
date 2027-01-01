class_name CompactedScatterLayer
extends RefCounted
## One compute-compacted scatter layer (TASK-236, ADR 0036 decision 6; extracted from the full
## forest trees of ADR 0027 amendment 2; GPU_SCATTER_PATTERNS §3): heavy repeated objects cost
## only the ones really standing in range and in view.
##
## Every dispatch a compute shader (a `#[compute]` .glsl that includes
## assets/shaders/scatter_compute.gdshaderinc) runs one thread per cell of a window the owner picks
## (a square of grid cells around the camera, or a stretch of slots along a polyline), derives the
## item of the cell from its hash and the map textures, and appends the items that stand, are in
## range and touch the view (ScatterCull: the frustum with a margin towards the sun) to the list of
## their model. The lists are copied into one MultiMesh per model and drawn with the model's
## ordinary material (an unused slot has a zero basis: COMPACTED_TREES collapses it). The draw count
## of a list follows its count of a few frames ago (async readback) x INSTANCE_MARGIN + SLACK;
## after a jump or a sharp turn (the old counts say nothing about the new view) the whole capacity
## is drawn until the counts of a pass of the new view arrive.
##
## Slots are taken by atomicAdd, so the order of the items in a list changes every pass, and a full
## list drops whichever items come last (an unstable set): capacities are sized for the worst case.
## The order does not matter for motion vectors (TAA / FSR2): the MultiMesh buffers are written
## only through `multimesh_get_buffer_rd_rid`, never `multimesh_set_buffer`, so Godot 4.5 keeps
## them single (no previous half) and both motion-vector passes read the same instance; an item is
## world-anchored, its motion vector is the camera's (verify mode prints the buffer size to check).
##
## Configured by data: the shader, the models (mesh, material, capacity, name), shadows / render
## layers, and the owner's block (binding 3, bytes per dispatch) and textures (bindings 4..).
## Sources (TASK-253b, ADR 0041): further compute shaders that append to the same lists in the same
## pass, each with its own window, block and textures (the tree lines' trees go to the forest's
## full-tree lists: the same models and materials, no draw call more).
## Without a RenderingDevice (headless, the Compatibility renderer) `gpu()` is false and nothing is
## drawn: the owner keeps its fallback (the LOD below takes over). Users: ForestFullTrees (trees),
## ShrubField (near shrub meshes and shrub impostors).

## Most lists (models) a layer has (scatter_compute.gdshaderinc SCATTER_MAX_LISTS).
const MAX_LISTS := 64
## Bytes of an instance in a MultiMesh buffer: a 3D transform (12 floats) and custom data (4).
const INSTANCE_BYTES := 64
## Bytes of the common parameter block (scatter_compute.gdshaderinc ScatterParams).
const PARAMS_BYTES := 16 * 3 + 16 * 6 + 16 * (MAX_LISTS / 4) * 2 + 16 * 2
## Offset of the building mask's window rects (near, far) in the common block (TASK-195b).
const MASK_RECTS_AT := 16 * 3 + 16 * 6 + 16 * (MAX_LISTS / 4) * 2
const COUNTS_BYTES := 4 * MAX_LISTS
## The shader's work group is 8 x 8 cells.
const GROUP := 8
## The frustum test is widened by this share of a cell (the FSR2 / TAA jitter, a camera that moves
## on after the pass was issued). In cells, not metres: world units are not metres on every map (a
## margin of 2 units switched the test off on the real-scale map).
const FRUSTUM_MARGIN_CELLS := 0.5
## A move of more than this share of the window in one pass (the old and the new window barely
## overlap), or a turn of more than JUMP_TURN_DEG, is a jump: the old counts are dropped and the
## whole capacity is drawn until fresh ones arrive. A continuous pan, even a fast one, is not: its
## counts lag a few frames but the margin covers them (a share of 0.1 made every pass of a fast pan
## a jump for the small near-shrub window, which then drew its whole capacity: +3 ms).
const JUMP_SHARE := 0.5
const JUMP_TURN_DEG := 30.0
## Standard deviations of margin on a list's capacity (list_capacity).
const CAPACITY_SIGMAS := 5.0
## The instances drawn of a list: its count a few frames ago times this, plus this many (a camera
## that moves or turns adds items; an older count must not drop one).
const INSTANCE_MARGIN := 1.3
const INSTANCE_SLACK := 16
## First binding of the owner's textures (3 is the owner's block).
const TEXTURE_BINDING := 4
## The building mask's window textures (near, far; TASK-195b, BuildingMask), in every pass and
## source: scatter_compute.gdshaderinc declares them, building_mask.gdshaderinc reads them.
const MASK_BINDING := 16

## Half size (world units) of the warm-up nodes' bounds: bigger than any map.
const WARM_UP_BOUNDS := 10000.0

## The compiled passes by shader path, shared by every layer and source (TASK-274c): making one
## costs 0.3-0.9 s on D3D12 and a shader is often used by two layers or sources. Render thread only.
static var _programs := {}

## Name of the nodes: "<prefix>_<model name>".
var name_prefix := "Scatter"
var cast_shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
## The nodes' render layers (VisualInstance3D.layers).
var layers := 1
## Debug output (the owner's verify switch): what the pass produced now and then.
var verify := false
## Verify mode, render thread: called with the drawn items of every list (Array of PackedByteArray,
## INSTANCE_BYTES each: the transform's three rows, then the custom data) at each report.
var inspect := Callable()

var _shader_path := ""
var _nodes: Array[MultiMeshInstance3D] = []
## add_warm_up's nodes, until end_warm_up.
var _warm: Array[MultiMeshInstance3D] = []
## One per node: the models' first, then those of the shadow meshes.
var _multimeshes: Array[MultiMesh] = []
## Per MultiMesh the list it draws.
var _list_of := PackedInt32Array()
var _capacity := PackedInt32Array()
var _first := PackedInt32Array()
var _total := 0
## Callable() -> Array of Texture2D (or a RenderingDevice texture RID; null: a stand-in): the
## owner's textures, asked once (render thread) when the GPU side is created.
var _textures_of := Callable()
var _block_bytes := 16
var _active := false
var _gpu := false
## The view the frustum test uses (set_view): planes, shadow per height; off without planes.
var _planes := PackedVector4Array()
var _shadow := Vector3.ZERO
## Render-thread resources (created on the first dispatch).
var _rd_ready := false
var _rd_failed := false
var _program: _Program
var _program_path := ""
var _sampler := RID()
var _uniform_set := RID()
var _params_buffer := RID()
var _block_buffer := RID()
var _counts_buffer := RID()
var _out_buffer := RID()
var _list_buffers: Array[RID] = []
var _dummy_textures: Array[ImageTexture] = []
var _frames := 0
## The lists' item counts of an earlier dispatch (async readback); empty until the first arrives.
var _counts := PackedInt32Array()
## Bumped by free_all: readbacks and queued passes of an older generation are ignored.
var _generation := 0
## Passes issued; counts of a pass before `_fresh_from` (a jump) are stale.
var _seq := 0
var _fresh_from := 0
## Jumps seen (verify output).
var _jumps := 0
var _last_camera := Vector3.INF
var _last_forward := Vector3.ZERO
## The sources (add_source) and their render-thread resources.
var _sources: Array[_Source] = []


## A shader, its pipeline and how many layers and sources hold it.
class _Program:
	extends RefCounted
	var shader := RID()
	var pipeline := RID()
	var users := 0


## A further compute shader that appends to the layer's lists (add_source).
class _Source:
	extends RefCounted
	var shader_path := ""
	var block_bytes := 16
	var textures_of := Callable()
	var program: _Program
	var params_buffer := RID()
	var block_buffer := RID()
	var uniform_set := RID()
	var failed := false


## Whether a compute layer can run here with `shader_path`: a RenderingDevice and the imported
## shader.
static func available(shader_path: String) -> bool:
	if RenderingServer.get_rendering_device() == null:
		return false
	return ResourceLoader.exists(shader_path) and load(shader_path) is RDShaderFile


## The capacity of a list: the expected count of `cells` cells that hold its model with
## `probability`, plus CAPACITY_SIGMAS standard deviations and a few.
static func list_capacity(cells: float, probability: float) -> int:
	var expected := cells * probability
	return ceili(expected + CAPACITY_SIGMAS * sqrt(expected) + 8.0)


## The cells of a disk of `radius` on a grid of `spacing` (the expected count, not the window's).
static func disk_cells(radius: float, spacing: float) -> float:
	return PI * radius * radius / (spacing * spacing)


## The square window of grid cells (`spacing`) whose centres may lie within `reach` of `centre`
## (XZ): Rect2i(first cell, counts).
static func window_around(centre: Vector2, reach: float, spacing: float) -> Rect2i:
	var first := Vector2i(
		floori((centre.x - reach) / spacing - 0.5), floori((centre.y - reach) / spacing - 0.5)
	)
	var last := Vector2i(
		ceili((centre.x + reach) / spacing - 0.5), ceili((centre.y + reach) / spacing - 0.5)
	)
	return Rect2i(first, last - first + Vector2i.ONE)


## Builds one hidden MultiMeshInstance3D per model under `parent`. `models`: per model a
## Dictionary {mesh: Mesh, material: Material, capacity: int, name: String} and, if another mesh
## casts its shadow (TASK-342), shadow_mesh: Mesh: a second node "<name>_shadow" draws the same list
## with it, in the shadow passes only, and the model itself casts none. `block_bytes` the size
## of the owner's block (binding 3); `textures_of` Callable() -> Array[Texture2D] (bindings 4..,
## asked when the GPU side is created on the first dispatch).
func setup(
	parent: Node3D, shader_path: String, models: Array, block_bytes: int, textures_of: Callable
) -> void:
	free_all()
	assert(models.size() <= MAX_LISTS, "CompactedScatterLayer: at most %d models" % MAX_LISTS)
	_shader_path = shader_path
	_block_bytes = maxi(block_bytes, 16)
	_textures_of = textures_of
	_gpu = available(shader_path)
	_capacity.resize(models.size())
	_first.resize(models.size())
	_total = 0
	for m in models.size():
		var model: Dictionary = models[m]
		_first[m] = _total
		_capacity[m] = maxi(int(model["capacity"]), 1)
		_total += _capacity[m]
		var own_shadow := model.get("shadow_mesh") == null
		var casts := cast_shadow if own_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add_node(parent, m, model, model["mesh"], "", casts)
	for m in models.size():
		var shadow_mesh: Mesh = (models[m] as Dictionary).get("shadow_mesh")
		if shadow_mesh != null:
			var only := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			_add_node(parent, m, models[m], shadow_mesh, "_shadow", only)
	if _gpu:
		RenderingServer.call_on_render_thread(_compile_now)


func _add_node(
	parent: Node3D,
	list: int,
	model: Dictionary,
	mesh: Mesh,
	suffix: String,
	casts: GeometryInstance3D.ShadowCastingSetting
) -> void:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = mesh
	multimesh.instance_count = _capacity[list]
	var node := MultiMeshInstance3D.new()
	node.name = "%s_%s%s" % [name_prefix, model["name"], suffix]
	node.multimesh = multimesh
	node.material_override = model["material"]
	node.cast_shadow = casts
	node.layers = layers
	node.visible = false
	parent.add_child(node)
	_multimeshes.append(multimesh)
	_list_of.append(list)
	_nodes.append(node)


## Adds a source: another compute shader (`shader_path`, including scatter_compute.gdshaderinc)
## whose items go to this layer's lists in the same pass, with its own block (binding 3,
## `block_bytes`) and textures (`textures_of`, bindings 4..; asked on the render thread when the
## GPU side is created). Call after setup(); dispatch() runs it with the window and block given
## there. Returns its index (-1: no GPU or the shader is missing).
func add_source(shader_path: String, block_bytes: int, textures_of: Callable) -> int:
	if not _gpu or not available(shader_path):
		return -1
	var source := _Source.new()
	source.shader_path = shader_path
	source.block_bytes = maxi(block_bytes, 16)
	source.textures_of = textures_of
	# A new list: the render thread may be reading the old one.
	var sources := _sources.duplicate()
	sources.append(source)
	_sources = sources
	RenderingServer.call_on_render_thread(_compile_source.bind(source))
	return _sources.size() - 1


func source_count() -> int:
	return _sources.size()


## One collapsed item (a zero basis: nothing is drawn) per model under `parent`, always in view and
## casting shadows, so every model's pipelines compile while the battle loads (behind the loading
## screen), not when the camera first comes close (TASK-275k; GpuGrassField's warm-up). Freed by
## end_warm_up (RealScaleVegetation after WARM_UP_FRAMES drawn frames) or free_all. Needs the
## GPU side.
func add_warm_up(parent: Node3D) -> void:
	if not _gpu:
		return
	for node in _nodes:
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_custom_data = true
		multi.mesh = node.multimesh.mesh
		multi.instance_count = 1
		multi.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		var warm := MultiMeshInstance3D.new()
		warm.name = "%sWarmUp_%d" % [name_prefix, _warm.size()]
		warm.multimesh = multi
		warm.material_override = node.material_override
		warm.custom_aabb = AABB(Vector3.ONE * -WARM_UP_BOUNDS, Vector3.ONE * 2.0 * WARM_UP_BOUNDS)
		warm.cast_shadow = node.cast_shadow
		warm.layers = layers
		parent.add_child(warm)
		_warm.append(warm)


## Frees add_warm_up's nodes.
func end_warm_up() -> void:
	for node in _warm:
		if is_instance_valid(node):
			node.queue_free()
	_warm.clear()


## Whether the GPU draws the layer (else the owner's fallback).
func gpu() -> bool:
	return _gpu


func nodes() -> Array[MultiMeshInstance3D]:
	return _nodes


func capacities() -> PackedInt32Array:
	return _capacity


func is_active() -> bool:
	return _active


## Switches the layer on or off (off: nothing is computed, the nodes hide).
func set_active(on: bool) -> void:
	if on == _active:
		return
	_active = on
	for node in _nodes:
		node.visible = on and _gpu


## The view of the next dispatches: the camera frustum (`planes`, ScatterCull.planes_of; empty: no
## frustum test) and the sun (`toward_sun`: the unit vector towards it; shadows are swept from it).
func set_view(planes: PackedVector4Array, toward_sun: Vector3) -> void:
	_planes = planes
	_shadow = ScatterCull.shadow_per_height(toward_sun)


## One pass for a camera at `camera` (world): the cells of `window` (Rect2i: first cell, counts),
## the owner's block `block` (binding 3) and the culling bounds of the nodes `bounds` (world).
## `sources`: per source of add_source [index, window, spacing, block] to run in the same pass.
## Main thread.
func dispatch(
	camera: Vector3,
	spacing: float,
	window: Rect2i,
	block: PackedByteArray,
	bounds: AABB,
	sources: Array = []
) -> void:
	if not _gpu or not _active or _rd_failed or _nodes.is_empty():
		return
	_seq += 1
	if _jumped(camera, spacing, window):
		_fresh_from = _seq
		_counts = PackedInt32Array()
		_jumps += 1
	_limit_instances()
	var params := params_bytes(camera, spacing, window)
	var padded := block
	if padded.size() < _block_bytes:
		padded = block.duplicate()
		padded.resize(_block_bytes)
	var groups := Vector2i(ceili(float(window.size.x) / GROUP), ceili(float(window.size.y) / GROUP))
	var extra: Array = []
	for entry: Array in sources:
		var index: int = entry[0]
		if index < 0 or index >= _sources.size():
			continue
		var source_window: Rect2i = entry[1]
		var source_block: PackedByteArray = entry[3]
		if source_block.size() < _sources[index].block_bytes:
			source_block = source_block.duplicate()
			source_block.resize(_sources[index].block_bytes)
		(
			extra
			. append(
				[
					index,
					params_bytes(camera, float(entry[2]), source_window),
					source_block,
					Vector2i(
						ceili(float(source_window.size.x) / GROUP),
						ceili(float(source_window.size.y) / GROUP)
					),
				]
			)
		)
	RenderingServer.call_on_render_thread(
		_run.bind(params, padded, groups, _generation, _seq, extra)
	)
	for node in _nodes:
		node.custom_aabb = bounds


## Whether the view changed so much since the last pass that the old counts do not hold.
func _jumped(camera: Vector3, spacing: float, window: Rect2i) -> bool:
	var forward := Vector3.ZERO
	if _planes.size() == 6:
		forward = Vector3(_planes[0].x, _planes[0].y, _planes[0].z)
	var reach := maxf(window.size.x, window.size.y) * spacing
	var moved := (
		_last_camera == Vector3.INF or camera.distance_to(_last_camera) > JUMP_SHARE * reach
	)
	var turned := (
		forward != Vector3.ZERO
		and _last_forward != Vector3.ZERO
		and forward.dot(_last_forward) < cos(deg_to_rad(JUMP_TURN_DEG))
	)
	_last_camera = camera
	_last_forward = forward
	return moved or turned


## The common parameter block (scatter_compute.gdshaderinc ScatterParams).
func params_bytes(camera: Vector3, spacing: float, window: Rect2i) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(PARAMS_BYTES)
	_i4(b, 0, window.position.x, window.position.y, window.size.x, window.size.y)
	_f4(b, 16, Vector4(camera.x, camera.y, camera.z, spacing))
	var cull := _planes.size() == 6
	_f4(b, 32, Vector4(_shadow.x, _shadow.y, _shadow.z, 1.0 if cull else 0.0))
	for k in 6:
		var plane := _planes[k] if cull else Vector4.ZERO
		if cull:
			plane.w += FRUSTUM_MARGIN_CELLS * spacing
		_f4(b, 48 + 16 * k, plane)
	var at := 48 + 16 * 6
	for n in _capacity.size():
		b.encode_u32(at + 4 * n, _capacity[n])
		b.encode_u32(at + 4 * MAX_LISTS + 4 * n, _first[n])
	var rects := BuildingMask.compute_rects()
	_f4(b, MASK_RECTS_AT, rects[0])
	_f4(b, MASK_RECTS_AT + 16, rects[1])
	return b


## Draws only as many instances of a list as it got items a few frames ago, plus margin: the
## unused slots of a list would cost their model's vertices (collapsed, but still processed).
## Without fresh counts (the first passes, after a jump) the whole capacity.
func _limit_instances() -> void:
	var draw := draw_counts(_counts, _capacity)
	for m in _multimeshes.size():
		_multimeshes[m].visible_instance_count = draw[_list_of[m]]


## The draw count per list for item `counts` read back a few frames ago (`capacities`: the lists'
## sizes): the count plus margin, never beyond the list (an overflowing list is drawn whole); no
## counts for every list yet: the whole capacity. A slot beyond what the pass wrote is cleared
## (zero scale), so a margin draws nothing stray (TASK-245).
static func draw_counts(counts: PackedInt32Array, capacities: PackedInt32Array) -> PackedInt32Array:
	var known := counts.size() >= capacities.size()
	var draw := PackedInt32Array()
	draw.resize(capacities.size())
	for m in capacities.size():
		draw[m] = (
			clampi(ceili(counts[m] * INSTANCE_MARGIN) + INSTANCE_SLACK, 0, capacities[m])
			if known
			else capacities[m]
		)
	return draw


## The last item counts read back (tests, debug).
func counts() -> PackedInt32Array:
	return _counts


## Render thread: the compute pass and the copy of the lists into the MultiMesh buffers.
func _run(
	params: PackedByteArray,
	block: PackedByteArray,
	groups: Vector2i,
	generation: int,
	seq: int,
	extra: Array = []
) -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd == null or _rd_failed or generation != _generation:
		return
	if not _rd_ready and not _create(rd):
		_rd_failed = true
		return
	rd.buffer_update(_params_buffer, 0, params.size(), params)
	rd.buffer_update(_block_buffer, 0, block.size(), block)
	var runs: Array = []
	for entry: Array in extra:
		var source := _sources[int(entry[0])]
		var source_groups: Vector2i = entry[3]
		if not source.uniform_set.is_valid() or source_groups.x <= 0 or source_groups.y <= 0:
			continue
		var source_params: PackedByteArray = entry[1]
		var source_block: PackedByteArray = entry[2]
		rd.buffer_update(source.params_buffer, 0, source_params.size(), source_params)
		rd.buffer_update(source.block_buffer, 0, source_block.size(), source_block)
		runs.append([source, source_groups])
	rd.buffer_clear(_counts_buffer, 0, COUNTS_BYTES)
	rd.buffer_clear(_out_buffer, 0, _total * INSTANCE_BYTES)
	if (groups.x > 0 and groups.y > 0) or not runs.is_empty():
		var list := rd.compute_list_begin()
		if groups.x > 0 and groups.y > 0:
			rd.compute_list_bind_compute_pipeline(list, _program.pipeline)
			rd.compute_list_bind_uniform_set(list, _uniform_set, 0)
			rd.compute_list_dispatch(list, groups.x, groups.y, 1)
		# The sources append to the same lists (atomic counters): no barrier between them.
		for run: Array in runs:
			var source: _Source = run[0]
			var source_groups: Vector2i = run[1]
			rd.compute_list_bind_compute_pipeline(list, source.program.pipeline)
			rd.compute_list_bind_uniform_set(list, source.uniform_set, 0)
			rd.compute_list_dispatch(list, source_groups.x, source_groups.y, 1)
		rd.compute_list_end()
	for m in _list_buffers.size():
		rd.buffer_copy(
			_out_buffer,
			_list_buffers[m],
			_first[_list_of[m]] * INSTANCE_BYTES,
			0,
			_capacity[_list_of[m]] * INSTANCE_BYTES
		)
	rd.buffer_get_data_async(_counts_buffer, _got_counts.bind(generation, seq), 0, COUNTS_BYTES)
	_frames += 1
	if verify and (_frames < 100 or _frames % 240 == 0):
		_report(rd)


## A few frames later: how many items each list got; the draw counts follow (main thread).
func _got_counts(data: PackedByteArray, generation: int, seq: int) -> void:
	_apply_counts.call_deferred(data.to_int32_array(), generation, seq)


## Main thread: takes the counts of pass `seq` unless the layer was rebuilt or the view jumped
## after that pass was issued.
func _apply_counts(counts: PackedInt32Array, generation: int, seq: int) -> void:
	if generation != _generation or seq < _fresh_from:
		return
	_counts = counts
	_limit_instances()


## Debug: prints what the pass produced.
func _report(rd: RenderingDevice) -> void:
	var counts := rd.buffer_get_data(_counts_buffer, 0, COUNTS_BYTES).to_int32_array()
	var sum := 0
	var overflow := 0
	var fullest := 0.0
	for m in _capacity.size():
		sum += mini(counts[m], _capacity[m])
		overflow += maxi(counts[m] - _capacity[m], 0)
		fullest = maxf(fullest, counts[m] / float(maxi(_capacity[m], 1)))
	# A MultiMesh with motion vectors on has a buffer of two halves (current, previous).
	var halves := 0.0
	if not _list_buffers.is_empty() and _list_buffers[0].is_valid():
		halves = rd.buffer_get_data(_list_buffers[0]).size() / float(_capacity[0] * INSTANCE_BYTES)
	print(
		(
			(
				"%s (GPU): %d instances, %d over capacity, capacity %d, fullest list %.0f %%,"
				+ " MultiMesh buffer x%.1f, pass %d, %d jumps, counts known %s"
			)
			% [
				name_prefix,
				sum,
				overflow,
				_total,
				100.0 * fullest,
				halves,
				_seq,
				_jumps,
				not _counts.is_empty()
			]
		)
	)
	if inspect.is_valid():
		var lists: Array = []
		for m in _capacity.size():
			var n := mini(counts[m], _capacity[m])
			lists.append(
				(
					rd.buffer_get_data(_out_buffer, _first[m] * INSTANCE_BYTES, n * INSTANCE_BYTES)
					if n > 0
					else PackedByteArray()
				)
			)
		inspect.call(lists)


## Render thread: the shader and the pipeline (once; setup asks for it so the driver's compile of
## the pass happens while the battle loads, not on the frame the layer first runs).
func _compile(rd: RenderingDevice) -> bool:
	if _program != null:
		return true
	if rd == null or _rd_failed:
		return false
	_program = _take_program(rd, _shader_path)
	_program_path = _shader_path
	return _program != null


## Render thread: the shared program of `path` for one more user, null when it does not compile.
static func _take_program(rd: RenderingDevice, path: String) -> _Program:
	var program: _Program = _programs.get(path)
	if program == null:
		var file := load(path) as RDShaderFile
		var spirv := file.get_spirv() if file != null else null
		if spirv == null or spirv.compile_error_compute != "":
			push_error(
				"%s: %s" % [path, spirv.compile_error_compute if spirv != null else "not imported"]
			)
			return null
		program = _Program.new()
		program.shader = ComputeShaders.make(rd, spirv, path)
		if program.shader.is_valid():
			program.pipeline = rd.compute_pipeline_create(program.shader)
		if not program.pipeline.is_valid():
			if program.shader.is_valid():
				rd.free_rid(program.shader)
			return null
		_programs[path] = program
	program.users += 1
	return program


## Render thread: one user less; the last one frees the program (after its uniform sets).
static func _drop_program(rd: RenderingDevice, path: String, program: _Program) -> void:
	if program == null:
		return
	program.users -= 1
	if program.users <= 0:
		_programs.erase(path)
		rd.free_rid(program.pipeline)
		rd.free_rid(program.shader)


func _compile_now() -> void:
	if not _compile(RenderingServer.get_rendering_device()):
		_rd_failed = true


## Render thread: a source's shader and pipeline (once, while the battle loads); a source that
## fails is left out of the passes (the layer's own items are still drawn).
func _compile_source(source: _Source) -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd == null or source.program != null or source.failed:
		return
	source.program = _take_program(rd, source.shader_path)
	source.failed = source.program == null
	if _rd_ready:
		_create_source(rd, source)  # the layer already runs


## Render thread: the shader, the buffers and the uniform set.
func _create(rd: RenderingDevice) -> bool:
	if not _compile(rd):
		return false
	var sampler_state := RDSamplerState.new()
	sampler_state.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sampler_state.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	_sampler = rd.sampler_create(sampler_state)
	_params_buffer = rd.storage_buffer_create(PARAMS_BYTES)
	_block_buffer = rd.storage_buffer_create(_block_bytes)
	_counts_buffer = rd.storage_buffer_create(COUNTS_BYTES)
	_out_buffer = rd.storage_buffer_create(maxi(_total, 1) * INSTANCE_BYTES)
	_list_buffers.clear()
	for multimesh in _multimeshes:
		_list_buffers.append(RenderingServer.multimesh_get_buffer_rd_rid(multimesh.get_rid()))
	var uniforms: Array[RDUniform] = []
	var buffers: Array[RID] = [_params_buffer, _counts_buffer, _out_buffer, _block_buffer]
	for n in buffers.size():
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		u.binding = n
		u.add_id(buffers[n])
		uniforms.append(u)
	uniforms.append_array(_texture_uniforms(_textures_of))
	_uniform_set = rd.uniform_set_create(uniforms, _program.shader, 0)
	_rd_ready = _uniform_set.is_valid()
	for source in _sources:
		_create_source(rd, source)
	if verify:
		print("%s: compute ready=%s, %d instances" % [name_prefix, _rd_ready, _total])
	return _rd_ready


## The texture bindings (4..) of `textures_of` (Callable() -> Array: a Texture2D, or a
## RenderingDevice texture RID such as the damage field's, TASK-238; null: a stand-in the shader
## does not read). Render thread.
func _texture_uniforms(textures_of: Callable) -> Array[RDUniform]:
	var result: Array[RDUniform] = []
	var textures: Array = textures_of.call() if textures_of.is_valid() else []
	for n in textures.size():
		var rd_texture := RID()
		if textures[n] is RID:
			rd_texture = textures[n]
		else:
			var texture: Texture2D = textures[n]
			if texture == null:
				texture = _dummy()
			rd_texture = RenderingServer.texture_get_rd_texture(texture.get_rid())
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u.binding = TEXTURE_BINDING + n
		u.add_id(_sampler)
		u.add_id(rd_texture)
		result.append(u)
	var masks := BuildingMask.compute_textures()
	for n in masks.size():
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u.binding = MASK_BINDING + n
		u.add_id(_sampler)
		u.add_id(RenderingServer.texture_get_rd_texture(masks[n].get_rid()))
		result.append(u)
	return result


## Render thread: a source's buffers and uniform set (the layer's counts and output, its own
## parameters, block and textures).
func _create_source(rd: RenderingDevice, source: _Source) -> void:
	_compile_source(source)
	if source.failed:
		return
	source.params_buffer = rd.storage_buffer_create(PARAMS_BYTES)
	source.block_buffer = rd.storage_buffer_create(source.block_bytes)
	var uniforms: Array[RDUniform] = []
	var buffers: Array[RID] = [
		source.params_buffer, _counts_buffer, _out_buffer, source.block_buffer
	]
	for n in buffers.size():
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		u.binding = n
		u.add_id(buffers[n])
		uniforms.append(u)
	uniforms.append_array(_texture_uniforms(source.textures_of))
	source.uniform_set = rd.uniform_set_create(uniforms, source.program.shader, 0)
	if verify:
		print(
			(
				"%s: source %s ready=%s"
				% [name_prefix, source.shader_path, source.uniform_set.is_valid()]
			)
		)


## A 1 x 1 stand-in for a texture the owner does not have (the shader reads none of it then).
func _dummy() -> ImageTexture:
	var texture := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RF))
	_dummy_textures.append(texture)
	return texture


## Frees the nodes and the GPU resources. Passes already queued on the render thread are skipped
## (a new generation) and the nodes, which own the MultiMesh buffers the passes copy into, are
## freed only after the render thread released the layer.
func free_all() -> void:
	end_warm_up()
	_generation += 1
	var nodes: Array[MultiMeshInstance3D] = []
	for node in _nodes:
		if is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			nodes.append(node)
	_nodes.clear()
	_multimeshes.clear()
	_list_of.clear()
	var sources := _sources
	_sources = []
	if _gpu:
		# On the render thread, in order with the passes and the setup's compile.
		RenderingServer.call_on_render_thread(_release.bind(nodes, sources))
	else:
		_free_nodes(nodes)
	_active = false
	_seq = 0
	_fresh_from = 0
	_last_camera = Vector3.INF
	_last_forward = Vector3.ZERO
	_dummy_textures.clear()
	_counts = PackedInt32Array()


## Frees nodes taken out of the tree (each on the main thread, independent of the layer).
static func _free_nodes(nodes: Array[MultiMeshInstance3D], deferred := false) -> void:
	for node in nodes:
		if not is_instance_valid(node):
			continue
		if deferred:
			node.free.call_deferred()
		else:
			node.free()


## Render thread: frees the GPU resources of the layer, then (main thread) its old nodes.
func _release(nodes: Array[MultiMeshInstance3D], sources: Array[_Source] = []) -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd != null:
		# A uniform set goes by itself with the first of its textures (a view that is torn down).
		for source in sources:
			if source.uniform_set.is_valid() and rd.uniform_set_is_valid(source.uniform_set):
				rd.free_rid(source.uniform_set)
			for rid: RID in [source.params_buffer, source.block_buffer]:
				if rid.is_valid():
					rd.free_rid(rid)
		if _uniform_set.is_valid() and rd.uniform_set_is_valid(_uniform_set):
			rd.free_rid(_uniform_set)
		var rids: Array[RID] = [
			_sampler, _params_buffer, _block_buffer, _counts_buffer, _out_buffer
		]
		for rid in rids:
			if rid.is_valid():
				rd.free_rid(rid)
		for source in sources:
			_drop_program(rd, source.shader_path, source.program)
		_drop_program(rd, _program_path, _program)
	_program = null
	_uniform_set = RID()
	_sampler = RID()
	_params_buffer = RID()
	_block_buffer = RID()
	_counts_buffer = RID()
	_out_buffer = RID()
	_list_buffers.clear()
	_rd_ready = false
	_rd_failed = false
	_free_nodes(nodes, true)


## std430 helpers for the owners' blocks: an unsigned int, an ivec4, a vec4; each returns the
## offset after it.
static func put_u(b: PackedByteArray, at: int, value: int) -> int:
	b.encode_u32(at, value & 0xFFFFFFFF)
	return at + 4


static func put_i4(b: PackedByteArray, at: int, x: int, y: int, z: int, w: int) -> int:
	return _i4(b, at, x, y, z, w)


static func put_f4(b: PackedByteArray, at: int, v: Vector4) -> int:
	return _f4(b, at, v)


static func _i4(b: PackedByteArray, at: int, x: int, y: int, z: int, w: int) -> int:
	b.encode_s32(at, x)
	b.encode_s32(at + 4, y)
	b.encode_s32(at + 8, z)
	b.encode_s32(at + 12, w)
	return at + 16


static func _f4(b: PackedByteArray, at: int, v: Vector4) -> int:
	b.encode_float(at, v.x)
	b.encode_float(at + 4, v.y)
	b.encode_float(at + 8, v.z)
	b.encode_float(at + 12, v.w)
	return at + 16
