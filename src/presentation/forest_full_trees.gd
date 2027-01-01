class_name ForestFullTrees
extends RefCounted
## The full 3D trees of the real-scale forest, compacted on the GPU (TASK-221 follow-up, ADR 0027
## amendment 2). Every frame a compute pass (assets/shaders/forest_cells.glsl) derives the tree of
## every fill cell around the camera and appends the ones inside their full range to the list of
## their model (species x variant); the lists are copied into the buffers of 15 MultiMeshes, one
## per model, drawn with the ordinary tree material (forest_tree.gdshader). Beyond LookPreset
## `full_tree_lite_from_m` a tree goes to its species' lite list instead (TASK-248: TreeMeshes.lite,
## half the leaf cards at the same leaf area; the trees' vertices were the cost at `in_forest`).
## A tree costs the vertices of its own model only: the vertex shader no longer derives it from a
## cell, so a cell is not paid for 15 models any more (35 ms at the old 255 m range, ADR 0027
## decision 4).
##
## The machinery (lists, capacities, copies, async counts, frustum rejection with the sun's margin)
## is CompactedScatterLayer's (TASK-236); this class holds the forest's block and its bounds.
## Nothing is planned on the CPU: the lists have a fixed capacity per model (the worst case of a
## fully stood-on forest in range, plus margin), the unused instances of a list are zero (collapsed
## by the vertex shader). Without a RenderingDevice (headless, the Compatibility renderer) the field
## is not available: `available()` is false and the impostors take the trees from the camera on.
##
## The reference of the compute pass in GDScript: ForestField.full_trees_around (tests).

const SHADER_PATH := "res://assets/shaders/forest_cells.glsl"
const SHADER_TREE := preload("res://assets/shaders/forest_tree.gdshader")
const MODELS := 15
## The middle-distance lists (TASK-248): one per species after the MODELS near lists, drawn with
## TreeMeshes.lite of its variant 0 (half the leaf cards, the same leaf area) beyond LookPreset
## `full_tree_lite_from_m` (each tree at its own point of the band around it).
const LITE_MODELS := 5
## Bytes of the forest's own block (the shader's `Params`, binding 3).
const PARAMS_BYTES := 544
## Uniforms of the map the compute pass reads from the impostor material (ForestFill.bind and the
## lattice).
const MAP_UNIFORMS: Array[StringName] = [
	&"forest_seed",
	&"spacing",
	&"min_ground",
	&"high_ground",
	&"conifer_chance",
	&"shares",
	&"autumn_share",
	&"fill_area",
	&"mask_per_unit",
	&"use_parcels",
	&"parcel_origin_m",
	&"parcel_metres_per_pixel",
	&"metres_per_unit",
	&"height_origin",
	&"height_step",
	&"height_cells",
	&"water_surface",
	&"mantle_a",
	&"mantle_b",
	&"mantle_c",
	&"mantle_rect",
]

## The damage field the pass reads (TASK-238; ForestField sets it, null: none).
var damage: DamageField
## The centre of the band where a tree switches to its species' lite mesh (world units; LookPreset
## `full_tree_lite_from_m`). Set before setup(): it sizes the near lists.
var lite_from := INF
## Extra instances per list (MODELS near lists, then LITE_MODELS lite lists) for the items other
## compute passes append (TASK-253b: the tree lines, TreeLineField.capacities). Set before setup().
var extra_capacity := PackedInt32Array()

