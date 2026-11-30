class_name GpuGrassField
extends Node3D
## The GPU-placed near grass of the real-scale countryside (TASK-217b, ADR 0033; only under the
## `true` VisualScale preset and the HIGH quality): real clump cards (GrassMesh, the three cards of
## GrassField: grass, flowers, reeds) within `grass_range_m` (LookPreset.vegetation(), 40 m) of the
## camera (the core: full density on a 0.8 m grid) and, TASK-224, a far band on a coarser grid of
## wider clumps that thins in as the core thins out and follows the view out to the top of the
## picture (`set_view_distance`, as the forest's full trees). Nothing is planned on the CPU: one
## `instant` GpuVegetationLayer on MapView's
## camera-centred ChunkManager derives every clump from its grid cell in the vertex shader
## (grass_gpu.gdshader, GrassRules is its GDScript reference). A chunk is one node sharing one
## MultiMesh of identity instances, one per cell, whose mesh carries one surface per card kind; the
## cell's kind picks the surface that draws it. Both bands build 1.5 x their draw range. Beyond the
## far band there is no instance: the terrain shader's own grass tone carries the ground
## (TerrainGround.set_grass_tone).
## The lake reeds (reeds in the water of a lake) have two bands of their own, only on chunks that
## hold reed-depth water (ShoreField.has_reed_water), and the core and the far band draw none of
## them: the lake reed band (the core's grid and cards, so the same reeds) reaches as far as the
## view (`set_view_distance`, clamped to the core ring .. reed_near_max_m), so its hand-over lies
## beyond the top of the picture; the reed impostors (the far band's grid, one camera-facing card
## of a solid reed belt, GrassTexture.reed_impostor_card) thin in as it thins out
## (GrassRules.impostor_drawn), out to LookPreset.vegetation() reed_impostor_range_m.
## The masks, the lattice heights and the drawn near heights are the shrubs' (ShrubField).

const LAYER := &"grass_gpu"
## The far band's layer (TASK-224).
const FAR_LAYER := &"grass_gpu_far"
## The reed impostors' layer.
const REED_LAYER := &"grass_gpu_reeds"
## The lake reed band's layer.
const LAKE_REED_LAYER := &"grass_gpu_lake_reeds"
## The lake reed band's chunk (36 m at the default scale: 45 x 45 cells of the core grid).
const LAKE_REED_CHUNK := 0.25
## The reed impostors' chunk (144 m at the default scale: 36 x 36 cells of the far grid).
const REED_CHUNK := 1.0
## Chunk size (world units): 18 m at the default scale, so the ring wastes few cells.
const CHUNK := 0.125
## The far band's chunk (72 m at the default scale: 30 x 30 cells of 2.4 m).
const FAR_CHUNK := 0.5
## Cards of a far clump (the core's have GrassMesh.CARDS).
const FAR_CARDS := 1
const SHADER := preload("res://assets/shaders/grass_gpu.gdshader")
## Burnt circles kept (as ShrubField).
const MAX_BURNS := 128
## The drawn near terrain lies up to ~3 m off the lattice the bounds are built from (metres).
const HEIGHT_SLACK_M := 4.0
## A lily pad's size over the clump card width.
const LILY_SIZE_K := 2.0
## Card kinds (the surfaces, grass_gpu.gdshader `mode`): grass, flowers, reeds, water lilies.
const MODES := 4


## One grass band (TASK-224): the full-density core on the fine grid, or the view-following far
## band on the coarse one. A band is a GrassRules, a chunk layer and one material per card kind.
class Band:
	extends RefCounted
	var far := false
	## The reed impostors (a far band of reeds only).
	var reeds := false
	## The lake reed band (the core's grid, the lake reeds only).
	var lake := false
	## Vector2i chunk -> whether it holds reed-depth water (the reed bands; cached).
	var water: Dictionary = {}
	var chunk := CHUNK
	## The band's own draw range at most (metres).
	var ring_m := 0.0
	var rules: GrassRules
	var layer: GpuVegetationLayer
	var multimesh: MultiMesh
	var materials: Array[ShaderMaterial] = []
	## Horizontal size of a clump over the rules' scale.
	var size_k := 1.0
	var tallest := 0.0
	var widest := 0.0


