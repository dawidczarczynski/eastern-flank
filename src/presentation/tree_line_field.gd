class_name TreeLineField
extends Node3D
## The tree lines and hedgerows of the real-scale countryside drawn on the GPU (TASK-253b, ADR
## 0041; `true` VisualScale preset only). TreeLines (the reference, built once per map from the
## hedge balks, the OSM rows and the roadside lines) gives the lines; nothing is planned per tree:
##
## - full trees: a second compute pass of the forest's full-tree layer (CompactedScatterLayer
##   source, assets/shaders/tree_line_cells.glsl) runs one thread per slot of every piece and
##   appends the line trees within the forest's full range to the forest's own lists (species x
##   variant, the lite lists beyond `full_tree_lite_from_m`) – the same models, materials, shadows
##   and hand-over band, and not one draw call more; the lists' capacities grow by the most line
##   slots any disk of the range holds (capacities()).
## - impostors: the same shader's impostor pass (`impostor_pass`) on the layer's own
##   CompactedScatterLayer, one list of quads (tree_line_impostor.gdshader): every slot tree from
##   its own point of the band around the full trees' range (the forest's full_cap, mirrored every
##   frame) to `tree_line_far_m`, in view, never smaller than the speck floor. A per-vertex
##   derivation (one quad per slot, 96 k instances) cost ~1.6 ms at the suite's overview on the
##   RX 580, ~1.2 ms of it with every quad dropped at once: the per-tree work runs once a pass here.
##
## Without a RenderingDevice (headless, Compatibility) there is no compute pass and no line tree is
## drawn (the forest's own fallback does not cover them).

## The impostor list's node name prefix (CompactedScatterLayer: "<prefix>_all").
const NODE := "TreeLineImpostors"
const SHADER_IMPOSTOR := preload("res://assets/shaders/tree_line_impostor.gdshader")
const SHADER_CELLS := "res://assets/shaders/tree_line_cells.glsl"
## The forest's lists: MODELS near lists (species x variant), then one lite list per species.
const MODELS := 15
const SPECIES := 5
## The fields of the compute pass's own block (tree_line_cells.glsl binding 3): the impostor
## material's uniforms by name (tree_lines.gdshaderinc), then the pass's own.
const BLOCK_FIELDS: Array = [
	[&"line_seed", "uint"],
	[&"line_piece_count", "int"],
	[&"line_spacing", "vec4"],
	[&"line_width", "vec4"],
	[&"line_size_min", "vec4"],
	[&"line_size_max", "vec4"],
	[&"line_birch", "vec4"],
	[&"line_oak", "vec4"],
	[&"line_jitter", "float"],
	[&"line_noise_wavelength", "float"],
	[&"line_noise_share", "float"],
	[&"line_autumn", "float"],
	[&"line_min_ground", "float"],
	[&"height_origin", "vec2"],
	[&"height_step", "float"],
	[&"height_cells", "ivec2"],
	[&"water_surface", "float"],
	[&"use_near", "bool"],
	[&"near_origin", "vec2"],
	[&"near_step", "float"],
	[&"damage_on", "float"],
	[&"damage_rect", "vec4"],
	[&"damage_depth_max", "float"],
	[&"full_cap", "float"],
	[&"band_share", "float"],
	[&"lite_from", "float"],
	[&"sink", "float"],
	[&"tree_sink", "float"],
	[&"top", "float"],
	[&"line_scales", "vec2", 15],
	[&"line_lite_scales", "vec2", 15],
	[&"impostor_pass", "bool"],
	[&"far_reach", "float"],
	[&"speck_min_angle", "float"],
	[&"line_sizes", "vec4", 15],
]
## The textures of the compute pass (bindings 4..), by their uniform names; then the drawn near
## heights (8) and the damage field (9).
const BLOCK_TEXTURES: Array[StringName] = [&"line_vertices", &"line_pieces", &"heights"]

static var _block: Std430Block

var lines: TreeLines
## The damage field the compute pass reads (RealScaleVegetation.set_damage; null: none).
var damage: DamageField

var _forest: ForestField
var _material: ShaderMaterial
## The impostors' compacted list (null: no lines) and the bounds of every line tree.
var _far: CompactedScatterLayer
var _aabb := AABB()
## Holds the near heights' texture and window (NearHeightCache.bind).
var _near := ShaderMaterial.new()
var _use_near := false
var _source := -1
var _scales := PackedVector2Array()
var _lite_scales := PackedVector2Array()
var _top := 0.0
var _cap := -1.0
var _dummy_textures: Array[ImageTexture] = []