var _parent: Node3D
## The map's uniforms and textures (the impostor material's).
var _map: ShaderMaterial
## Holds the near heights' texture and window origin (NearHeightCache.bind).
var _near := ShaderMaterial.new()
var _use_near := false
## The compute layer: the lists, their MultiMeshes and the GPU side.
var _layer := CompactedScatterLayer.new()
## Per model the model-to-world scale (x, z, y), and the one of its species' lite mesh.
var _scales := PackedVector2Array()
var _lite_scales := PackedVector2Array()
var _spacing := 1.0
## The range of the trees now (the centre of their band) and the most it can get (the lists'
## capacity is sized for it): the view's far edge, see set_range().
var _cap := 0.0
var _cap_max := 0.0
var _band := 0.08
var _sink := 0.0
var _hand_over_sink := 0.0
## Lowest and highest y of the trees' bounds (world units).
var _bounds_y := Vector2.ZERO
## The tallest tree above its base (world units): the frustum test's bounds.
var _top := 0.0
var _verify := false
var _frames := 0
var _dummy_textures: Array[ImageTexture] = []
## Per source of add_source: [layer source index, Callable(camera) -> [window, spacing, block]].
var _sources: Array = []


## Whether the compute pass can run here: a RenderingDevice and the imported shader.
static func available() -> bool:
	return CompactedScatterLayer.available(SHADER_PATH)


## The capacity of the list of a model: the expected count of cells that hold it in a disk of
## `radius` (a forest on every cell), plus margin.
static func list_capacity(radius: float, spacing: float, probability: float) -> int:
	return CompactedScatterLayer.list_capacity(
		CompactedScatterLayer.disk_cells(radius, spacing), probability
	)


## Upper bound of the share of cells that hold a tree of each species (TreeSpecies.all() order), by
## the fill's cumulative `shares` and conifer chances: ground that is all high or all low.
static func species_shares(shares: Vector4, conifer_chance: Vector2) -> PackedFloat32Array:
	var most := maxf(conifer_chance.x, conifer_chance.y)
	var least := minf(conifer_chance.x, conifer_chance.y)
	return PackedFloat32Array(
		[
			most * shares.x,
			most * (1.0 - shares.x),
			(1.0 - least) * shares.y,
			(1.0 - least) * (shares.z - shares.y),
			(1.0 - least) * (1.0 - shares.z),
		]
	)


## Builds the nodes and buffers. `map` is the material ForestFill.bind and the lattice uniforms
## went to; `species_data` per species (TreeSpecies.all() order): {"scales": Array of Vector2 per
## variant (x, z width scale, y height scale), "lite_scales": the same for the species' lite mesh};
## `cap` the most the range of the trees can get (the centre of their band; set_range() moves it),
## `band` the band's half width (share), `sink` the base sink of a full tree, `hand_over_sink` the
## impostor's, `span` the lowest / highest lattice height of the map, `top` the tallest tree above
## its base (world units).
func setup(
	parent: Node3D,
	map: ShaderMaterial,
	species_data: Array,
	cap: float,
	band: float,
	sink: float,
	hand_over_sink: float,
	span: Vector2,
	top: float,
	slack: float
) -> void:
	free_all()
	_parent = parent
	_map = map
	_cap = cap
	_cap_max = cap
	_band = band
	_sink = sink
	_hand_over_sink = hand_over_sink
	_top = top
	_spacing = float(map.get_shader_parameter(&"spacing"))
	_bounds_y = Vector2(span.x - slack - sink, span.y + slack + top)
	_verify = OS.get_environment("FOREST_FULL_VERIFY") != ""
	if _verify:
		print(
			(
				"Forest full trees: gpu=%s rd=%s"
				% [available(), RenderingServer.get_rendering_device() != null]
			)
		)
	var species := TreeSpecies.all()
	var shares: PackedFloat32Array = species_shares(
		map.get_shader_parameter(&"shares"), map.get_shader_parameter(&"conifer_chance")
	)
	_scales.resize(MODELS)
	_lite_scales.resize(MODELS)
	# On the battle look lighter meshes cast the trees' shadows (TASK-342: 4.4 of 22.3 ms in a
	# forest).
	var shades := func(id: StringName, variant: int, near: bool) -> Mesh:
		return TreeMeshes.shade(id, variant, near) if TreeMeshes.rich else null
	var models: Array = []
	var lite_models: Array = []
	var radius := cap * (1.0 + band)
	# The near lists hold the trees up to the lite band's far end only.
	var near_radius := minf(lite_from, cap) * (1.0 + band)
	for s in species.size():
		var data: Dictionary = species_data[s]
		var material := TreeField.new_material(species[s])
		material.shader = SHADER_TREE
		# The compute pass decides the range (tree by tree, by the impostor's own band).
		material.set_shader_parameter(&"lod_in", TreeField.NO_LOD_IN)
		material.set_shader_parameter(&"lod_out", TreeField.NO_LOD_OUT)
		for v in TreeMeshes.VARIANTS:
			var m := s * TreeMeshes.VARIANTS + v
			_scales[m] = (data["scales"] as Array)[v]
			_lite_scales[m] = (data["lite_scales"] as Array)[v]
			(
				models
				. append(
					{
						"mesh": TreeMeshes.lod0(species[s], v),
						"shadow_mesh": shades.call(species[s], v, true),
						"material": material,
						"capacity":
						(
							list_capacity(
								near_radius, _spacing, shares[s] / float(TreeMeshes.VARIANTS)
							)
							+ _extra(m)
						),
						"name": "%s_%d" % [species[s], v],
					}
				)
			)
		(
			lite_models
			. append(
				{
					"mesh": TreeMeshes.lite(species[s], 0),
					"shadow_mesh": shades.call(species[s], 0, false),
					"material": material,
					"capacity": list_capacity(radius, _spacing, shares[s]) + _extra(MODELS + s),
					"name": "%s_lite" % species[s],
				}
			)
		)
	models.append_array(lite_models)
	_layer = CompactedScatterLayer.new()
	_layer.name_prefix = "ForestFull"
	_layer.layers |= WaterMirror.seen_layers()
	_layer.verify = _verify
	_layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_layer.setup(parent, SHADER_PATH, models, PARAMS_BYTES, _textures)
	# Every model's pipelines compile behind the loading screen (end_warm_up after it, TASK-275k).
	_layer.add_warm_up(parent)


