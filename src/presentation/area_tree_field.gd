class_name AreaTreeField
extends Node3D
## The scattered trees of the real-scale countryside drawn on the GPU (TASK-275k): the odd tree on
## open land, the planned trees of the forest (on top of the dense ForestFill) and the young trees
## along the forest outline. AreaTreeRules (the reference) puts them on a jittered grid; nothing is
## planned per tree (until TASK-275k ScatterPlanner planned them per hex in every foliage chunk,
## ~26 s of worker time at 47:45):
##
## - full trees: a second compute pass of the forest's full-tree layer (CompactedScatterLayer
##   source, ADR 0041, assets/shaders/area_tree_cells.glsl) runs one thread per cell of a window
##   around the camera and appends the trees within the forest's full range to the forest's own
##   lists (species x variant, the lite lists beyond `full_tree_lite_from_m`) - the same models,
##   materials, shadows and hand-over band, and not one draw call more; the lists' capacities grow
##   by capacities().
## - impostors: the same shader's impostor pass (`impostor_pass`) on the field's own
##   CompactedScatterLayer, one list of quads drawn by tree_line_impostor.gdshader (the tree lines'
##   impostor look): every tree from its own point of the band around the full trees' range
##   (sync_cap: the value the full pass judges by too) to its far end - where the canopy shell
##   starts on the forest (VegetationRanges.impostor_range), where it is under the vanish angle
##   elsewhere (vanish_range), never beyond `far_reach` (the old trees layer's build ring).
##
## The towns (TASK-274c): `green` adds a second pass of both kinds on a finer grid (TownTreeRules)
## to the same lists, and the open country's passes leave the town ground to it.
##
## Without a RenderingDevice (headless, Compatibility) there is no compute pass: gpu() is false and
## FoliageChunks keeps planning these trees on the CPU (ScatterPlanner, the fallback).

## The impostor list's node name prefix (CompactedScatterLayer: "<prefix>_all").
const NODE := "AreaTreeImpostors"
const SHADER_IMPOSTOR := preload("res://assets/shaders/tree_line_impostor.gdshader")
const SHADER_CELLS := "res://assets/shaders/area_tree_cells.glsl"
## The forest's lists: MODELS near lists (species x variant), then one lite list per species.
const MODELS := 15
const SPECIES := 5
## The fields of the compute pass's own block (area_tree_cells.glsl binding 3).
const OWN_FIELDS: Array = [
	[&"area_seed", "uint"],
	[&"area_spacing", "float"],
	[&"area_shares", "vec4"],
	[&"mask_area", "vec4"],
	[&"mask_per_unit", "float"],
	[&"use_parcels", "bool"],
	[&"parcel_origin_m", "vec2"],
	[&"parcel_metres_per_pixel", "float"],
	[&"metres_per_unit", "float"],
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
	[&"tree_scales", "vec2", 15],
	[&"tree_lite_scales", "vec2", 15],
	[&"impostor_pass", "bool"],
	[&"far_reach", "float"],
	[&"far_open", "float", 5],
	[&"far_canopy", "float", 5],
	[&"tree_sizes", "vec4", 15],
]
const BLOCK_FIELDS: Array = OWN_FIELDS + TownGreenMap.BLOCK_FIELDS + TownTreeRules.FIELDS
## The most cells holding a tree: every tree candidate (on the forest) and every edge candidate
## that can be a young tree; the open-land share of the cells.
const CELL_SHARE := (
	AreaTreeRules.TREE_SHARE + (1.0 - AreaTreeRules.TREE_SHARE) * AreaTreeRules.EDGE_TREE_SHARE
)
const OPEN_SHARE := AreaTreeRules.TREE_SHARE * AreaTreeRules.OPEN_KEEP
## The widest scale of a tree (AreaTreeRules.TREE_SCALE) and its tallest height factor.
const MAX_SCALE := AreaTreeRules.TREE_SCALE.x + AreaTreeRules.TREE_SCALE.y
const MAX_HEIGHT := AreaTreeRules.HEIGHT_MIN + AreaTreeRules.HEIGHT_SPAN

static var _block: Std430Block

var rules: AreaTreeRules
## The damage field the compute pass reads (RealScaleVegetation.set_damage; null: none).
var damage: DamageField

## The town green, set before `setup` (null: no town trees).
var green: TownGreenMap
var town_rules: TownTreeRules