## The extra capacity of each of the forest's full-tree lists (MODELS near lists, then SPECIES lite
## lists) for the line trees of `tree_lines`: the most slots a disk of the near / the lite range
## holds (TreeLines.max_slots_within) times the largest share of the list's model, plus margin.
static func capacities(tree_lines: TreeLines, values: Dictionary = {}) -> PackedInt32Array:
	var v := values if not values.is_empty() else LookPreset.vegetation()
	var band := float(v["band_share"])
	var cap := MapScale.to_units(float(v["full_tree_range_m"]))
	var lite_from := MapScale.to_units(float(v["full_tree_lite_from_m"]))
	var near := tree_lines.max_slots_within(minf(lite_from, cap) * (1.0 + band))
	var far := tree_lines.max_slots_within(cap * (1.0 + band))
	var shares := species_shares(tree_lines)
	var result := PackedInt32Array()
	result.resize(MODELS + SPECIES)
	for s in SPECIES:
		if shares[s] <= 0.0:
			continue
		for variant in TreeMeshes.VARIANTS:
			result[s * TreeMeshes.VARIANTS + variant] = CompactedScatterLayer.list_capacity(
				near, shares[s] / TreeMeshes.VARIANTS
			)
		result[MODELS + s] = CompactedScatterLayer.list_capacity(far, shares[s])
	return result


## The largest share of each species (TreeSpecies.all() order) over the kinds of line.
static func species_shares(tree_lines: TreeLines) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(SPECIES)
	for k in TreeLines.KIND_COUNT:
		var b: float = tree_lines.birch[k]
		var o: float = tree_lines.oak[k]
		result[TreeLines.BIRCH] = maxf(result[TreeLines.BIRCH], b)
		result[TreeLines.OAK] = maxf(result[TreeLines.OAK], o - b)
		result[TreeLines.ALDER] = maxf(result[TreeLines.ALDER], 1.0 - o)
	return result


## The compute pass's block layout (BLOCK_FIELDS).
static func block_layout() -> Std430Block:
	if _block == null:
		_block = Std430Block.new(BLOCK_FIELDS)
	return _block


## Builds the impostors of `tree_lines` and, with a GPU, the compute pass in `forest`'s full-tree
## layer (call right after forest.setup, before its first pass). Main thread.
func setup(tree_lines: TreeLines, forest: ForestField) -> void:
	clear()
	lines = tree_lines
	_forest = forest
	if lines == null or lines.piece_count() == 0 or forest.fill() == null:
		return
	TreeField.prime_sizes()
	var values := LookPreset.vegetation()
	var band := float(values["band_share"])
	var crown := MapScale.to_units(float(values["tree_line_crown_m"]))
	_material = TreeImpostors.material(band, SHADER_IMPOSTOR)
	lines.bind(_material)
	SpeckLook.bind(_material)
	var forest_material := forest.impostor_material()
	for name: StringName in [&"heights", &"height_origin", &"height_step", &"height_cells"]:
		_material.set_shader_parameter(name, forest_material.get_shader_parameter(name))
	_material.set_shader_parameter(&"water_surface", TerrainSurface.WATER_SURFACE)
	_material.set_shader_parameter(&"sink", forest.impostor_sink())
	_material.set_shader_parameter(
		&"far_reach", MapScale.to_units(float(values["tree_line_far_m"]))
	)
	var sizes := PackedVector4Array()
	var leaves := PackedVector3Array()
	_scales.clear()
	_lite_scales.clear()
	_top = 0.0
	var species_list := TreeSpecies.all()
	for species in species_list:
		for variant in TreeMeshes.VARIANTS:
			var scale := TreeLines.model_scale(species, variant, crown)
			var model := TreeField.model_size(species, variant)
			var row := TreeImpostors.row(species, variant)
			sizes.append(
				Vector4(
					maxf(model.x, model.z) * scale.x * float(row[1]), model.y * scale.y, row[0], 0.0
				)
			)
			_scales.append(scale)
			_lite_scales.append(TreeLines.model_scale(species, variant, crown, true))
			_top = maxf(_top, model.y * scale.y)
		var leaf := TreeImpostors.leaf_color(species)
		leaves.append(Vector3(leaf.r, leaf.g, leaf.b))
	# The tallest line tree: the largest size share, the uneven top's swing and the tree's jitter.
	var most := maxf(maxf(lines.size_max.x, lines.size_max.y), lines.size_max.z)
	_top *= (
		most
		* (1.0 + lines.noise_share)
		* (TreeLines.HEIGHT_JITTER_MIN + TreeLines.HEIGHT_JITTER_SPAN)
	)
	_material.set_shader_parameter(&"line_top", _top)
	_material.set_shader_parameter(&"line_sizes", sizes)
	_material.set_shader_parameter(&"leaf_colors", leaves)
	_far = CompactedScatterLayer.new()
	_far.name_prefix = NODE
	_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var impostors := {
		"mesh": TreeImpostors.mesh(),
		"material": _material,
		"capacity": CompactedScatterLayer.list_capacity(_slot_total(), 1.0),
		"name": "all",
	}
	_aabb = _bounds()
	_far.setup(self, SHADER_CELLS, [impostors], block_layout().size, _textures)
	_far.set_active(true)
	# In view from the start (the layer bounds its nodes on its first pass): the material's
	# pipelines compile while the battle loads, not on the first frames of play.
	for node in _far.nodes():
		node.custom_aabb = _aabb
	var full := forest.full_trees_field()
	if full != null and full.gpu() and CompactedScatterLayer.available(SHADER_CELLS):
		_source = full.add_source(SHADER_CELLS, block_layout().size, _textures, _pass)
	sync_cap()


