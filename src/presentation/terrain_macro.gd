class_name TerrainMacro
extends RefCounted
## The far macro texture of the terrain (TASK-235, ADR 0036 decision 5, ADR 0038): near the camera
## the ground runs its full material (terrain_material.gdshaderinc); beyond a hand-over band it
## reads the result of that same material baked per terrain chunk, one or two texture reads instead
## of tens.
##
## A fine terrain chunk (TerrainChunks; its plan carries the bake mesh: the chunk and one cell
## around it) gets a slot of two RGBA8 texture arrays (albedo + crop cover code, tangent normal +
## roughness / AO; mipmapped) as TerrainMacroSlots hands them out, nearest first. The slots come
## in texel tiers (TASK-242, `terrain_macro_texel_m`: e.g. 2 m for the nearest chunks, 4 m for the
## rest, a pair of arrays per tier), so every chunk of the map fits the VRAM budget. Its bake: the
## bake mesh drawn from straight above by an orthographic camera into two SubViewports (one per
## array) with assets/shaders/terrain_macro_bake.gdshader, which runs ground_surface – the code the
## drawn ground runs, not a copy. A bake pair renders one strip of `terrain_macro_strip_texels`
## rows a drawn frame (a fraction of a slot, so a bake in play costs little GPU per frame); a
## drawn frame later the render thread copies the strip into the slot, and after the last strip
## builds the slot's mipmaps (assets/shaders/terrain_macro_mips.glsl); then the slot table (R8,
## chunk -> slot + 1) shows it to terrain.gdshader. A chunk without a finished bake runs the full
## material (never a hole). LOAD_PAIRS bake pairs behind the loading screen, PLAY_PAIRS in play;
## the VRAM budget holds the slots and the loading's pairs together.
##
## Hook for later layers (roads, rails, roofs, destruction far away): draw them into the same bake
## viewports (another mesh in the bake world, or a pass after ground_surface) so the far ground
## carries them without geometry; `forget` + a new bake when a chunk's content changes.
##
## Off without a RenderingDevice (headless, Compatibility) and on LOW:
## `macro_on` stays false and the ground is unchanged. TERRAIN_MACRO_OFF=1 switches it off (before
## / after runs); the debug switches (band, verify, rebake) are tools/terrain_macro_debug.gd.

const BAKE_SHADER := preload("res://assets/shaders/terrain_macro_bake.gdshader")
const MIPS_SHADER_PATH := "res://assets/shaders/terrain_macro_mips.glsl"
const OFF_ENV := "TERRAIN_MACRO_OFF"
## Texels around the chunk in a slot: bilinear filtering and the first mip levels (to 16 m
## texels at 2 m) see the neighbouring ground across a chunk border.
const BORDER_TEXELS := 8
## Lattice cells around the chunk in the bake mesh (must reach beyond the border texels).
const BORDER_CELLS := 1
## Bake pairs (two viewports each) behind the loading screen and in play.
const LOAD_PAIRS := 3
const PLAY_PAIRS := 1
## In play a new bake starts only after the camera target stood still this many frames (a pan
## streams chunks already; bakes wait for it to end).
const PLAY_SETTLE_FRAMES := 15
## Target movement (world units) per frame that still counts as standing still.
const STILL_UNITS := 0.01
## A nearer chunk takes a baked chunk's slot only if that one is this many chunk sizes farther.
const HYSTERESIS_CHUNKS := 0.5
## The bake evaluates the material this far from the camera (world units): the far texture scale,
## no crop rows, no headland.
const BAKE_DISTANCE := 1.0e5
## Size of the cells of the hand-over band's phase noise, metres.
const PHASE_CELL_M := 90.0
## The bake camera's height above y = 0 and its far plane (world units).
const CAMERA_HEIGHT := 200.0
## Bytes per texel of one bake viewport's buffers (render target, 3D colour, depth, normal /
## roughness; an estimate for the VRAM budget).
const VIEWPORT_BYTES_PER_TEXEL := 24
## The crop cover code's middle (terrain.gdshader MACRO_COVER_MID).
const COVER_MID := 128.0 / 255.0
const MIPS_GROUP := 8
## Texel tiers the terrain shader reads (macro_albedo / _far).
const MAX_TIERS := 2

var root := Node.new()
## Behind the loading screen (ChunkManager.loading, or held by the battle's load until the bakes
## settle): LOAD_PAIRS bakes at a time.
var loading := false
var hold_loading := false