var _forest: ForestField
var _material: ShaderMaterial
## The map's textures (the shrubs' masks, the parcels, the lattice heights) by uniform name.
var _map := ShaderMaterial.new()
var _far: CompactedScatterLayer
var _aabb := AABB()
## Holds the near heights' texture and window (NearHeightCache.bind).
var _near := ShaderMaterial.new()
var _use_near := false
var _source := -1
## The town pass of the impostors (_far.add_source; -1: none).
var _town_far := -1
var _values: Dictionary = {}
var _cap := -1.0
var _dummy_textures: Array[ImageTexture] = []


## The block layout of the compute pass (BLOCK_FIELDS).
static func block_layout() -> Std430Block:
	if _block == null:
		_block = Std430Block.new(BLOCK_FIELDS)
	return _block


## The extra capacity of each of the forest's full-tree lists (MODELS near lists, then SPECIES
## lite lists) for the area trees: the cells of a disk of the near / the lite range on the rules'
## grid, CELL_SHARE of them holding a tree, times the largest share of the list's species.
static func capacities(values: Dictionary = {}, town: TownGreenRules = null) -> PackedInt32Array:
	var v := values if not values.is_empty() else LookPreset.vegetation()
	var band := float(v["band_share"])
	var cap := MapScale.to_units(float(v["full_tree_range_m"]))
	var lite_from := MapScale.to_units(float(v["full_tree_lite_from_m"]))
	var spacing := AreaTreeRules.spacing_of()
	var near := CompactedScatterLayer.disk_cells(minf(lite_from, cap) * (1.0 + band), spacing)
	var far := CompactedScatterLayer.disk_cells(cap * (1.0 + band), spacing)
	var shares := species_shares()
	# In a town the denser of the two grids counts (a cell belongs to one of them).
	var town_near := PackedFloat32Array([0, 0, 0, 0, 0])
	var town_far := town_near.duplicate()
	if town != null:
		town_near = TownTreeRules.species_capacity(town, minf(lite_from, cap) * (1.0 + band))
		town_far = TownTreeRules.species_capacity(town, cap * (1.0 + band))
	var result := PackedInt32Array()
	result.resize(MODELS + SPECIES)
	for s in SPECIES:
		for variant in TreeMeshes.VARIANTS:
			result[s * TreeMeshes.VARIANTS + variant] = CompactedScatterLayer.list_capacity(
				maxf(near * CELL_SHARE * shares[s], town_near[s]) / TreeMeshes.VARIANTS, 1.0
			)
		result[MODELS + s] = CompactedScatterLayer.list_capacity(
			maxf(far * CELL_SHARE * shares[s], town_far[s]), 1.0
		)
	return result


## The largest share of each species (TreeSpecies.all() order) among the trees: ground all high
## or all low (ForestFullTrees.species_shares over the rules' cumulative shares).
static func species_shares() -> PackedFloat32Array:
	var pine := LookPreset.share(&"pine", TreeSpecies.SHARES[&"pine"])
	var spruce := LookPreset.share(&"spruce", TreeSpecies.SHARES[&"spruce"])
	var birch := LookPreset.share(&"birch", TreeSpecies.SHARES[&"birch"])
	var oak := LookPreset.share(&"oak", TreeSpecies.SHARES[&"oak"])
	var alder := LookPreset.share(&"alder", TreeSpecies.SHARES[&"alder"])
	var deciduous := maxf(birch + oak + alder, 1.0e-6)
	return ForestFullTrees.species_shares(
		Vector4(
			pine / maxf(pine + spruce, 1.0e-6), birch / deciduous, (birch + oak) / deciduous, 0.0
		),
		AreaTreeRules.CONIFER_CHANCE
	)


## Whether the compute pass can run here: a RenderingDevice and the imported shader.
static func available() -> bool:
	return CompactedScatterLayer.available(SHADER_CELLS)


## The capacity of the impostor list for a far reach `far_reach` (world units): the open-land trees
## of the whole disk and every tree of the disk of the largest canopy end.
static func impostor_capacity(
	far_reach: float, canopy_end: float, band: float, town_trees := 0.0
) -> int:
	var spacing := AreaTreeRules.spacing_of()
	var open := CompactedScatterLayer.disk_cells(far_reach * (1.0 + band), spacing)
	var canopy := CompactedScatterLayer.disk_cells(
		minf(canopy_end, far_reach) * (1.0 + band), spacing
	)
	return CompactedScatterLayer.list_capacity(
		open * OPEN_SHARE + canopy * CELL_SHARE + town_trees, 1.0
	)