func _extra(list: int) -> int:
	return extra_capacity[list] if list < extra_capacity.size() else 0


## Adds a compute pass whose items go to the full trees' lists (CompactedScatterLayer.add_source):
## `pass_of` (Callable(camera: Vector3) -> [window: Rect2i, spacing, block: PackedByteArray]) gives
## its window and block every pass. Call after setup(); -1 when it cannot run (no GPU, no shader).
func add_source(
	shader_path: String, block_bytes: int, textures_of: Callable, pass_of: Callable
) -> int:
	var index := _layer.add_source(shader_path, block_bytes, textures_of)
	if index >= 0:
		_sources.append([index, pass_of])
	return index


## FOREST_FULL_VERIFY: whether this pass prints the GPU counts against the reference (now and
## then, ForestField._print_full_verify).
func verify_due() -> bool:
	return _verify and _layer.is_active() and _frames % 40 == 8


## The tallest tree above its base (world units): the frustum test's bounds.
func top() -> float:
	return _top


## Whether the trees stand on the drawn near surface (else on the lattice).
func uses_near_heights() -> bool:
	return _use_near


## Whether the GPU draws the full trees (else the impostors start at the camera).
func gpu() -> bool:
	return _layer.gpu()


## The reach of the trees now, world units (the compute window's radius); the widest it can get.
func reach_max() -> float:
	return _cap_max * (1.0 + _band)


func reach() -> float:
	return _cap * (1.0 + _band)


## The range of the trees now (world units, the centre of their band).
func cap() -> float:
	return _cap


## Capacities of the lists (tests).
func capacities() -> PackedInt32Array:
	return _layer.capacities()


func nodes() -> Array[MultiMeshInstance3D]:
	return _layer.nodes()


## The compute layer (tests, debug).
func layer() -> CompactedScatterLayer:
	return _layer