var rules: GrassRules
## The lake reed band and the reed impostors (empty without a far band or without lake shore
## data; read only). Their draw range is the layer's reach_m at most.
var reed_layers: Array[GpuVegetationLayer] = []

var _shrubs: ShrubField
var _near := Band.new()
var _far := Band.new()
var _reeds := Band.new()
var _lake := Band.new()
## The lake reed band's current draw range (world units, follows the view).
var _lake_reach := 0.0
var _values: Dictionary = {}
var _ring_m := 0.0
## The far band's current draw range (world units, follows the view).
var _far_reach := 0.0
var _burns: Array[Vector3] = []


## Prepares the grass over the maps of `shrubs` (a set-up ShrubField: masks, lattice heights, the
## drawn near heights). `ground_colours` are the linear average colours [grass layer, dry grass
## layer] of the ground textures, `satellite` the map's SatelliteColour (null: none), `quality` the
## GraphicsQuality features: without "gpu_grass" nothing is built, without "gpu_grass_far" only
## the core. Returns whether the layer exists.
func setup(
	shrubs: ShrubField,
	seed_value: int,
	parcels: ParcelMap,
	ground_colours: Array,
	satellite: SatelliteColour,
	quality: Dictionary
) -> bool:
	clear()
	if shrubs == null or shrubs.rules == null or not bool(quality.get("gpu_grass", true)):
		return false
	_shrubs = shrubs
	_values = LookPreset.vegetation()
	_ring_m = float(_values["grass_range_m"])
	var meadow := LookPreset.meadow()
	_near = _build_band(false, seed_value, parcels, ground_colours, satellite, meadow)
	rules = _near.rules
	if bool(quality.get("gpu_grass_far", true)):
		_far = _build_band(true, seed_value, parcels, ground_colours, satellite, meadow)
		_far_reach = MapScale.to_units(float(_values["grass_far_min_m"]))
		var shore := shrubs.masks.shore
		if shore != null and shore.stamped > 0:
			_lake = _build_band(
				false, seed_value, parcels, ground_colours, satellite, meadow, false, true
			)
			_reeds = _build_band(true, seed_value, parcels, ground_colours, satellite, meadow, true)
			reed_layers = [_lake.layer, _reeds.layer]
			_lake_reach = MapScale.to_units(_ring_m)
			# The lake reeds are the reed bands' (the far band's single random-yaw cards on its
			# 4 m grid read as a sparse belt).
			for m in _near.materials + _far.materials:
				m.set_shader_parameter(&"lake_reeds_off", true)
		_push_far_reach()
		if _lake.layer != null:
			_push_lake_reach()
	_push_burns()
	return true