## Every slot of every piece (the impostor list's capacity).
func _slot_total() -> int:
	var total := 0
	for entry in lines.pieces:
		total += int(entry.w)
	return total


## The impostor pass for a camera at `camera` (world) with the frustum `planes` and the sun towards
## `toward_sun` (main thread; RealScaleVegetation's compacted passes).
func update(camera: Vector3, planes: PackedVector4Array, toward_sun: Vector3) -> void:
	if _far == null or not _far.gpu():
		return
	_far.set_view(planes, toward_sun)
	var made := _pass(camera)
	_far.dispatch(camera, made[1], made[0], block(true), _aabb)


## World bounds of every line, the lattice heights under them and the tallest tree with its
## widest crown (a quad turns with the camera).
func _bounds() -> AABB:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for v in lines.vertices:
		lo = Vector2(minf(lo.x, v.x), minf(lo.y, v.y))
		hi = Vector2(maxf(hi.x, v.x), maxf(hi.y, v.y))
	var span := _forest.height_span(Rect2(lo, hi - lo))
	var margin := _top + maxf(lines.width.x, maxf(lines.width.y, lines.width.z))
	var bottom := span.x - _top
	return AABB(
		Vector3(lo.x - margin, bottom, lo.y - margin),
		Vector3(
			hi.x - lo.x + 2.0 * margin, span.y + 2.0 * _top - bottom, hi.y - lo.y + 2.0 * margin
		)
	)


## The impostors start where the forest's full trees end (its full_cap; 0 without the compute
## pass): main thread, every frame (a no-op when nothing changed).
func sync_cap() -> void:
	if _material == null or _forest == null:
		return
	var full := _forest.full_trees_field()
	var cap := 0.0
	if _source >= 0 and full != null:
		cap = float(_forest.impostor_material().get_shader_parameter(&"full_cap"))
	if is_equal_approx(cap, _cap):
		return
	_cap = cap
	_material.set_shader_parameter(&"full_cap", cap)


## The line trees stand on the drawn near surface of `cache` (null: on the lattice).
func use_near_heights(cache: NearHeightCache) -> void:
	_use_near = cache != null
	if cache != null:
		cache.bind(_near)


## The forest pass's extra dispatch (ForestFullTrees.add_source): every slot of every piece
## (x slot, y piece), this frame's block.
func _pass(_camera: Vector3) -> Array:
	var step := minf(lines.spacing.x, minf(lines.spacing.y, lines.spacing.z))
	return [Rect2i(0, 0, TreeLines.PIECE_SLOTS, lines.piece_count()), step, block()]