## The trees stand on the drawn near surface of `cache` (null: on the lattice).
func use_near_heights(cache: NearHeightCache) -> void:
	_use_near = cache != null
	if cache != null:
		cache.bind(_near)


## The trees' range now (world units): they are full trees up to it, the impostors beyond (each
## tree at its own point of the band). Clamped to [`min_cap`, the setup's cap].
func set_range(cap: float, min_cap: float) -> void:
	_cap = clampf(cap, minf(min_cap, _cap_max), _cap_max)


## Switches the field on or off (off: nothing is computed, the nodes hide).
func set_active(on: bool) -> void:
	if _verify and on != _layer.is_active():
		print("Forest full trees: active=%s" % on)
	_layer.set_active(on)


## The view of the next passes (CompactedScatterLayer.set_view): frustum planes and the sun.
func set_view(planes: PackedVector4Array, toward_sun: Vector3) -> void:
	_layer.set_view(planes, toward_sun)


## One frame: the compute pass for a camera at `camera` (world).
func update(camera: Vector3) -> void:
	if not _layer.gpu() or not _layer.is_active():
		return
	var reach := reach()
	var window := CompactedScatterLayer.window_around(Vector2(camera.x, camera.z), reach, _spacing)
	if _verify and _frames < 3:
		print("Forest full trees: camera %s" % camera)
	_frames += 1
	var bounds := AABB(
		Vector3(camera.x - reach, _bounds_y.x, camera.z - reach),
		Vector3(2.0 * reach, _bounds_y.y - _bounds_y.x, 2.0 * reach)
	)
	var extra: Array = []
	for entry: Array in _sources:
		var made: Array = (entry[1] as Callable).call(camera)
		if not made.is_empty():
			extra.append([entry[0], made[0], made[1], made[2]])
	_layer.dispatch(camera, _spacing, window, _params(), bounds, extra)


## The forest's block of the compute pass (the shader's `Params`, binding 3).
func _params() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(PARAMS_BYTES)
	var at := 0
	var map := _map
	var use_parcels: bool = map.get_shader_parameter(&"use_parcels")
	# flags
	at = _u(b, at, int(map.get_shader_parameter(&"forest_seed")))
	at = _u(b, at, 1 if use_parcels else 0)
	at = _u(b, at, 1 if _use_near else 0)
	at = _u(b, at, 0)
	var cells: Vector2i = map.get_shader_parameter(&"height_cells")
	at = _i4(b, at, cells.x, cells.y, 0, 0)
	at = _f4(b, at, map.get_shader_parameter(&"fill_area"))
	at = _f4(
		b,
		at,
		Vector4(
			float(map.get_shader_parameter(&"min_ground")),
			float(map.get_shader_parameter(&"high_ground")),
			float(map.get_shader_parameter(&"water_surface")),
			float(map.get_shader_parameter(&"metres_per_unit"))
		)
	)
	var chance: Vector2 = map.get_shader_parameter(&"conifer_chance")
	at = _f4(
		b,
		at,
		Vector4(
			chance.x,
			chance.y,
			float(map.get_shader_parameter(&"autumn_share")),
			float(map.get_shader_parameter(&"mask_per_unit"))
		)
	)
	at = _f4(b, at, map.get_shader_parameter(&"shares"))
	var origin: Vector2 = map.get_shader_parameter(&"height_origin")
	at = _f4(
		b,
		at,
		Vector4(
			origin.x, origin.y, float(map.get_shader_parameter(&"height_step")), _hand_over_sink
		)
	)
	var near_origin: Vector2 = (
		_near.get_shader_parameter(&"near_origin") if _use_near else Vector2.ZERO
	)
	var near_step: float = float(_near.get_shader_parameter(&"near_step")) if _use_near else 1.0
	at = _f4(b, at, Vector4(near_origin.x, near_origin.y, near_step, _sink))
	var parcel_origin: Vector2 = (
		map.get_shader_parameter(&"parcel_origin_m") if use_parcels else Vector2.ZERO
	)
	var parcel_step: float = (
		float(map.get_shader_parameter(&"parcel_metres_per_pixel")) if use_parcels else 1.0
	)
	at = _f4(b, at, Vector4(parcel_origin.x, parcel_origin.y, parcel_step, _band))
	# The range, and the frustum test's bounds: the tallest tree, a crown half as wide as it.
	at = _f4(b, at, Vector4(_cap, _top, _top * 0.5, minf(lite_from, 1.0e9)))
	# Every species' full band is centred on the range (the view's far edge decides it).
	for n in 2:
		at = _f4(b, at, Vector4(_cap, _cap, _cap, _cap))
	for n in 8:
		var a := _scales[n * 2] if n * 2 < MODELS else Vector2.ZERO
		var c := _scales[n * 2 + 1] if n * 2 + 1 < MODELS else Vector2.ZERO
		at = _f4(b, at, Vector4(a.x, a.y, c.x, c.y))
	for n in 8:
		var a := _lite_scales[n * 2] if n * 2 < MODELS else Vector2.ZERO
		var c := _lite_scales[n * 2 + 1] if n * 2 + 1 < MODELS else Vector2.ZERO
		at = _f4(b, at, Vector4(a.x, a.y, c.x, c.y))
	# The damage field (TASK-238): its rect, then on and the deepest crater.
	var values := damage.block_values() if damage != null else {}
	at = _f4(b, at, values.get(&"damage_rect", Vector4(0.0, 0.0, 1.0, 1.0)))
	at = _f4(
		b,
		at,
		Vector4(values.get(&"damage_on", 0.0), values.get(&"damage_depth_max", 0.0), 0.0, 0.0)
	)
	# The forest edge mantle (TASK-253c): a, b, c, rect.
	for name: StringName in [&"mantle_a", &"mantle_b", &"mantle_c", &"mantle_rect"]:
		at = _f4(b, at, map.get_shader_parameter(name))
	return b