func _build_band(
	far: bool,
	seed_value: int,
	parcels: ParcelMap,
	ground_colours: Array,
	satellite: SatelliteColour,
	meadow: Dictionary,
	reeds := false,
	lake := false
) -> Band:
	var band := Band.new()
	band.far = far
	band.reeds = reeds
	band.lake = lake
	band.chunk = REED_CHUNK if reeds else (FAR_CHUNK if far else CHUNK)
	if lake:
		band.chunk = LAKE_REED_CHUNK
	var values := _values.duplicate()
	if far:
		values["grass_cell_m"] = values["grass_far_cell_m"]
		band.size_k = float(values["grass_far_size_k"])
		band.ring_m = float(values["grass_far_max_m"])
		if reeds:
			band.ring_m = float(values["reed_impostor_range_m"])
	else:
		band.ring_m = float(values["reed_near_max_m"]) if lake else _ring_m
	var lattice := _shrubs.lattice()
	band.rules = GrassRules.new(
		_shrubs.masks, lattice.mesh_height_at, lattice.origin, seed_value, parcels, values
	)
	_setup_materials(band, ground_colours, satellite)
	var scale_k := VisualScale.grass_scale()
	var width := GrassField.CARD_WIDTH * scale_k
	var height := GrassField.CARD_HEIGHT * scale_k
	var mesh := ArrayMesh.new()
	var source := GrassMesh.clump(width, height, FAR_CARDS if far else GrassMesh.CARDS)
	var reed_k := float(_values["reed_width_k"])
	var lily := GrassMesh.lily(width * LILY_SIZE_K)
	for m in band.materials:
		var arrays := (
			lily.surface_get_arrays(0)
			if int(m.get_shader_parameter(&"mode")) == 3
			else source.surface_get_arrays(0)
		)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, m)
	band.multimesh = GpuVegetationLayer.identity_multimesh(
		mesh, VegetationHash.max_cells(band.chunk, band.rules.spacing)
	)
	var tallest_k := maxf(
		maxf(float(meadow["tall_height"]), float(meadow["dry_stalk_height"])),
		maxf(float(meadow["nettle_height"]), float(meadow["reed_height"]))
	)
	tallest_k = maxf(tallest_k, (meadow["flower_height"] as Vector2).y)
	band.tallest = (
		height * (GrassPlanner.SCALE_MIN + GrassPlanner.SCALE_RANGE) * maxf(tallest_k, 1.0)
		+ Wind.MAX_OFFSET
	)
	if _shrubs.masks.shore != null:
		# A reed in the shallows stands up to its depth plus REED_ABOVE_M over the bed.
		var reed_m := ShoreField.REED_DEPTH_MAX_M + ShoreField.REED_ABOVE_M.y
		band.tallest = maxf(band.tallest, reed_m * _shrubs.masks.shore.y_per_m + Wind.MAX_OFFSET)
	band.widest = (
		(
			width
			* band.size_k
			* maxf(reed_k, LILY_SIZE_K)
			* (GrassPlanner.SCALE_MIN + GrassPlanner.SCALE_RANGE)
		)
		+ band.rules.spacing
	)
	var layer := GpuVegetationLayer.new()
	layer.id = REED_LAYER if reeds else (FAR_LAYER if far else LAYER)
	if lake:
		layer.id = LAKE_REED_LAYER
	layer.chunk_size = band.chunk
	layer.area = _shrubs.masks.area
	layer.spacing = band.rules.spacing
	# The chunk manager builds within build_factor x the reach, centred on the camera: the build
	# ring is 1.5 x the draw range, so a pan never outruns it (GPU_SCATTER_PATTERNS section 5).
	layer.reach_m = band.ring_m
	# The far band builds after the shrubs and the core when a jump asks for everything at once.
	layer.priority = (-2 if reeds else -1) if far else 0
	layer.parent = self
	layer.name_prefix = "ReedImpostors" if reeds else ("GrassFar" if far else "Grass")
	if lake:
		layer.name_prefix = "LakeReeds"
	layer.layers = MapView.GRASS_LAYER_MASK
	layer.visibility_end = MapScale.to_units(band.ring_m) + band.chunk * 1.5
	layer.bounds = func(rect: Rect2) -> AABB: return _bounds(band, rect)
	if reeds or lake:
		layer.multimesh_for = func(chunk: Vector2i) -> MultiMesh:
			return band.multimesh if _has_reed_water(band, chunk) else null
	else:
		layer.multimesh_for = func(_chunk: Vector2i) -> MultiMesh: return band.multimesh
	band.layer = layer
	return band


## Whether a reed band's chunk holds reed-depth lake water (cached: asked once per chunk).
func _has_reed_water(band: Band, chunk: Vector2i) -> bool:
	if not band.water.has(chunk):
		var rect := band.layer.chunk_rect(chunk)
		var mpu := MapScale.metres_per_unit
		var shore := _shrubs.masks.shore
		band.water[chunk] = shore.has_reed_water(Rect2(rect.position * mpu, rect.size * mpu))
	return band.water[chunk]


## The card kinds (surfaces) a band draws: the far band has no flower card (a far flower is a
## grass clump of its colour: sub-pixel flowers are not worth a vertex pass), the lily surface
## only where the map has lake shore data (a map without ponds pays nothing for it); the reed
## impostors only the reed card.
func _modes(far: bool, reeds := false) -> Array[int]:
	var shore := _shrubs.masks.shore
	var modes: Array[int] = []
	if reeds:  # Both reed bands.
		modes.append(2)
		return modes
	modes.append_array([0, 2] if far else [0, 1, 2])
	if shore != null and shore.stamped > 0:
		modes.append(3)
	return modes


