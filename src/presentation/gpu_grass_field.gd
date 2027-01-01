# gdlint: disable=max-public-methods
# (TASK-244: the compacted far band adds its pure reference and packing helpers to the public API.)
class_name GpuGrassField
extends Node3D
## The GPU-placed near grass of the real-scale countryside (TASK-217b, ADR 0033; HIGH quality
## only): real clump cards (GrassMesh, three cards: grass,
## flowers, reeds) within `grass_range_m` (LookPreset.vegetation(), 60 m) of the
## camera (the core: full density on a 0.8 m grid) and, TASK-224, a far band on a coarser grid
## (2 m) of ordinary tufts that grows in as the core sinks and follows the view out to the top of
## the picture (`set_view_distance`, as the forest's full trees). Nothing is planned on the CPU.
## The ring's edge (TASK-249, VegetationRing `edge`): no core clump is dropped by distance; over the
## ring's band each sinks into the ground and blends into the ground colour (`ground_colour`, what
## the terrain shows there), the band moved per point by a low-frequency noise, while the far band
## grows in by height over the same band (the two heights add up to one).
## With a RenderingDevice the core is compute-compacted like the far band (TASK-249: the same
## pass, grass_far_cells.glsl with `core_band`; a clump costs its own vertices, the 60 m ring less
## than the old 40 m vertex-derived one). Without one the core is one `instant`
## GpuVegetationLayer on MapView's camera-centred ChunkManager: it
## derives every clump from its grid cell in the vertex shader (grass_gpu.gdshader, GrassRules is
## its GDScript reference). A chunk is one node sharing one MultiMesh of identity instances, one per
## cell, whose mesh carries one surface per card kind; the cell's kind picks the surface that
## draws it. The core builds 1.5 x its draw range. The far band covers a wide ring of cells, mostly
## empty or off screen, so it is compute-compacted (TASK-244, CompactedScatterLayer,
## grass_far_cells.glsl, GPU_SCATTER_PATTERNS section 3): one thread per far cell around the camera
## evaluates the grass rule once, the tufts that stand and are in view are appended to the list of
## their card kind and drawn by grass_compacted.gdshader, a tuft costing its own eight vertices.
## Without a RenderingDevice (headless, Compatibility) the far band is the vertex-derived chunk
## layer of the core's kind instead (same grid, same rules, slower). Beyond the far band there is
## no instance: the terrain shader's own grass tone carries the ground
## (TerrainGround.set_grass_tone).
## The lake reeds (reeds in the water of a lake) have two bands of their own, only on chunks that
## hold reed-depth water (ShoreField.has_reed_water), and the core and the far band draw none of
## them: the lake reed band (the core's grid and cards, so the same reeds) reaches as far as the
## view (`set_view_distance`, clamped to the core ring .. reed_near_max_m), so its hand-over lies
## beyond the top of the picture; the reed impostors (their own coarse grid, one camera-facing card
## of a solid reed belt, GrassTexture.reed_impostor_card) thin in as it thins out
## (GrassRules.impostor_drawn), out to LookPreset.vegetation() reed_impostor_range_m.
## The masks, the lattice heights and the drawn near heights are the shrubs' (ShrubField).