static func _u(b: PackedByteArray, at: int, value: int) -> int:
	return CompactedScatterLayer.put_u(b, at, value)


static func _i4(b: PackedByteArray, at: int, x: int, y: int, z: int, w: int) -> int:
	return CompactedScatterLayer.put_i4(b, at, x, y, z, w)


static func _f4(b: PackedByteArray, at: int, v: Vector4) -> int:
	return CompactedScatterLayer.put_f4(b, at, v)


## The textures of the compute pass (bindings 4..7), asked on its first frame.
## Render thread (CompactedScatterLayer): the map's textures, then the damage field's (an RID;
## null without a field: a stand-in the pass does not read).
func _textures() -> Array:
	var field := damage.rd_texture() if damage != null else RID()
	return [
		_map.get_shader_parameter(&"forest_mask"),
		_parcels_texture(),
		_map.get_shader_parameter(&"heights"),
		_near_texture(),
		field if field.is_valid() else null,
		_map.get_shader_parameter(&"mantle_cover"),
	]


func _parcels_texture() -> Texture2D:
	var texture: Texture2D = _map.get_shader_parameter(&"parcels")
	return texture if texture != null else _dummy(Image.FORMAT_R8)


func _near_texture() -> Texture2D:
	var texture: Texture2D = _near.get_shader_parameter(&"near_heights") if _use_near else null
	return texture if texture != null else _dummy(Image.FORMAT_RF)


func _dummy(format: Image.Format) -> ImageTexture:
	var texture := ImageTexture.create_from_image(Image.create(1, 1, false, format))
	_dummy_textures.append(texture)
	return texture


## Frees the warm-up nodes (the loading screen's warm-up frames are over).
func end_warm_up() -> void:
	if _layer != null:
		_layer.end_warm_up()


## Frees the nodes and the GPU resources.
func free_all() -> void:
	_layer.free_all()
	_sources.clear()
	_dummy_textures.clear()