## Builds the field over the shrubs' masks (`shrubs` set up already: its masks and lattice heights)
## with `parcels` (null: none) and, with a GPU, the compute passes: the full trees in `forest`'s
## full-tree layer (forest.setup ran with capacities() in its line_capacity) and the impostors.
## `far_reach` (world units) bounds the impostors. Main thread.
func setup(
	shrubs: ShrubField, forest: ForestField, seed_value: int, parcels: ParcelMap, far_reach: float
) -> void:
	clear()
	if shrubs.masks == null or shrubs.lattice() == null or forest.fill() == null:
		return
	_forest = forest
	rules = AreaTreeRules.new(shrubs.masks, shrubs.lattice().mesh_height_at, seed_value, parcels)
	rules.green = green
	town_rules = null
	if green != null:
		town_rules = TownTreeRules.new(green, rules, shrubs.lattice().mesh_height_at, seed_value)
		green.textures()  # made on this thread, read on the render thread
	shrubs.masks.bind(_map)
	shrubs.bind_terrain(_map)
	if parcels != null:
		_map.set_shader_parameter(&"parcels", parcels.texture())
	if not available():
		return
	TreeField.prime_sizes()
	var values := LookPreset.vegetation()
	var band := float(values["band_share"])
	_material = TreeImpostors.material(band, SHADER_IMPOSTOR)
	SpeckLook.bind(_material)
	_material.set_shader_parameter(&"height_step", TerrainLattice.STEP)
	_material.set_shader_parameter(&"far_reach", far_reach)
	var sizes := PackedVector4Array()
	var leaves := PackedVector3Array()
	var scales := PackedVector2Array()
	var lite_scales := PackedVector2Array()
	var far_open := PackedFloat32Array()
	var far_canopy := PackedFloat32Array()
	var top := 0.0
	var canopy_end := 0.0
	for species in TreeSpecies.all():
		for variant in TreeMeshes.VARIANTS:
			var scale := TreeLines.model_scale(species, variant, INF)
			var model := TreeField.model_size(species, variant)
			var row := TreeImpostors.row(species, variant)
			sizes.append(
				Vector4(
					maxf(model.x, model.z) * scale.x * float(row[1]), model.y * scale.y, row[0], 0.0
				)
			)
			scales.append(scale)
			lite_scales.append(TreeLines.model_scale(species, variant, INF, true))
			top = maxf(top, model.y * scale.y)
		var leaf := TreeImpostors.leaf_color(species)
		leaves.append(Vector3(leaf.r, leaf.g, leaf.b))
		var height_m := VegetationRanges.species_height_m(species)
		far_open.append(VegetationRanges.vanish_range(height_m, values))
		far_canopy.append(VegetationRanges.impostor_range(height_m, values))
		canopy_end = maxf(canopy_end, far_canopy[far_canopy.size() - 1])
	top *= MAX_SCALE * MAX_HEIGHT
	_material.set_shader_parameter(&"line_top", top)
	_material.set_shader_parameter(&"line_sizes", sizes)
	_material.set_shader_parameter(&"leaf_colors", leaves)
	_values = {
		&"height_origin": shrubs.lattice().origin,
		&"height_step": TerrainLattice.STEP,
		&"height_cells": shrubs.lattice().cells,
		&"water_surface": TerrainSurface.WATER_SURFACE,
		&"band_share": band,
		&"sink": forest.impostor_sink(),
		&"tree_sink": TreeField.sink(&"pine", values),
		&"top": top,
		&"tree_scales": scales,
		&"tree_lite_scales": lite_scales,
		&"far_reach": far_reach,
		&"far_open": far_open,
		&"far_canopy": far_canopy,
		&"tree_sizes": sizes,
	}
	_values.merge(rules.values(), true)
	_values.merge(TownGreenMap.block_values(green), true)
	var town_trees := 0.0
	if town_rules != null:
		_values.merge(town_rules.values(), true)
		town_trees = town_rules.total_bound()
	_far = CompactedScatterLayer.new()
	_far.name_prefix = NODE
	_far.layers |= WaterMirror.seen_layers()
	_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var impostors := {
		"mesh": TreeImpostors.mesh(),
		"material": _material,
		"capacity": impostor_capacity(far_reach, canopy_end, band, town_trees),
		"name": "all",
	}
	_aabb = _bounds(shrubs, top)
	_far.setup(self, SHADER_CELLS, [impostors], block_layout().size, _textures)
	_far.set_active(true)
	if town_rules != null:
		_town_far = _far.add_source(SHADER_CELLS, block_layout().size, _textures)
	_far.add_warm_up(self)
	# In view from the start (the layer bounds its nodes on its first pass): the material's
	# pipelines compile while the battle loads, not on the first frames of play.
	for node in _far.nodes():
		node.custom_aabb = _aabb
	var full := forest.full_trees_field()
	if full != null and full.gpu():
		_source = full.add_source(SHADER_CELLS, block_layout().size, _textures, _pass)
		if town_rules != null:
			full.add_source(SHADER_CELLS, block_layout().size, _textures, _pass_town)
	sync_cap()