## Clump card size (world units at grass scale 1, times VisualScale.grass_scale()), the card
## texture size and the seeds of the card textures (GrassTexture).
const CARD_WIDTH := 0.07
const CARD_HEIGHT := 0.05
const CARD_SIZE := 128
const CARD_SEED := 31
const FLOWER_CARD_SEED := 43
const REED_CARD_SEED := 47
const REED_IMPOSTOR_CARD_SEED := 59
const LILY_CARD_SEED := 53
## The core's layer.
const LAYER := &"grass_gpu"
## The far band's layer (TASK-224).
const FAR_LAYER := &"grass_gpu_far"
## The reed impostors' layer.
const REED_LAYER := &"grass_gpu_reeds"
## The lake reed band's layer.
const LAKE_REED_LAYER := &"grass_gpu_lake_reeds"
## The chunks of the two reed bands: 18 m and 72 m at the default scale (about 23 x 23 cells of the
## core grid, 29 x 29 of the impostors'). Every vertex of every cell works out whether its cell
## holds a reed, and reeds stand in a narrow belt: small chunks leave out most cells without water.
## Half this size saves another 0.6 ms at a lake but costs 15 % more draws (TASK-334).
const LAKE_REED_CHUNK := 0.125
const REED_CHUNK := 0.5
## Chunk size (world units): 36 m at the default scale. The 60 m ring (TASK-249) holds ~4x the
## chunks of 18 m ones, more than the instant budget builds in a jump's first frame (only the
## vertex-derived fallback has chunks; with a RenderingDevice the core is compacted).
const CHUNK := 0.25
## The far band's chunk when it is not compacted (72 m at the default scale).
const FAR_CHUNK := 0.5
## Cards of a far tuft (the core's have GrassMesh.CARDS): two crossed cards, a small star (TASK-244:
## one wide card read as a long stroke at a grazing angle). The reed impostors have one.
const FAR_CARDS := 2
const SHADER := preload("res://assets/shaders/grass_gpu.gdshader")
const SHADER_COMPACTED := preload("res://assets/shaders/grass_compacted.gdshader")
## The compute pass of the compacted far band.
const SHADER_CELLS := "res://assets/shaders/grass_far_cells.glsl"
## Verify switch (with tools/screenshot.sh --windows): what the compute pass does.
const VERIFY_ENV := "GRASS_VERIFY"
## A burnt clump's share of its height (grass_card.gdshaderinc burnt_height).
const BURNT_HEIGHT := 0.35
## The fields of the compute pass's block (grass_far_cells.glsl binding 3) after the shrub rules'
## (ShrubField.RULES_FIELDS up to the damage field): GrassRules.bind's uniforms by name, then the
## far band's (grass_reach .. lake_reeds_off are its materials' parameters).
const GRASS_FIELDS: Array = [
	[&"grass_seed", "uint"],
	[&"grass_spacing", "float"],
	[&"patch_wavelength", "float"],
	[&"flower_wavelength", "float"],
	[&"dry_wavelength", "float"],
	[&"bare_wavelength", "float"],
	[&"flower_cell", "float"],
	[&"flower_share", "float"],
	[&"max_slope", "float"],
	[&"shore_height", "float"],
	[&"grass_chance", "float", 11],
	[&"card_height", "float"],
	[&"bare_thinning", "float"],
	[&"dry_stalk_share", "float"],
	[&"nettle_share", "float"],
	[&"tall_range", "vec2"],
	[&"edge_tall_bonus", "float"],
	[&"bank_reeds", "float"],
	[&"flower_range", "vec2"],
	[&"flower_dominance", "float"],
	[&"kind_height", "float", 6],
	[&"flower_height", "vec2"],
	[&"flower_cumulative", "float", 8],
	[&"flower_colors", "vec3", 8],
	[&"flower_count", "int"],
	[&"grass_reach", "float"],
	[&"core_reach", "float"],
	[&"fade_from", "float"],
	[&"far_fade_from", "float"],
	[&"size_k", "float"],
	[&"reed_width_k", "float"],
	[&"card_width", "float"],
	[&"burnt_height", "float"],
	[&"far_margin", "float"],
	[&"lake_reeds_off", "bool"],
	[&"core_band", "bool"],
	[&"grass_ring", "vec4"],
]
## The textures of the compute pass (bindings 4..) by their uniform names, then the damage field
## (the shrubs' pass reads the same).
const COMPUTE_TEXTURES: Array[StringName] = [
	&"habitat", &"forest_edge", &"parcels", &"heights", &"shore_map", &"near_heights"
]
## The drawn near terrain lies up to ~3 m off the lattice the bounds are built from (metres).
const HEIGHT_SLACK_M := 4.0
## A lily pad's size over the clump card width.
const LILY_SIZE_K := 2.0
## Half size (world units) of the warm-up nodes' bounds: bigger than any map.
const WARM_UP_BOUNDS := 10000.0
## Card kinds (the surfaces, grass_gpu.gdshader `mode`): grass, flowers, reeds, water lilies.
const MODES := 4