var _terrain: TerrainChunks
var _material: ShaderMaterial
## Other materials that read the baked ground (macro_ground.gdshaderinc): bound with _material.
var _followers: Array[ShaderMaterial] = []
var _bake_material: ShaderMaterial
var _bake_names: Array[StringName] = []
var _slots: TerrainMacroSlots
var _counts := Vector2i.ZERO
## Per texel tier (nearest first): texels of a chunk side, of a slot side, mip levels and world
## units per texel. The bake viewports are as wide as tier 0's slot.
var _inner: Array[int] = []
var _size: Array[int] = []
var _mips: Array[int] = []
var _texel_units: Array[float] = []
var _rows := 1
var _band_m := Vector2(1e9, 2e9)
var _phase := 0.0
## Each pair: {"root", "viewports", "meshes", "cameras", "job" ({} when idle), "strip" (the strip
## being drawn), "frame" (the drawn frame it was asked in)}.
var _pairs: Array[Dictionary] = []
## After loading: the pairs beyond PLAY_PAIRS are freed as soon as they are idle.
var _retiring := false
var _table_image: Image
var _table: ImageTexture
var _table_dirty := false
## GPU state, written on the render thread: per tier its two arrays (invalid for a tier without
## slots).
var _albedo: Array[RID] = []
var _normal: Array[RID] = []
var _mip_shader := RID()
var _mip_pipeline := RID()
var _gpu_done := false
var _gpu_ok := false
var _wrappers: Array[Texture2DArrayRD] = []
var _bound := false
## Finished bakes; the render-thread ms of each strip copy and of each slot's mipmaps.
var _bakes := 0
var _copy_ms: Array[float] = []
var _mips_ms: Array[float] = []
## The camera target and the loading state come from the world's chunk manager.
var _chunks: ChunkManager
var _layer_for_distance: ChunkLayer
## The last next() of the slots found nothing to bake.
var _settled := false
## The camera target of the last frame and the frames it has stood still.
var _last_target := Vector2.INF
var _still_frames := 0


## Makes, starts and adds (under `parent`) the macro texture of `terrain`, or null when it does not
## apply (quality, preset, no RenderingDevice, TERRAIN_MACRO_OFF).
static func attach(
	terrain: TerrainChunks,
	material: ShaderMaterial,
	quality: Dictionary,
	chunks: ChunkManager,
	parent: Node
) -> TerrainMacro:
	var macro := TerrainMacro.new()
	if not macro.start(terrain, material, quality, chunks):
		macro.root.free()
		return null
	parent.add_child(macro.root)
	return macro


## Whether the bake can run here: a RenderingDevice and the imported compute shader.
static func available() -> bool:
	if RenderingServer.get_rendering_device() == null:
		return false
	return ResourceLoader.exists(MIPS_SHADER_PATH) and load(MIPS_SHADER_PATH) is RDShaderFile


## Whether `quality` (GraphicsQuality.features) asks for the macro texture under the current preset.
static func wanted(quality: Dictionary) -> bool:
	return bool(quality.get("terrain_macro", false))


## The macro texture's share of a pixel `view_m` metres from the camera with phase noise `noise`
## (0..1) for the band `band_m` (metres) and the phase share `phase` (terrain.gdshader
## macro_share): 0 = full material, 1 = only the macro texture.
static func share(view_m: float, noise: float, band_m: Vector2, phase: float) -> float:
	var t := (view_m - band_m.x) / maxf(band_m.y - band_m.x, 1e-3) + (noise - 0.5) * phase
	return smoothstep(0.0, 1.0, t)


## The alpha code of the albedo array (bake shader): the crop cover, or a real parcel's own share
## (`parcel_keep`, then equal to the cover) above COVER_MID.
static func encode_cover(crop_cover: float, parcel_keep: float) -> float:
	if parcel_keep > 0.0:
		return COVER_MID + parcel_keep * (1.0 - COVER_MID)
	return COVER_MID - crop_cover * COVER_MID


## Vector2(crop cover, parcel keep) of an alpha code (terrain.gdshader macro_surface).
static func decode_cover(code: float) -> Vector2:
	var keep := maxf(code - COVER_MID, 0.0) / (1.0 - COVER_MID)
	var cover := keep if code >= COVER_MID else (COVER_MID - code) / COVER_MID
	return Vector2(cover, keep)