## Whether the GPU draws the trees (the impostor pass runs; the full trees with the forest's).
func gpu() -> bool:
	return _far != null and _far.gpu()


## The impostor pass for a camera at `camera` (world) with the frustum `planes` and the sun towards
## `toward_sun` (main thread; RealScaleVegetation's compacted passes).
func update(camera: Vector3, planes: PackedVector4Array, toward_sun: Vector3) -> void:
	if not gpu():
		return
	_far.set_view(planes, toward_sun)
	var reach := float(_values[&"far_reach"]) * (1.0 + float(_values[&"band_share"]))
	var window := CompactedScatterLayer.window_around(
		Vector2(camera.x, camera.z), reach, rules.spacing
	)
	var sources: Array = []
	if _town_far >= 0:
		var cells := _town_window(camera, reach)
		if cells.has_area():
			sources.append([_town_far, cells, town_rules.spacing, block(true, true)])
	_far.dispatch(camera, rules.spacing, window, block(true), _aabb, sources)


## The cells of the town grid within `reach` of `camera` and on the town ground.
func _town_window(camera: Vector3, reach: float) -> Rect2i:
	var step := town_rules.spacing
	var box := Rect2(green.origin, Vector2(green.size) / green.per_unit)
	var first := Vector2i((box.position / step).floor())
	var whole := Rect2i(first, Vector2i((box.end / step).ceil()) - first)
	return whole.intersection(
		CompactedScatterLayer.window_around(Vector2(camera.x, camera.z), reach, step)
	)


## World bounds of the masks' area, the lattice heights under it and the tallest tree.
func _bounds(shrubs: ShrubField, top: float) -> AABB:
	var area := shrubs.masks.area
	var span := shrubs.height_range(area)
	var bottom := span.x - top
	return AABB(
		Vector3(area.position.x - top, bottom, area.position.y - top),
		Vector3(area.size.x + 2.0 * top, span.y + 2.0 * top - bottom, area.size.y + 2.0 * top)
	)


## The hand-over distance of both passes for this frame: the forest's full-tree range (0 without
## the full-tree source: impostors from the camera). Main thread, once a frame after the forest's
## range is set (RealScaleVegetation.set_view), so the full pass and the impostor pass judge every
## tree by the same value and none is drawn twice or dropped while the range moves.
func sync_cap() -> void:
	var full := _forest.full_trees_field() if _forest != null else null
	_cap = full.cap() if _source >= 0 and full != null else 0.0


## The trees stand on the drawn near surface of `cache` (null: on the lattice).
func use_near_heights(cache: NearHeightCache) -> void:
	_use_near = cache != null
	if cache != null:
		cache.bind(_near)


## The forest pass's extra dispatch (ForestFullTrees.add_source): the cells of the full trees'
## reach around the camera, this frame's block.
func _pass(camera: Vector3) -> Array:
	var full := _forest.full_trees_field()
	var reach := full.reach() if full != null else 0.0
	return [
		CompactedScatterLayer.window_around(Vector2(camera.x, camera.z), reach, rules.spacing),
		rules.spacing,
		block()
	]


## As _pass for the town trees; [] away from the towns.
func _pass_town(camera: Vector3) -> Array:
	var full := _forest.full_trees_field()
	var cells := _town_window(camera, full.reach() if full != null else 0.0)
	return [cells, town_rules.spacing, block(false, true)] if cells.has_area() else []


## The compute pass's block for now: the rules, the lattice, the forest's range, band, sinks and
## lite distance, the drawn near window, the damage field.
func block(impostor := false, town := false) -> PackedByteArray:
	var full := _forest.full_trees_field()
	var values := _values.duplicate()
	values[&"use_near"] = _use_near
	values[&"near_origin"] = (
		_near.get_shader_parameter(&"near_origin") if _use_near else Vector2.ZERO
	)
	values[&"near_step"] = float(_near.get_shader_parameter(&"near_step")) if _use_near else 1.0
	values[&"damage_on"] = 0.0
	values[&"full_cap"] = maxf(_cap, 0.0)
	values[&"lite_from"] = full.lite_from if full != null else 1.0e9
	values[&"impostor_pass"] = impostor
	values[&"town_pass"] = town
	if damage != null:
		values.merge(damage.block_values(), true)
	return block_layout().pack(func(name: StringName) -> Variant: return values.get(name))