static var _compute_block: Std430Block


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
	## The clump mesh and the lily pad's.
	var clump: ArrayMesh
	var lily: ArrayMesh
	## The materials of the band's compacted lists (grass_compacted.gdshader), when it has them.
	var compacted_materials: Array[ShaderMaterial] = []


var rules: GrassRules
## The lake reed band and the reed impostors (empty without a far band or without lake shore
## data; read only). Their draw range is the layer's reach_m at most.
var reed_layers: Array[GpuVegetationLayer] = []
## The core ring's edge (TASK-249): where the core sinks and the far band grows in.
var edge: VegetationRing

var _shrubs: ShrubField
var _near := Band.new()
var _far := Band.new()
## The compute-compacted far band (null: the far chunk layer draws it, or there is none).
var _compacted: CompactedScatterLayer
## The compute-compacted core (TASK-249; null: the core's chunk layer draws it).
var _core: CompactedScatterLayer
var _reeds := Band.new()
var _lake := Band.new()
## The lake reed band's current draw range (world units, follows the view).
var _lake_reach := 0.0
var _values: Dictionary = {}
var _ring_m := 0.0
## The far band's current draw range (world units, follows the view).
var _far_reach := 0.0
## The reed bands' warm-up nodes (TASK-240b), freed by end_warm_up.
var _reed_warm: Array[Node] = []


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
	edge = VegetationRing.of("grass", _values, quality, seed_value)
	_ring_m = edge.to_m
	var meadow := LookPreset.meadow()
	_near = _build_band(false, seed_value, parcels, ground_colours, satellite, meadow)
	rules = _near.rules
	if CompactedScatterLayer.available(SHADER_CELLS):
		_core = _setup_compacted(_near, "Grass")
		_add_warm_up(_near, _core)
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
			# TASK-240b: the reed bands' pipelines compile behind the loading screen, not at the
			# first look at a lake shore (3 DRAW compiles of `mid` / `town`); end_warm_up frees
			# them.
			for band: Band in [_lake, _reeds]:
				var warm := CropStripMesh.warm_up_node(band.multimesh.mesh, null, "ReedWarmUp")
				add_child(warm)
				_reed_warm.append(warm)
			_lake_reach = MapScale.to_units(_ring_m)
			# The lake reeds are the reed bands' (a far tuft of reeds would read as a sparse belt).
			for m in _near.materials + _far.materials:
				m.set_shader_parameter(&"lake_reeds_off", true)
		if CompactedScatterLayer.available(SHADER_CELLS):
			_compacted = _setup_compacted(_far, "GrassFar")
		_push_far_reach()
		if _lake.layer != null:
			_push_lake_reach()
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
		# The far grass band, or the reed impostors on their own coarse grid.
		var grid := "reed_impostor" if reeds else "grass_far"
		values["grass_cell_m"] = values[grid + "_cell_m"]
		band.size_k = float(values[grid + "_size_k"])
		band.ring_m = float(values["reed_impostor_range_m"] if reeds else values["grass_far_max_m"])
	else:
		band.ring_m = float(values["reed_near_max_m"]) if lake else edge.reach_m()
	var lattice := _shrubs.lattice()
	band.rules = GrassRules.new(
		_shrubs.masks, lattice.mesh_height_at, lattice.origin, seed_value, parcels, values
	)
	_setup_materials(band, ground_colours, satellite)
	var scale_k := VisualScale.grass_scale()
	var width := CARD_WIDTH * scale_k
	var height := CARD_HEIGHT * scale_k
	var mesh := ArrayMesh.new()
	var cards := GrassMesh.CARDS
	if far:
		cards = 1 if reeds else FAR_CARDS
	band.clump = GrassMesh.clump(width, height, cards)
	var reed_k := float(_values["reed_width_k"])
	band.lily = GrassMesh.lily(width * LILY_SIZE_K)
	for m in band.materials:
		var arrays := (
			band.lily.surface_get_arrays(0)
			if int(m.get_shader_parameter(&"mode")) == 3
			else band.clump.surface_get_arrays(0)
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
		GrassTexture.card(CARD_SIZE, CARD_SEED),
		GrassTexture.flower_card(CARD_SIZE, FLOWER_CARD_SEED),
		GrassTexture.reed_card(CARD_SIZE, REED_CARD_SEED),
		GrassTexture.lily_card(CARD_SIZE, LILY_CARD_SEED),
	]
	if band.reeds:
		cards[2] = GrassTexture.reed_impostor_card(
			CARD_SIZE,
			REED_IMPOSTOR_CARD_SEED,
			float(_values.get("reed_impostor_shoulder", GrassTexture.REED_IMPOSTOR_SHOULDER))
		)
	var grass: Color = ground_colours[0]
	var dry: Color = ground_colours[1]
	var cache := _shrubs.near_heights()
	band.materials.clear()
	for mode in _modes(band.far, band.reeds or band.lake):
		var m := ShaderMaterial.new()
		# The reed bands of the battle look have their own belts (TASK-317e,
		# scene_reeds.gdshaderinc).
		m.shader = SceneGround.shader_of(SHADER) if band.reeds or band.lake else SHADER
		var scene := SceneGround.water()
		if scene != null and (band.reeds or band.lake):
			m.set_shader_parameter(&"scene_reed_leaf", scene.reed_color)
			m.set_shader_parameter(&"scene_reed_dry", scene.reed_dry_color)
			m.set_shader_parameter(&"scene_reed_belt", WaterSurfaces.river_reeds(scene))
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
		m.set_shader_parameter(&"burnt_height", BURNT_HEIGHT)
		m.set_shader_parameter(&"width_k", float(_values["reed_width_k"]) if mode == 2 else 1.0)
		# The core ring's edge and the ground colour it blends into (TASK-249).
		m.set_shader_parameter(&"grass_ring", edge.uniform())
		m.set_shader_parameter(&"grass_tone_colour", TerrainGround.GRASS_TONE_COLOUR)
		m.set_shader_parameter(&"grass_tone_mix", TerrainGround.GRASS_TONE_MIX)
		m.set_shader_parameter(&"grass_tone_ramp_m", TerrainGround.grass_tone_ramp_m())
		if band.reeds:
			# Takes over where the lake reed band thins out (its fade over reed_near_fade_from .. 1
			# x its reach, core_reach: _push_lake_reach), thins out over its own fade .. range.
			m.set_shader_parameter(&"reed_impostor", true)
			if _values.has("reed_impostor_shade"):
				m.set_shader_parameter(&"impostor_shade", float(_values["reed_impostor_shade"]))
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