## One texel of a mip level from its four parents (terrain_macro_mips.glsl): averaged in linear
## light for the sRGB-coded albedo (`srgb`), as stored otherwise; alpha as stored.
static func mip_texel(parents: Array[Color], srgb: bool) -> Color:
	var sum := Color(0, 0, 0, 0)
	for c in parents:
		var v := c.srgb_to_linear() if srgb else c
		v.a = c.a
		sum += v
	var mean := sum / float(parents.size())
	if srgb:
		var a := mean.a
		mean = mean.linear_to_srgb()
		mean.a = a
	return mean


## The texel layout of a chunk of `chunk_m` metres at `texel_m`: Vector2i(inner, slot size).
static func layout(chunk_m: float, texel_m: float) -> Vector2i:
	return TerrainMacroSlots.slot_texels(chunk_m, texel_m, BORDER_TEXELS)


## The texel tiers of `quality` (GraphicsQuality.features): metres a texel per tier, nearest first
## (one or two tiers; the terrain shader reads two pairs of arrays).
static func tier_texels(quality: Dictionary) -> Array[float]:
	var tiers: Array[float] = []
	var value: Variant = quality["terrain_macro_texel_m"]
	if value is float or value is int:
		tiers.append(float(value))
	else:
		for metres: float in value:
			tiers.append(metres)
	return tiers.slice(0, MAX_TIERS)


## Slots per tier for a map of `chunks` chunks under `quality`: the nearest tiers want
## `terrain_macro_tier_slots`, the last tier the rest; the budget (`terrain_macro_vram_mb`, with the
## loading's bake pairs) gives fewer near slots when that does not fit
## (TerrainMacroSlots.tier_capacities).
static func tier_capacities(quality: Dictionary, chunk_m: float, chunks: int) -> Array[int]:
	var sizes: Array[int] = []
	for metres in tier_texels(quality):
		sizes.append(layout(chunk_m, metres).y)
	var near: Array[int] = []
	for count: int in quality.get("terrain_macro_tier_slots", []):
		near.append(count)
	var rows := clampi(int(quality["terrain_macro_strip_texels"]), 1, sizes[0])
	var budget := float(quality["terrain_macro_vram_mb"]) * 1048576.0
	return TerrainMacroSlots.tier_capacities(
		budget, sizes, near, chunks, pair_bytes(sizes[0], rows) * LOAD_PAIRS
	)


## VRAM of one bake pair (two viewports) of `size` x `rows` texels (estimate).
static func pair_bytes(size: int, rows: int) -> int:
	return 2 * size * rows * VIEWPORT_BYTES_PER_TEXEL


## Strips of `rows` texels in a slot of `size` texels a side.
static func strip_count(size: int, rows: int) -> int:
	return ceili(size / float(maxi(rows, 1)))


## Sets the bake up for `terrain` with its ground `material` and `quality`: the slots, the arrays
## (on the render thread) and the bake pairs; from then on every drawn frame runs process() with
## the camera target of `chunks`. False (nothing made) when it does not apply.
func start(
	terrain: TerrainChunks, material: ShaderMaterial, quality: Dictionary, chunks: ChunkManager
) -> bool:
	if not wanted(quality) or terrain == null or not available():
		return false
	if OS.get_environment(OFF_ENV) != "":
		return false
	_chunks = chunks
	_terrain = terrain
	_material = material
	var chunk_m := TerrainLattice.CHUNK_SIZE * MapScale.metres_per_unit
	for metres in tier_texels(quality):
		var texels := layout(chunk_m, metres)
		_inner.append(texels.x)
		_size.append(texels.y)
		_mips.append(TerrainMacroSlots.mip_count(texels.y))
		_texel_units.append(TerrainLattice.CHUNK_SIZE / texels.x)
	_rows = clampi(int(quality["terrain_macro_strip_texels"]), 1, _size[0])
	_counts = terrain.lattice.chunk_counts()
	# The loading's pairs count: the budget holds at the peak.
	_slots = TerrainMacroSlots.new(tier_capacities(quality, chunk_m, _counts.x * _counts.y))
	if _slots.capacity == 0:
		return false
	_band_m = quality["terrain_macro_band_m"]
	_phase = float(quality["terrain_macro_phase"])
	root.name = "TerrainMacro"
	_bake_material = ShaderMaterial.new()
	_bake_material.shader = BAKE_SHADER
	_bake_material.set_shader_parameter(&"bake_distance", BAKE_DISTANCE)
	for entry in BAKE_SHADER.get_shader_uniform_list():
		var name := StringName(entry["name"])
		if name not in [&"bake_distance", &"bake_probe", &"probe_value"]:
			_bake_names.append(name)
	_table_image = Image.create(_counts.x, _counts.y, false, Image.FORMAT_R8)
	_table = ImageTexture.create_from_image(_table_image)
	for _k in LOAD_PAIRS:
		_pairs.append(_make_pair())
	terrain.bake_border = BORDER_CELLS
	terrain.on_fine_built = _on_build
	terrain.on_fine_freed = _on_free
	RenderingServer.call_on_render_thread(_create_gpu)
	# Driven by the scene tree's frames, not by node processing (the screenshot tool stops that).
	_tree().process_frame.connect(_on_frame)
	return true