func _setup_materials(band: Band, ground_colours: Array, satellite: SatelliteColour) -> void:
	var meadow := LookPreset.meadow()
	var cards: Array[Image] = [
		GrassTexture.card(GrassField.CARD_SIZE, GrassField.CARD_SEED),
		GrassTexture.flower_card(GrassField.CARD_SIZE, GrassField.FLOWER_CARD_SEED),
		GrassTexture.reed_card(GrassField.CARD_SIZE, GrassField.REED_CARD_SEED),
		GrassTexture.lily_card(GrassField.CARD_SIZE, GrassField.LILY_CARD_SEED),
	]
	if band.reeds:
		cards[2] = GrassTexture.reed_impostor_card(
			GrassField.CARD_SIZE, GrassField.REED_IMPOSTOR_CARD_SEED
		)
	var grass: Color = ground_colours[0]
	var dry: Color = ground_colours[1]
	var cache := _shrubs.near_heights()
	band.materials.clear()
	for mode in _modes(band.far, band.reeds or band.lake):
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.set_shader_parameter(&"card", ImageTexture.create_from_image(cards[mode]))
		m.set_shader_parameter(&"mode", mode)
		m.set_shader_parameter(&"ground_grass", Vector3(grass.r, grass.g, grass.b))
		m.set_shader_parameter(&"ground_dry", Vector3(dry.r, dry.g, dry.b))
		m.set_shader_parameter(&"grass_reach", MapScale.to_units(band.ring_m))
		m.set_shader_parameter(&"fade_from", float(_values["grass_fade_from"]))
		m.set_shader_parameter(&"far_band", band.far)
		m.set_shader_parameter(&"core_reach", MapScale.to_units(_ring_m))
		m.set_shader_parameter(&"far_fade_from", float(_values["grass_far_fade_from"]))
		m.set_shader_parameter(&"size_k", band.size_k)
		m.set_shader_parameter(&"width_k", float(_values["reed_width_k"]) if mode == 2 else 1.0)
		if band.reeds:
			# Takes over where the lake reed band thins out (its fade over reed_near_fade_from .. 1
			# x its reach, core_reach: _push_lake_reach), thins out over its own fade .. range.
			m.set_shader_parameter(&"reed_impostor", true)
			m.set_shader_parameter(&"far_band", false)
			m.set_shader_parameter(&"far_fade_from", float(_values["reed_near_fade_from"]))
		if band.lake:
			m.set_shader_parameter(&"lake_reeds_only", true)
			m.set_shader_parameter(&"fade_from", float(_values["reed_near_fade_from"]))
			m.set_shader_parameter(&"fade_from", float(_values["reed_impostor_fade_from"]))
		if mode == 1:
			m.set_shader_parameter(
				&"stem_color", (meadow["flower_stem_color"] as Color).srgb_to_linear()
			)
		_shrubs.bind_terrain(m)
		band.rules.bind(m)
		SatelliteColour.apply(m, satellite)
		if cache != null:
			cache.bind(m)
		band.materials.append(m)


## Culling bounds of a chunk (node frame: origin at its corner): the lattice heights under it
## (and the drawn near terrain's slack), the tallest clump, the widest clump and a cell around.
func _bounds(band: Band, rect: Rect2) -> AABB:
	var span := _shrubs.height_range(rect)
	var slack := MapScale.to_units(HEIGHT_SLACK_M)
	var bottom := span.x - slack
	var top := span.y + slack + band.tallest
	var wide := band.widest
	return AABB(
		Vector3(-wide, bottom, -wide),
		Vector3(rect.size.x + 2.0 * wide, top - bottom, rect.size.y + 2.0 * wide)
	)


## The far band follows the view (TASK-224): its draw range is `view_distance` (world units, the
## distance to the top of the picture, RealScaleVegetation.far_view_distance_of; INF when the view
## sees the horizon) clamped to LookPreset.vegetation() grass_far_min_m..grass_far_max_m. A no-op
## when it changed less than a percent.
func set_view_distance(view_distance: float) -> void:
	if _far.layer == null:
		return
	if _lake.layer != null:
		var lake := _lake_reach_for(view_distance)
		if absf(lake - _lake_reach) > _lake_reach * 0.01:
			_lake_reach = lake
			_push_lake_reach()
	var reach := far_reach_for(view_distance)
	if absf(reach - _far_reach) > _far_reach * 0.01:
		_far_reach = reach
		_push_far_reach()