## A compute-compacted band (TASK-244: the far band; TASK-249: the core): one list per card kind
## of the band (far: grass, reeds, the lily pad where the map has lakes; the core also flowers),
## each sized for every cell of the band's largest range (a list holds at most one clump per cell),
## drawn by grass_compacted.gdshader with the band's materials' parameters (colour, card).
func _setup_compacted(band: Band, prefix: String) -> CompactedScatterLayer:
	var cells := CompactedScatterLayer.disk_cells(
		MapScale.to_units(band.ring_m) + band.rules.spacing, band.rules.spacing
	)
	var capacity := CompactedScatterLayer.list_capacity(cells, 1.0)
	var models: Array = []
	for m in band.materials:
		var mode := int(m.get_shader_parameter(&"mode"))
		var material := m.duplicate() as ShaderMaterial
		material.shader = SHADER_COMPACTED
		band.compacted_materials.append(material)
		(
			models
			. append(
				{
					"mesh": band.lily if mode == 3 else band.clump,
					"material": material,
					"capacity": capacity,
					"name": "mode%d" % mode,
				}
			)
		)
	var layer := CompactedScatterLayer.new()
	layer.name_prefix = prefix
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.layers = MapView.GRASS_LAYER_MASK
	layer.verify = OS.get_environment(VERIFY_ENV) != ""
	layer.setup(self, SHADER_CELLS, models, compute_block().size, _compute_textures)
	return layer