static func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _on_frame() -> void:
	if _chunks == null or not _chunks.has_target():
		return
	loading = _chunks.loading or hold_loading
	process(_chunks.target())


func _on_build(chunk: Vector2i, plan: Variant) -> void:
	if _slots != null:
		_slots.add(chunk, plan)


func _on_free(chunk: Vector2i) -> void:
	if _slots != null and _slots.remove(chunk):
		_table_dirty = true


## Whether every chunk that can have a slot is baked (and nothing is in flight).
func is_settled() -> bool:
	if not _gpu_done:
		return false
	if not _gpu_ok:
		return true
	for pair in _pairs:
		if not (pair["job"] as Dictionary).is_empty():
			return false
	return _settled


## One frame: binds the arrays once they exist, hands drawn strips to the render thread, draws the
## next strips, starts the next bakes nearest to the camera `target` and refreshes the slot table.
func process(target: Vector2) -> void:
	if _slots == null or not _gpu_done or not _gpu_ok:
		return
	if not _bound:
		_bind()
	var drawn := Engine.get_frames_drawn()
	for pair in _pairs:
		var job: Dictionary = pair["job"]
		# Asked in process_frame, rendered by the draw of the same frame.
		if job.is_empty() or drawn <= int(pair["frame"]):
			continue
		var chunk: Vector2i = job["chunk"]
		var slot: int = job["slot"]
		if not _slots.owns(chunk, slot):
			pair["job"] = {}  # left the ring or evicted meanwhile: dropped
			continue
		var strip: int = pair["strip"]
		var row := strip * _rows
		var viewports: Array = pair["viewports"]
		var tier := _slots.tier_of(slot)
		var size := _size[tier]
		var last := strip + 1 >= strip_count(size, _rows)
		RenderingServer.call_on_render_thread(
			_ingest.bind(
				(viewports[0] as SubViewport).get_texture().get_rid(),
				(viewports[1] as SubViewport).get_texture().get_rid(),
				tier,
				_slots.layer_of(slot),
				row,
				mini(_rows, size - row),
				last
			)
		)
		if not last:
			pair["strip"] = strip + 1
			_draw_strip(pair)
			continue
		_bakes += 1
		if _slots.finish(chunk, slot):
			_table_dirty = true
		pair["job"] = {}
	_retire_pairs()
	if not _may_start(target):
		_settled = false
		_refresh_table()
		return
	var idle: Array[Dictionary] = []
	var usable := LOAD_PAIRS if loading else PLAY_PAIRS
	for k in mini(usable, _pairs.size()):
		if (_pairs[k]["job"] as Dictionary).is_empty():
			idle.append(_pairs[k])
	var layer := _distance_layer()
	var distance := func(chunk: Vector2i) -> float: return layer.distance_to(chunk, target)
	var jobs := _slots.next(distance, idle.size(), HYSTERESIS_CHUNKS * TerrainLattice.CHUNK_SIZE)
	_settled = jobs.is_empty()
	if not jobs.is_empty():
		_copy_parameters()
	for n in jobs.size():
		var job := jobs[n]
		if job["evicted"] != null:
			_table_dirty = true
		_start_bake(idle[n], job)
	_refresh_table()


func _refresh_table() -> void:
	if _table_dirty:
		_table_dirty = false
		_table_image.set_data(_counts.x, _counts.y, false, Image.FORMAT_R8, _slots.table(_counts))
		_table.update(_table_image)


## Whether new bakes may start this frame: always while loading, in play once the camera target
## stood still for PLAY_SETTLE_FRAMES frames.
func _may_start(target: Vector2) -> bool:
	var moved := _last_target == Vector2.INF or target.distance_to(_last_target) > STILL_UNITS
	_last_target = target
	_still_frames = 0 if moved else _still_frames + 1
	return loading or _still_frames >= PLAY_SETTLE_FRAMES