## Render thread (CompactedScatterLayer): the masks, the parcels and the lattice heights, the drawn
## near heights and the damage field's texture (an RID; null without a field).
func _textures() -> Array:
	var result: Array = []
	for name: StringName in [&"habitat", &"forest_edge", &"parcels", &"heights"]:
		var texture: Texture2D = _map.get_shader_parameter(name)
		result.append(texture if texture != null else _dummy(Image.FORMAT_L8))
	var near: Texture2D = _near.get_shader_parameter(&"near_heights") if _use_near else null
	result.append(near if near != null else _dummy(Image.FORMAT_RF))
	var field := damage.rd_texture() if damage != null else RID()
	result.append(field if field.is_valid() else null)
	var town := green.textures() if green != null else {}
	for name: StringName in TownGreenMap.TEXTURES:
		result.append(town.get(name))
	return result


func _dummy(format: Image.Format) -> ImageTexture:
	var texture := ImageTexture.create_from_image(Image.create(1, 1, false, format))
	_dummy_textures.append(texture)
	return texture


## The impostor list's node (null: no GPU) and its material.
func impostor_node() -> MultiMeshInstance3D:
	return _far.nodes()[0] if _far != null and not _far.nodes().is_empty() else null


func material() -> ShaderMaterial:
	return _material


## Whether the trees near the camera are full trees of the forest's compute pass.
func has_full_trees() -> bool:
	return _source >= 0


## The full trees around `camera` by the GDScript reference of area_tree_cells.glsl: the trees of
## `rect` whose impostor-base distance is inside their own point of the band around `cap` (the
## hand-over), `lite` beyond their point of the lite band, with the list they go to. Pure; tests.
static func full_trees_around(
	tree_rules: AreaTreeRules,
	rect: Rect2,
	camera: Vector3,
	cap: float,
	lite_from: float,
	band: float,
	sink: float
) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for tree in tree_rules.plan_rect(rect):
		var p: Vector3 = tree["position"]
		var phase: float = (tree["custom"] as Color).a
		var judged := Vector3(p.x, p.y - sink, p.z).distance_to(camera)
		if not in_full_band(judged, cap, band, phase):
			continue
		var lite := judged >= lerpf(lite_from * (1.0 - band), lite_from * (1.0 + band), phase)
		var model: int = int(tree["species"]) * TreeMeshes.VARIANTS + int(tree["variant"])
		tree["lite"] = lite
		tree["list"] = MODELS + int(tree["species"]) if lite else model
		result.append(tree)
	return result


## The hand-over (area_tree_cells.glsl): a tree `judged` from the camera (its impostor's base) is a
## full tree below its own point (`phase`) of the band around `cap`, an impostor from it on.
static func in_full_band(judged: float, cap: float, band: float, phase: float) -> bool:
	return judged < lerpf(cap * (1.0 - band), cap * (1.0 + band), phase)


## The impostor pass (area_tree_cells.glsl impostor()): a tree `judged` from the camera (its base)
## is an impostor from its own point (`phase`) of the band around `cap` up to its point of the band
## around `far_end`.
static func in_impostor_band(
	judged: float, cap: float, far_end: float, band: float, phase: float
) -> bool:
	var lod_from := lerpf(cap * (1.0 - band), cap * (1.0 + band), phase)
	var lod_to := lerpf(far_end * (1.0 - band), far_end * (1.0 + band), phase)
	return judged >= lod_from and judged < lod_to


## The damage field's state of `tree` (a cell_tree; DamageStamp INTACT / BURNT / REMOVED): what the
## compute pass's damage_item_at gives it (BurntGround's wreck circles reach the GPU trees through
## the field).
static func damage_state(field: DamageField, tree: Dictionary) -> int:
	var p: Vector3 = tree["position"]
	return field.item_at(Vector2(p.x, p.z), tree["cell"])


## Frees the impostors' warm-up node (the loading screen's warm-up frames are over).
func end_warm_up() -> void:
	if _far != null:
		_far.end_warm_up()


func clear() -> void:
	if _far != null:
		_far.free_all()
	_far = null
	_material = null
	rules = null
	town_rules = null
	_town_far = -1
	_forest = null
	_source = -1
	_cap = -1.0
	_use_near = false
	_values = {}
	_map = ShaderMaterial.new()
	_near = ShaderMaterial.new()
	_dummy_textures.clear()