## One collapsed clump per draw material of a compacted band that is always in view (bounds over
## the world, a zero basis: nothing is drawn), so the pipelines compile while the battle loads,
## behind the loading screen, not when the camera first comes down to the grass (TASK-249).
func _add_warm_up(band: Band, layer: CompactedScatterLayer) -> void:
	if layer == null or not layer.gpu():
		return
	for material in band.compacted_materials:
		var node := MultiMeshInstance3D.new()
		node.name = "GrassWarmUp"
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_custom_data = true
		multi.mesh = band.clump
		multi.instance_count = 1
		multi.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		node.multimesh = multi
		node.material_override = material
		node.custom_aabb = AABB(Vector3.ONE * -WARM_UP_BOUNDS, Vector3.ONE * 2.0 * WARM_UP_BOUNDS)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.layers = MapView.GRASS_LAYER_MASK
		add_child(node)


## The block layout of the compute pass: the shrub rules' fields up to the damage field, then
## GRASS_FIELDS.
static func compute_block() -> Std430Block:
	if _compute_block == null:
		var fields: Array = []
		for f: Array in ShrubField.RULES_FIELDS:
			fields.append(f)
			if f[0] == &"damage_depth_max":
				break
		fields.append_array(GRASS_FIELDS)
		_compute_block = Std430Block.new(fields)
	return _compute_block


## Render thread (CompactedScatterLayer): the rules' textures and the damage field's texture (an
## RID; null without a field: a stand-in the pass does not read, damage_on is 0). Both bands bind
## the same maps.
func _compute_textures() -> Array:
	var result: Array = []
	var source := _near.materials[0]
	for name in COMPUTE_TEXTURES:
		result.append(source.get_shader_parameter(name) as Texture2D)
	var damage := _shrubs.damage
	var field := damage.rd_texture() if damage != null else RID()
	result.append(field if field.is_valid() else null)
	return result


## The compute pass's block for now: the far materials' rules (the near-height window, the
## band's reach), the damage field; `core` the core's instead (TASK-249).
func compute_values(core := false) -> PackedByteArray:
	var scale_k := VisualScale.grass_scale()
	var overrides := {
		&"damage_on": 0.0,
		&"reed_width_k": float(_values["reed_width_k"]),
		&"card_width": CARD_WIDTH * scale_k,
		&"burnt_height": BURNT_HEIGHT,
		&"far_margin": Wind.MAX_OFFSET,
		&"core_band": core,
	}
	if _shrubs.damage != null:
		overrides.merge(_shrubs.damage.block_values(), true)
	return compute_block().pack_material((_near if core else _far).materials[0], overrides)


## Whether the far band is compute-compacted (else the far chunk layer, or none).
func compacted() -> bool:
	return _compacted != null and _compacted.gpu()


## Whether the core is compute-compacted (TASK-249; else the core's chunk layer).
func core_compacted() -> bool:
	return _core != null and _core.gpu()


## The compacted core (tests, debug; null when not built).
func core_layer() -> CompactedScatterLayer:
	return _core


## Switches the compacted core on or off (the camera is low enough to see it).
func set_core_active(on: bool) -> void:
	if _core != null:
		_core.set_active(on)


## The compacted far layer (tests, debug; null when not built).
func compacted_layer() -> CompactedScatterLayer:
	return _compacted