## The compute pass's block for now: the impostor material's line and lattice uniforms, the
## forest's range, band, sinks and lite distance, the drawn near window, the damage field.
func block(impostor := false) -> PackedByteArray:
	var full := _forest.full_trees_field()
	var values := LookPreset.vegetation()
	var overrides := {
		&"use_near": _use_near,
		&"near_origin": _near.get_shader_parameter(&"near_origin") if _use_near else Vector2.ZERO,
		&"near_step": float(_near.get_shader_parameter(&"near_step")) if _use_near else 1.0,
		&"damage_on": 0.0,
		&"full_cap": maxf(_cap, 0.0) if impostor else (full.cap() if full != null else 0.0),
		&"band_share": float(values["band_share"]),
		&"lite_from": full.lite_from if full != null else 1.0e9,
		&"sink": _forest.impostor_sink(),
		&"tree_sink": TreeField.sink(&"pine", values),
		&"top": _top,
		&"line_scales": _scales,
		&"line_lite_scales": _lite_scales,
		&"impostor_pass": impostor,
		&"far_reach": float(_material.get_shader_parameter(&"far_reach")),
	}
	if damage != null:
		overrides.merge(damage.block_values(), true)
	return block_layout().pack_material(_material, overrides)


## Render thread (CompactedScatterLayer): the lines' textures, the drawn near heights and the
## damage field's texture (an RID; null without a field: a stand-in the pass does not read).
func _textures() -> Array:
	var result: Array = []
	for name in BLOCK_TEXTURES:
		result.append(_material.get_shader_parameter(name) as Texture2D)
	var near: Texture2D = _near.get_shader_parameter(&"near_heights") if _use_near else null
	result.append(near if near != null else _dummy(Image.FORMAT_RF))
	var field := damage.rd_texture() if damage != null else RID()
	result.append(field if field.is_valid() else null)
	return result


func _dummy(format: Image.Format) -> ImageTexture:
	var texture := ImageTexture.create_from_image(Image.create(1, 1, false, format))
	_dummy_textures.append(texture)
	return texture


## The impostor list's node (null: no lines) and its material.
func impostor_node() -> MultiMeshInstance3D:
	return _far.nodes()[0] if _far != null and not _far.nodes().is_empty() else null


func material() -> ShaderMaterial:
	return _material


## Whether the line trees near the camera are full trees of the forest's compute pass.
func has_full_trees() -> bool:
	return _source >= 0


## The model-to-world scales (x width, y height at size share 1) the compute pass gives the near and
## the lite models (tests).
func scales() -> Array[PackedVector2Array]:
	return [_scales, _lite_scales]


## The full line trees around `camera` by the GDScript reference of tree_line_cells.glsl: the slot
## trees whose impostor-base distance is inside their own point of the band around the forest's
## range (the hand-over), `lite` beyond their point of the lite band, with the model-to-world
## `transform` (on the lattice height sunk by the tree sink; the pass stands them on the drawn near
## surface). Pure; tests.
func full_trees_around(camera: Vector3, cap: float, lite_from: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var band := float(LookPreset.vegetation()["band_share"])
	var sink := _forest.impostor_sink()
	var tree_sink := TreeField.sink(&"pine", LookPreset.vegetation())
	for piece in lines.piece_count():
		for tree in lines.piece_trees(piece):
			var p: Vector3 = tree["position"]
			var phase: float = (tree["custom"] as Color).a
			var judged := Vector3(p.x, p.y - sink, p.z).distance_to(camera)
			if judged >= lerpf(cap * (1.0 - band), cap * (1.0 + band), phase):
				continue
			var lite := judged >= lerpf(lite_from * (1.0 - band), lite_from * (1.0 + band), phase)
			var model: int = int(tree["species"]) * TreeMeshes.VARIANTS + int(tree["variant"])
			var scale := _lite_scales[model] if lite else _scales[model]
			var basis := (
				Basis(Vector3.UP, tree["yaw"])
				* Basis.from_scale(
					Vector3(
						tree["scale"] * scale.x,
						tree["height_scale"] * scale.y,
						tree["scale"] * scale.x
					)
				)
			)
			tree["lite"] = lite
			tree["list"] = MODELS + int(tree["species"]) if lite else model
			tree["transform"] = Transform3D(basis, Vector3(p.x, p.y - tree_sink, p.z))
			result.append(tree)
	return result


func clear() -> void:
	if _far != null:
		_far.free_all()
	_far = null
	_material = null
	lines = null
	_forest = null
	_source = -1
	_cap = -1.0
	_use_near = false
	_near = ShaderMaterial.new()
	_dummy_textures.clear()