func _distance_layer() -> ChunkLayer:
	if _layer_for_distance == null:
		_layer_for_distance = ChunkLayer.new(
			&"terrain_macro",
			TerrainLattice.CHUNK_SIZE,
			_terrain.lattice.rect(),
			Callable(),
			Callable(),
			Callable(),
			_terrain.lattice.origin
		)
	return _layer_for_distance


## After loading: the bake pairs beyond PLAY_PAIRS (their VRAM is the loading's only) are freed,
## each once its bake in flight is done.
func end_loading() -> void:
	loading = false
	hold_loading = false
	_retiring = true
	_retire_pairs()


func _retire_pairs() -> void:
	if not _retiring:
		return
	for k in range(_pairs.size() - 1, PLAY_PAIRS - 1, -1):
		if (_pairs[k]["job"] as Dictionary).is_empty():
			(_pairs[k]["root"] as Node).queue_free()
			_pairs.remove_at(k)
	_retiring = _pairs.size() > PLAY_PAIRS


## Bake pairs alive (the loading's are freed after end_loading once idle).
func pair_count() -> int:
	return _pairs.size()


## Numbers for the log and the task notes.
func stats() -> Dictionary:
	if _slots == null:
		return {"on": false}
	var vram_now := RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_VIDEO_MEM_USED
	)
	var arrays := TerrainMacroSlots.tiers_bytes(_size, _slots.tier_capacity)
	var texel_m: Array[float] = []
	var per_tier: Array[int] = []
	for t in _size.size():
		texel_m.append(snappedf(_texel_units[t] * MapScale.metres_per_unit, 0.01))
		per_tier.append(_slots.drawn_in_tier(t))
	return {
		"on": _gpu_ok,
		"slot_px": _size,
		"strip_px": _rows,
		"texel_m": texel_m,
		"slots": _slots.tier_capacity,
		"baked": _slots.baked_count(),
		"baked_per_tier": per_tier,
		"pending": _slots.pending_count(),
		"bakes": _bakes,
		"copy_ms_avg": _mean(_copy_ms),
		"mips_ms_avg": _mean(_mips_ms),
		"arrays_mb": arrays / 1048576.0,
		"pairs_mb": pair_bytes(_size[0], _rows) * _pairs.size() / 1048576.0,
		"peak_mb": (arrays + pair_bytes(_size[0], _rows) * LOAD_PAIRS) / 1048576.0,
		"video_mem_mb": vram_now / 1048576.0,
	}


static func _mean(values: Array[float]) -> float:
	var total := 0.0
	for v in values:
		total += v
	return total / maxi(values.size(), 1)


## Debug tooling (tools/terrain_macro_debug.gd): the bake material, the hand-over band in metres,
## a new bake of the first baked chunk, and the GPU arrays with the slot of the first baked chunk.
func bake_material() -> ShaderMaterial:
	return _bake_material


## The drawn ground's material (TERRAIN_CHEAP_OFF switches its cheap paths off).
func ground_material() -> ShaderMaterial:
	return _material


func set_band(band_m: Vector2) -> void:
	_band_m = band_m
	if _bound:
		_bind()


func rebake_one() -> void:
	if _slots != null and _slots.forget(_first_baked()):
		_table_dirty = true


func debug_gpu() -> Dictionary:
	var slot := _slots.slot_of(_first_baked()) if _slots != null else -1
	var tier := maxi(_slots.tier_of(slot), 0) if _slots != null else 0
	var layer := _slots.layer_of(slot) if slot >= 0 else -1
	return {
		"albedo": _albedo[tier] if tier < _albedo.size() else RID(),
		"normal": _normal[tier] if tier < _normal.size() else RID(),
		"size": _size[tier] if tier < _size.size() else 1,
		"slot": layer,
	}


func _first_baked() -> Vector2i:
	for z in _counts.y:
		for x in _counts.x:
			if _slots.slot_of(Vector2i(x, z)) >= 0:
				return Vector2i(x, z)
	return Vector2i(-1, -1)