## Switches the compacted far band on or off (the camera is low enough to see it).
func set_far_active(on: bool) -> void:
	if _compacted != null:
		_compacted.set_active(on)


## The compute pass of the compacted far band for a camera at `camera` (world) with the frustum
## `planes` and the sun towards `toward_sun` (main thread; RealScaleVegetation.set_view): the far
## grid's cells within the band's current reach.
func update_compacted(camera: Vector3, planes: PackedVector4Array, toward_sun: Vector3) -> void:
	if core_compacted() and _core.is_active():
		_dispatch(_core, _near, MapScale.to_units(_near.ring_m), true, camera, planes, toward_sun)
	if compacted() and _compacted.is_active():
		_dispatch(_compacted, _far, _far_reach, false, camera, planes, toward_sun)


func _dispatch(
	layer: CompactedScatterLayer,
	band: Band,
	reach: float,
	core: bool,
	camera: Vector3,
	planes: PackedVector4Array,
	toward_sun: Vector3
) -> void:
	layer.set_view(planes, toward_sun)
	var centre := Vector2(camera.x, camera.z)
	var window := CompactedScatterLayer.window_around(centre, reach, band.rules.spacing)
	var rect := Rect2(centre - Vector2.ONE * reach, Vector2.ONE * reach * 2.0)
	var local := _bounds(band, rect)
	var bounds := AABB(local.position + Vector3(rect.position.x, 0.0, rect.position.y), local.size)
	layer.dispatch(camera, band.rules.spacing, window, compute_values(core), bounds)


## What the compute pass appends for a far cell, by the GDScript reference (the same selection as
## grass_far_cells.glsl, without the frustum): {} when the cell's tuft is not drawn for a camera at
## `camera` and a band reach of `reach` (world units), else {list (0 grass, 1 reeds, 2 lily pad),
## origin, width (the basis scale across), height (the basis scale up), yaw, custom (the tint roll,
## the dry share, the kind + 8 when charred, the wind phase)}. `damage`: the damage field (or null).
## The origin stands on the lattice height; the shader stands it on the drawn ground
## (shrub_drawn_ground, up to HEIGHT_SLACK_M off): a tuft right at a keep-share border may differ.
## Pure; tests.
func far_tuft(
	cell: Vector2i, camera: Vector3, reach: float, damage: DamageField = null
) -> Dictionary:
	var rules_far := _far.rules
	var clump := rules_far.cell_clump(cell)
	if clump.is_empty():
		return {}
	var kind: int = clump["kind"]
	var at: Vector3 = clump["position"]
	var p := Vector2(at.x, at.z)
	if p.distance_to(Vector2(camera.x, camera.z)) >= reach:
		return {}
	# The lake reeds belong to the two reed bands.
	if _lake.layer != null and clump.get("wet", false) and kind == GrassRules.Kind.REED:
		return {}
	var list := 1 if kind == GrassRules.Kind.REED else (2 if kind == GrassRules.Kind.LILY else 0)
	var origin := Vector3(at.x, at.y + float(clump.get("lift", 0.0)), at.z)
	var d := origin.distance_to(camera)
	var core := MapScale.to_units(_ring_m)
	var keep := GrassRules.keep_share(
		d,
		core,
		reach,
		float(_values["grass_fade_from"]),
		float(_values["grass_far_fade_from"]),
		true
	)
	# The far band grows in over the core's ring (TASK-249): none where it has no height yet.
	var grown := edge.far_factor(d * MapScale.metres_per_unit, p * MapScale.metres_per_unit)
	if d >= reach or rules_far.fade_at(cell) >= keep or grown <= 0.0:
		return {}
	var state := DamageStamp.INTACT if damage == null else damage.item_at(p, cell)
	if state == DamageStamp.REMOVED or (state == DamageStamp.BURNT and list == 2):
		return {}
	var burnt := state == DamageStamp.BURNT
	var height: float = clump["height"] * (BURNT_HEIGHT if burnt else 1.0)
	var scale: float = clump["scale"]
	var reed_k := float(_values["reed_width_k"]) if list == 1 else 1.0
	return {
		"list": list,
		"origin": origin,
		"width": scale * _far.size_k * reed_k,
		"height": scale * height,
		"yaw": clump["yaw"],
		"custom":
		Vector4(clump["tint"], clump["dry"], float(kind) + (8.0 if burnt else 0.0), clump["phase"]),
	}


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