## The far band's draw range for a view distance (world units; pure, tests).
func far_reach_for(view_distance: float) -> float:
	return clampf(
		view_distance,
		MapScale.to_units(float(_values["grass_far_min_m"])),
		MapScale.to_units(float(_values["grass_far_max_m"]))
	)


## The lake reed band's draw range for a view distance (world units; pure): the view
## distance (its hand-over to the impostors lies beyond the top of the picture) clamped to the core
## ring .. reed_near_max_m.
func _lake_reach_for(view_distance: float) -> float:
	return clampf(
		view_distance,
		MapScale.to_units(_ring_m),
		MapScale.to_units(float(_values["reed_near_max_m"]))
	)


func _push_lake_reach() -> void:
	for m in _lake.materials:
		m.set_shader_parameter(&"grass_reach", _lake_reach)
	for m in _reeds.materials:
		m.set_shader_parameter(&"core_reach", _lake_reach)


## The far band's current draw range (world units; 0 when not built).
func far_reach() -> float:
	return _far_reach if _far.layer != null else 0.0


func _push_far_reach() -> void:
	for m in _far.materials:
		m.set_shader_parameter(&"grass_reach", _far_reach)


## The grass core ring in metres (LookPreset.vegetation() "grass_range_m"; 0 when not built).
func ring_m() -> float:
	return _ring_m if _near.layer != null else 0.0


## The core ring in world units.
func ring() -> float:
	return MapScale.to_units(ring_m())


## The farthest the far band can draw (world units; 0 when it is not built).
func far_ring() -> float:
	return MapScale.to_units(_far.ring_m) if _far.layer != null else 0.0


func is_built() -> bool:
	return _near.layer != null


func layer() -> GpuVegetationLayer:
	return _near.layer


func far_layer() -> GpuVegetationLayer:
	return _far.layer


func chunk_layer() -> ChunkLayer:
	return _near.layer.chunk_layer() if _near.layer != null else null


func far_chunk_layer() -> ChunkLayer:
	return _far.layer.chunk_layer() if _far.layer != null else null


func nodes() -> Array[MultiMeshInstance3D]:
	return _near.layer.nodes() if _near.layer != null else ([] as Array[MultiMeshInstance3D])


func far_nodes() -> Array[MultiMeshInstance3D]:
	return _far.layer.nodes() if _far.layer != null else ([] as Array[MultiMeshInstance3D])


func materials() -> Array[ShaderMaterial]:
	return _near.materials


func far_materials() -> Array[ShaderMaterial]:
	return _far.materials


## The far band's rules (the coarse grid; null when not built).
func far_rules() -> GrassRules:
	return _far.rules


## What the shader draws for a chunk, by the GDScript reference: the clumps of its cells
## (GrassRules.cell_clump). Pure; tests.
func chunk_clumps(chunk: Vector2i) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var cells := _near.layer.cells(chunk)
	for j in range(cells.position.y, cells.end.y):
		for i in range(cells.position.x, cells.end.x):
			var clump := _near.rules.cell_clump(Vector2i(i, j))
			if not clump.is_empty():
				result.append(clump)
	return result


func clear() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	_near = Band.new()
	_far = Band.new()
	_reeds = Band.new()
	_lake = Band.new()
	_lake_reach = 0.0
	reed_layers = []
	rules = null
	_shrubs = null
	_values = {}
	_ring_m = 0.0
	_far_reach = 0.0
	_burns.clear()


## Remembers a burnt circle (BurntGround): no clump grows in it.
func burn(center: Vector2, radius: float) -> void:
	_burns.append(Vector3(center.x, radius, center.y))
	if _burns.size() > MAX_BURNS:
		_burns.pop_front()
	_push_burns()


func _push_burns() -> void:
	var circles := PackedVector4Array()
	circles.resize(MAX_BURNS)
	for n in _burns.size():
		var c := _burns[n]
		circles[n] = Vector4(c.x, c.z, c.y, 0.0)
	for band in [_near, _far, _reeds, _lake]:
		for m: ShaderMaterial in band.materials:
			m.set_shader_parameter(&"burns", circles)
			m.set_shader_parameter(&"burn_count", _burns.size())