func _make_pair() -> Dictionary:
	var pair_root := Node.new()
	pair_root.name = "BakePair%d" % _pairs.size()
	root.add_child(pair_root)
	var viewports: Array[SubViewport] = []
	var meshes: Array[MeshInstance3D] = []
	var cameras: Array[Camera3D] = []
	for part in 2:
		var viewport := SubViewport.new()
		viewport.name = "Albedo" if part == 0 else "Normal"
		viewport.size = Vector2i(_size[0], _rows)
		viewport.world_3d = World3D.new()
		viewport.world_3d.environment = _bake_environment()
		viewport.transparent_bg = true
		viewport.msaa_3d = Viewport.MSAA_DISABLED
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		viewport.use_taa = false
		viewport.use_debanding = false
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		viewport.scaling_3d_scale = 1.0
		viewport.mesh_lod_threshold = 0.0
		viewport.positional_shadow_atlas_size = 0
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var camera := Camera3D.new()
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		# The width is the slot; the height follows the strip (rows texels).
		camera.keep_aspect = Camera3D.KEEP_WIDTH
		camera.near = 1.0
		camera.far = CAMERA_HEIGHT * 2.0
		camera.current = true
		viewport.add_child(camera)
		var instance := MeshInstance3D.new()
		instance.material_override = _bake_material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.extra_cull_margin = 16384.0
		instance.set_instance_shader_parameter(&"bake_part", part)
		viewport.add_child(instance)
		pair_root.add_child(viewport)
		viewports.append(viewport)
		meshes.append(instance)
		cameras.append(camera)
	return {
		"root": pair_root,
		"viewports": viewports,
		"meshes": meshes,
		"cameras": cameras,
		"job": {},
		"strip": 0,
		"frame": 0,
		"centre": Vector2.ZERO,
	}


static func _bake_environment() -> Environment:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.tonemap_exposure = 1.0
	environment.tonemap_white = 1.0
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	return environment


## The bake material reads the ground material's current parameters (parcels, satellite and
## crops are set on it during the build).
func _copy_parameters() -> void:
	for name in _bake_names:
		_bake_material.set_shader_parameter(name, _material.get_shader_parameter(name))


func _start_bake(pair: Dictionary, job: Dictionary) -> void:
	var chunk: Vector2i = job["chunk"]
	var plan: Dictionary = _slots.plan_of(chunk)
	var mesh := ArrayMesh.new()
	var format := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, plan["arrays"], [], {}, format)
	var rect := _terrain.lattice.rect()
	var corner := (
		_terrain.lattice.origin + Vector2(chunk) * TerrainLattice.CHUNK_SIZE
		if rect.has_area()
		else Vector2.ZERO
	)
	for instance: MeshInstance3D in pair["meshes"]:
		instance.mesh = mesh
	pair["centre"] = corner + Vector2.ONE * TerrainLattice.CHUNK_SIZE * 0.5
	pair["tier"] = _slots.tier_of(int(job["slot"]))
	pair["job"] = job
	pair["strip"] = 0
	_draw_strip(pair)


## Points both cameras of `pair` at its current strip (rows strip * _rows ...) of the slot and
## asks for one render. A coarser tier's slot is narrower than the viewport: it fills the
## viewport's first columns (the rest stays clear and is not copied).
func _draw_strip(pair: Dictionary) -> void:
	var centre: Vector2 = pair["centre"]
	var tier: int = pair.get("tier", 0)
	var texel := _texel_units[tier]
	var top := centre.y - _size[tier] * 0.5 * texel
	var z := top + (int(pair["strip"]) * _rows + _rows * 0.5) * texel
	var x := centre.x - _size[tier] * 0.5 * texel + _size[0] * 0.5 * texel
	# Looking straight down; image rows run along +z, columns along +x.
	var basis := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for camera: Camera3D in pair["cameras"]:
		camera.size = _size[0] * texel
		camera.transform = Transform3D(basis, Vector3(x, CAMERA_HEIGHT, z))
	for viewport: SubViewport in pair["viewports"]:
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	pair["frame"] = Engine.get_frames_drawn()


## `material` (macro_ground.gdshaderinc) reads the baked ground too, from now or once it is bound.
func follow(material: ShaderMaterial) -> void:
	_followers.append(material)
	if _bound:
		for name in [
			&"macro_albedo",
			&"macro_layout",
			&"macro_albedo_far",
			&"macro_layout_far",
			&"macro_far_first",
			&"macro_slots",
			&"macro_frame",
			&"macro_band",
			&"metres_per_unit",
			&"macro_on",
		]:
			material.set_shader_parameter(name, _material.get_shader_parameter(name))