## The ground colour a core clump blends into at the ring's end (TASK-249; grass_card.gdshaderinc
## grass_ground_colour, the same expression, linear colours): the grass and dry-grass layers'
## colours `grass` / `dry` by the clump's dry share, the satellite layer's near hue (`layer` with
## its saturation / gain applied, edge `coverage`, `near_tint` the share) and the mean of the
## terrain's far grass tone at `distance_m` (its mottle averages out).
static func ground_colour(
	grass: Color,
	dry: Color,
	dry_share: float,
	layer: Color,
	coverage: float,
	near_tint: float,
	distance_m: float
) -> Color:
	var base := grass.lerp(dry, TerrainSplat.DRY_MAX * dry_share)
	if coverage > 0.0:
		base = base.lerp(SatelliteColour.hue(base, layer), near_tint * coverage)
	var ramp_m := TerrainGround.grass_tone_ramp_m()
	var ramp := smoothstep(ramp_m.x, ramp_m.y, distance_m)
	var tone := TerrainGround.GRASS_TONE_COLOUR
	var toned := Color(base.r * tone.x, base.g * tone.y, base.b * tone.z)
	return base.lerp(toned, TerrainGround.GRASS_TONE_MIX * ramp)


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


## The core's chunk layer (null when the core is compute-compacted: no chunks).
func chunk_layer() -> ChunkLayer:
	return _near.layer.chunk_layer() if _near.layer != null and not core_compacted() else null


## The far band's chunk layer (null when the band is compute-compacted: no chunks).
func far_chunk_layer() -> ChunkLayer:
	return _far.layer.chunk_layer() if _far.layer != null and not compacted() else null


func nodes() -> Array[MultiMeshInstance3D]:
	if core_compacted():
		return _core.nodes()
	return _near.layer.nodes() if _near.layer != null else ([] as Array[MultiMeshInstance3D])


func far_nodes() -> Array[MultiMeshInstance3D]:
	if compacted():
		return _compacted.nodes()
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


## Frees the reed bands' warm-up nodes (the loading screen's warm-up frames are over).
func end_warm_up() -> void:
	for node in _reed_warm:
		if is_instance_valid(node):
			remove_child(node)
			node.queue_free()
	_reed_warm.clear()


func clear() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	_reed_warm.clear()
	if _compacted != null:
		_compacted.free_all()
		_compacted = null
	if _core != null:
		_core.free_all()
		_core = null
	edge = null
	for band: Band in [_near, _far, _reeds, _lake]:
		# Its layer's callables hold the band (TASK-329).
		if band.layer != null:
			band.layer.bounds = Callable()
			band.layer.multimesh_for = Callable()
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


## Height of the tallest clump (largest random scale, the largest height multiplier of the active
## meadow, current VisualScale) plus the wind sway.
static func max_clump_height() -> float:
	var meadow := LookPreset.meadow()
	var tallest := maxf(
		maxf(meadow["tall_height"], meadow["dry_stalk_height"]),
		maxf(meadow["nettle_height"], (meadow["flower_height"] as Vector2).y)
	)
	tallest = maxf(tallest, meadow["reed_height"])
	return (
		(
			CARD_HEIGHT
			* VisualScale.grass_scale()
			* (GrassPlanner.SCALE_MIN + GrassPlanner.SCALE_RANGE)
			* maxf(tallest, 1.0)
		)
		+ Wind.MAX_OFFSET
	)