func _set_parameter(name: StringName, value: Variant) -> void:
	_material.set_shader_parameter(name, value)
	for follower in _followers:
		follower.set_shader_parameter(name, value)


## Main thread, once the arrays exist: the ground material reads them.
func _bind() -> void:
	_bound = true
	_wrappers.clear()
	var names := [
		[&"macro_albedo", &"macro_normal", &"macro_layout"],
		[&"macro_albedo_far", &"macro_normal_far", &"macro_layout_far"],
	]
	for t in _size.size():
		for k in 2:
			var rid: RID = _albedo[t] if k == 0 else _normal[t]
			var wrapper: Texture2DArrayRD = null
			if rid.is_valid():
				wrapper = Texture2DArrayRD.new()
				wrapper.texture_rd_rid = rid
				_wrappers.append(wrapper)
			_set_parameter(names[t][k], wrapper)
		_set_parameter(names[t][2], Vector4(BORDER_TEXELS, _inner[t], 1.0 / _size[t], 0.0))
	var origin := _terrain.lattice.origin
	# Slots from this number on are the far tier's (TerrainMacroSlots: tier 0's slots first).
	var far_first := _slots.tier_capacity[0] if _size.size() > 1 else TerrainMacroSlots.MAX_SLOTS
	_set_parameter(&"macro_far_first", far_first)
	_set_parameter(&"macro_slots", _table)
	_set_parameter(
		&"macro_frame", Vector4(origin.x, origin.y, 1.0 / TerrainLattice.CHUNK_SIZE, 0.0)
	)
	_set_parameter(
		&"macro_band",
		Vector4(_band_m.x, _band_m.y, _phase, MapScale.metres_per_unit / PHASE_CELL_M)
	)
	_set_parameter(&"metres_per_unit", MapScale.metres_per_unit)
	_set_parameter(&"macro_on", true)


## Render thread: the two slot arrays and the mipmap pipeline. `_gpu_ok` before `_gpu_done`.
func _create_gpu() -> void:
	_gpu_ok = _make_gpu()
	_gpu_done = true


func _make_gpu() -> bool:
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		return false
	var file := load(MIPS_SHADER_PATH) as RDShaderFile
	var spirv := file.get_spirv() if file != null else null
	if spirv == null or spirv.compile_error_compute != "":
		push_error(
			"terrain_macro_mips.glsl: %s" % (spirv.compile_error_compute if spirv else "none")
		)
		return false
	_mip_shader = ComputeShaders.make(rd, spirv, MIPS_SHADER_PATH)
	if not _mip_shader.is_valid():
		push_error("TerrainMacro: the mipmap shader could not be created")
		return false
	_mip_pipeline = rd.compute_pipeline_create(_mip_shader)
	var ok := _mip_pipeline.is_valid()
	for t in _size.size():
		var layers := _slots.tier_capacity[t]
		var albedo := RID()
		var normal := RID()
		if layers > 0 and ok:
			var format := RDTextureFormat.new()
			format.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY
			format.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
			format.width = _size[t]
			format.height = _size[t]
			format.array_layers = layers
			format.mipmaps = _mips[t]
			format.usage_bits = (
				RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
				| RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
				| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
				| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
			)
			albedo = rd.texture_create(format, RDTextureView.new())
			normal = rd.texture_create(format, RDTextureView.new())
			if albedo.is_valid() and normal.is_valid():
				# Transparent black until a slot is baked (never sampled before: the table says so).
				rd.texture_clear(albedo, Color(0, 0, 0, 0), 0, _mips[t], 0, layers)
				rd.texture_clear(normal, Color(0.5, 0.5, 1, 1), 0, _mips[t], 0, layers)
			else:
				push_error(
					"TerrainMacro: no %d x %d x %d slot arrays" % [_size[t], _size[t], layers]
				)
				ok = false
		_albedo.append(albedo)
		_normal.append(normal)
	if not ok:
		_free_gpu(_albedo + _normal + [_mip_shader])
		_albedo.clear()
		_normal.clear()
		_mip_shader = RID()
		return false
	return true


## Render thread: copies the strip of the two bake viewports (its first columns: the tier's slot
## width) into rows `row` .. `row + rows` of layer `layer` of tier `tier`'s arrays; after the
## `last` strip builds the slot's mipmaps.
func _ingest(
	albedo_texture: RID, normal_texture: RID, tier: int, layer: int, row: int, rows: int, last: bool
) -> void:
	var started := Time.get_ticks_usec()
	var rd := RenderingServer.get_rendering_device()
	if rd == null or tier >= _albedo.size() or not _albedo[tier].is_valid():
		return
	var pairs := [
		[RenderingServer.texture_get_rd_texture(albedo_texture), _albedo[tier], 1],
		[RenderingServer.texture_get_rd_texture(normal_texture), _normal[tier], 0],
	]
	var size := Vector3(_size[tier], rows, 1)
	for entry in pairs:
		var source: RID = entry[0]
		if not source.is_valid():
			push_error("TerrainMacro: no viewport texture")
			return
		rd.texture_copy(source, entry[1], Vector3.ZERO, Vector3(0, row, 0), size, 0, 0, 0, layer)
	_copy_ms.append((Time.get_ticks_usec() - started) / 1000.0)
	if last:
		_build_mips(rd, pairs, tier, layer)


func _build_mips(rd: RenderingDevice, pairs: Array, tier: int, layer: int) -> void:
	var started := Time.get_ticks_usec()
	var slices: Array[RID] = []
	for entry in pairs:
		var array: RID = entry[1]
		var below := rd.texture_create_shared_from_slice(
			RDTextureView.new(), array, layer, 0, 1, RenderingDevice.TEXTURE_SLICE_2D
		)
		slices.append(below)
		var side := _size[tier]
		for level in range(1, _mips[tier]):
			var next_side := maxi(side / 2, 1)
			var above := rd.texture_create_shared_from_slice(
				RDTextureView.new(), array, layer, level, 1, RenderingDevice.TEXTURE_SLICE_2D
			)
			slices.append(above)
			_dispatch_mip(rd, below, above, side, next_side, int(entry[2]))
			below = above
			side = next_side
	for rid in slices:
		rd.free_rid(rid)
	_mips_ms.append((Time.get_ticks_usec() - started) / 1000.0)


func _dispatch_mip(
	rd: RenderingDevice, source: RID, target: RID, source_side: int, target_side: int, srgb: int
) -> void:
	var uniforms: Array[RDUniform] = []
	for n in 2:
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u.binding = n
		u.add_id(source if n == 0 else target)
		uniforms.append(u)
	var uniform_set := rd.uniform_set_create(uniforms, _mip_shader, 0)
	var push := PackedByteArray()
	push.resize(32)
	push.encode_s32(0, source_side)
	push.encode_s32(4, source_side)
	push.encode_s32(8, target_side)
	push.encode_s32(12, target_side)
	push.encode_s32(16, srgb)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, _mip_pipeline)
	rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	rd.compute_list_set_push_constant(list, push, push.size())
	var groups := ceili(target_side / float(MIPS_GROUP))
	rd.compute_list_dispatch(list, groups, groups, 1)
	rd.compute_list_end()


## Switches the macro texture off and frees everything a drawn frame later (a frame already
## queued may still sample the arrays).
func free_all() -> void:
	if _tree() != null and _tree().process_frame.is_connected(_on_frame):
		_tree().process_frame.disconnect(_on_frame)
	if _material != null:
		_set_parameter(&"macro_on", false)
		for name in [&"macro_albedo", &"macro_normal", &"macro_albedo_far", &"macro_normal_far"]:
			_set_parameter(name, null)
	if _terrain != null:
		_terrain.bake_border = 0
		_terrain.on_fine_built = Callable()
		_terrain.on_fine_freed = Callable()
	for pair in _pairs:
		(pair["root"] as Node).queue_free()
	_pairs.clear()
	var rids: Array[RID] = []
	rids.append_array(_albedo)
	rids.append_array(_normal)
	rids.append(_mip_shader)
	if not _albedo.is_empty():
		RenderingServer.frame_post_draw.connect(
			_free_after_frame.bind(rids, _wrappers.duplicate()), CONNECT_ONE_SHOT
		)
	_albedo.clear()
	_normal.clear()
	_mip_shader = RID()
	_wrappers.clear()
	_slots = null
	_gpu_done = false
	_gpu_ok = false
	_bound = false


static func _free_after_frame(rids: Array[RID], wrappers: Array[Texture2DArrayRD]) -> void:
	wrappers.clear()
	RenderingServer.call_on_render_thread(_free_gpu.bind(rids))


static func _free_gpu(rids: Array) -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		return
	for rid: RID in rids:
		if rid.is_valid():
			rd.free_rid(rid)
