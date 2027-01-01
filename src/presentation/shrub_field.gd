# gdlint: disable=max-public-methods
class_name ShrubField
extends Node3D
## The GPU-placed shrubs of the real-scale countryside (TASK-217a, ADR 0033): forest edges and
## clearings, hedges, field edges and roadsides, river and marsh banks, heath and sparse meadow
## scrub, in four kinds (ShrubRules). Nothing is planned on the CPU: two `instant`
## GpuVegetationLayers on MapView's camera-centred ChunkManager derive every shrub from its grid
## cell in the vertex shader.
##
## - "shrubs_near" (NEAR_CHUNK chunks): the real LOD0 model of the kind's source species
##   (shrub_mesh.gdshader over foliage_body.gdshaderinc), up to `shrub_mesh_range_m`. One node per
##   chunk: identity instances (one per cell) of a mesh with one surface per source species of the
##   chunk's model variant (the juniper's only where the chunk has heath).
## - "shrubs" (IMPOSTOR_CHUNK chunks): impostor quads with the baked atlas of the same model
##   (shrub_impostor.gdshader, TreeImpostors' atlas and lighting) from the mesh range to
##   `shrub_impostor_range_m` (LookPreset.vegetation()), capped by the quality's `shrub_range_m`
##   (GraphicsQuality: LOW 150 m). Nothing beyond: the ground carries the far view.
## Each shrub hands over from mesh to impostor at its own point of the band around the mesh range
## (the forest's `band_share`), so exactly one of the two draws it.
##
## With a RenderingDevice the near shrubs are compute-compacted instead (TASK-236,
## CompactedScatterLayer): shrub_cells.glsl derives the shrubs within the mesh range around the
## camera (shrub_rules.gdshaderinc, the same rules and hand-over) and appends the ones in view to
## the list of their model (source species x variant), drawn by shrub_compacted.gdshader – a shrub
## costs its own model's vertices, not those of every surface of every cell of its chunk (TASK-224:
## ~350–760 vertices a cell, most collapsed). The "shrubs_near" chunk layer is then not used.

const NEAR_LAYER := &"shrubs_near"
const IMPOSTOR_LAYER := &"shrubs"
const NEAR_CHUNK := 0.25
const IMPOSTOR_CHUNK := 2.0
const SHADER_MESH := preload("res://assets/shaders/shrub_mesh.gdshader")
const SHADER_IMPOSTOR := preload("res://assets/shaders/shrub_impostor.gdshader")
const DEFAULT_RANGE_M := 600.0
const SHADER_CELLS := "res://assets/shaders/shrub_cells.glsl"
const SHADER_COMPACTED := preload("res://assets/shaders/shrub_compacted.gdshader")
const SHADER_IMPOSTOR_COMPACTED := preload("res://assets/shaders/shrub_impostor_compacted.gdshader")
## The share of the cells of the impostor range the compacted impostor list has slots for: that of
## the densest habitat that covers whole areas (riparian carr, HABITAT_CHANCE 0.3). Hedges (0.78)
## and the battle look's forest edge (0.14 x `shrub_edge_k`) are denser, but only narrow strips of
## the disk.
const IMPOSTOR_SHARE := 0.3
## The fields of the compute pass's own block (shrub_cells.glsl binding 3): the uniforms of
## shrub_rules.gdshaderinc / near_height.gdshaderinc by name, then the near layer's.
const RULES_FIELDS: Array = [
	[&"shrub_seed", "uint"],
	[&"spacing", "float"],
	[&"noise_wavelength", "float"],
	[&"parcel_strip", "float"],
	[&"near_chunk", "float"],
	[&"min_ground", "float"],
	[&"metres_per_unit", "float"],
	[&"cover_chance", "vec2"],
	[&"habitat_chance", "float", 11],
	[&"kind_shares", "vec4", 11],
	[&"tree_shares", "vec2", 11],
	[&"kind_heights", "vec2", 6],
	[&"kind_width_share", "float", 6],
	[&"kind_colors", "vec3", 6],
	[&"mask_area", "vec4"],
	[&"mask_per_unit", "float"],
	[&"use_parcels", "bool"],
	[&"parcel_origin_m", "vec2"],
	[&"parcel_metres_per_pixel", "float"],
	[&"height_origin", "vec2"],
	[&"height_step", "float"],
	[&"height_cells", "ivec2"],
	[&"water_surface", "float"],
	[&"shore_on", "bool"],
	[&"shore_rect", "vec4"],
	[&"shore_texel", "float"],
	[&"shore_y_per_m", "float"],
	[&"use_near", "bool"],
	[&"near_origin", "vec2"],
	[&"near_step", "float"],
	[&"damage_on", "float"],
	[&"damage_rect", "vec4"],
	[&"damage_depth_max", "float"],
	[&"kind_source", "int", 6],
	[&"model_sizes", "vec2", 12],
	[&"mesh_reach", "float"],
	[&"hand_over_share", "float"],
	[&"sink", "float"],
	[&"impostor_pass", "bool"],
	[&"impostor_reach", "float"],
	[&"source_sizes", "vec4", 12],
	[&"speck_min_angle", "float"],
	[&"town_on", "bool"],
	[&"town_origin", "vec2"],
	[&"town_per_unit", "float"],
	[&"town_habitat_by_zone", "int", 27],
	[&"town_habitat_by_place", "int", 7],
	[&"town_open_by_zone", "int", 9],
	[&"town_field_edge", "float"],
	[&"town_scrub_chance", "float", 6],
	[&"town_lawn_scrub", "float"],
	[&"town_scrub_kinds", "vec3", 6],
	[&"town_thuja_height", "vec2"],
]
## The textures of the compute pass (bindings 4..), by their uniform names; then the damage field
## (binding 10, DamageField.rd_texture).
const RULES_TEXTURES: Array[StringName] = [
	&"habitat", &"forest_edge", &"parcels", &"heights", &"shore_map", &"near_heights"
]
## Shrub verify switch (with tools/screenshot.sh --windows): what the compute pass does.
const VERIFY_ENV := "SHRUB_VERIFY"
## The verify size report lists at most VERIFY_DETAILS shrubs whose drawn height or width differs
## from the reference by more than VERIFY_TOLERANCE_M.
const VERIFY_TOLERANCE_M := 0.01
const VERIFY_DETAILS := 5

static var _rules_block: Std430Block

var rules: ShrubRules
var masks: VegetationMasks
## The lake shores (ShoreField) the next setup() gives the masks (set by RealScaleVegetation).
var shore_input: ShoreField
## The town ground (TASK-274e), set before `setup`: keep-off in the masks setup() makes itself.
var town_input: TownGroundMap
## The town green (TASK-274c), set before `setup` (null: none): read by the compute passes only.
var green: TownGreenMap
## Further hedge lines (world units) the next setup() paints when it makes the masks itself: the
## tree lines (TASK-253b; set by RealScaleVegetation).
var hedge_input: Array[PackedVector2Array] = []
## The damage field the compute passes read (RealScaleVegetation.set_damage; null: none).
var damage: DamageField

var _values: Dictionary = {}
var _near: GpuVegetationLayer
var _far: GpuVegetationLayer
var _mesh_reach := 0.0
var _impostor_reach := 0.0
var _range_m := 0.0
var _sink := 0.0
var _band := 0.08
## Source index -> mesh material; impostor material.
var _mesh_materials: Array[ShaderMaterial] = []
var _impostor_material: ShaderMaterial
## "<variant>:<juniper>:<riparian trees>" -> shared identity MultiMesh of the source meshes.
var _near_multimeshes: Dictionary = {}
var _impostor_multimesh: MultiMesh
var _heights := PackedFloat32Array()
var _height_origin := Vector2.ZERO
var _height_size := Vector2i.ZERO
var _height_texture: ImageTexture
var _lattice: TerrainLattice
## The drawn near heights (null: the shrubs stand on the lattice everywhere).
var _near_heights: NearHeightCache
## The compute-compacted near shrubs (null: none, the "shrubs_near" chunk layer draws them).
var _compacted: CompactedScatterLayer
## The compute-compacted impostors (null: the "shrubs" chunk layer draws them).
var _compacted_far: CompactedScatterLayer
## Per source x variant the model's crown width and height at scale 1.
var _model_sizes := PackedVector2Array()


## Prepares the shrubs of a map over `area`: `lattice` the drawn terrain lattice (heights of the
## shrubs, as the forest impostors), `fill` the forest's ForestFill (its stand mask gives the forest
## edges; null: no forest), `land_cover` (heath, marsh, built-up land), `parcels` (crop interiors,
## balks, hedges), `quality` the GraphicsQuality features (its `shrub_range_m`).
func setup(
	grid: HexGrid,
	lattice: TerrainLattice,
	seed_value: int,
	area: Rect2,
	parcels: ParcelMap,
	land_cover: LandCover,
	fill: ForestFill,
	quality: Dictionary,
	ready_masks: VegetationMasks = null,
	water: WaterNetwork = null
) -> void:
	clear()
	masks = ready_masks
	if masks == null:
		masks = VegetationMasks.from_map(
			grid, area, fill, land_cover, parcels, water, shore_input, hedge_input, town_input
		)
	elif shore_input != null:
		masks.shore = shore_input
	setup_with(masks, lattice, seed_value, parcels, quality)


## As setup() with ready masks (tests: synthetic maps).
func setup_with(
	vegetation_masks: VegetationMasks,
	lattice: TerrainLattice,
	seed_value: int,
	parcels: ParcelMap,
	quality: Dictionary
) -> void:
	clear()
	masks = vegetation_masks
	_values = LookPreset.vegetation()
	rules = ShrubRules.new(masks, lattice.mesh_height_at, seed_value, parcels, _values, NEAR_CHUNK)
	rules.green = green
	if green != null:
		green.textures()  # made on this thread, read on the render thread
	_band = float(_values["band_share"])
	_range_m = minf(
		float(_values["shrub_impostor_range_m"]),
		float(quality.get("shrub_range_m", DEFAULT_RANGE_M))
	)
	_mesh_reach = MapScale.to_units(float(_values["shrub_mesh_range_m"]))
	_impostor_reach = MapScale.to_units(_range_m)
	_sink = MapScale.to_units(float(_values["shrub_sink_m"]))
	var heights := ForestFill.height_image(lattice)
	_heights = heights.get_data().to_float32_array()
	_height_origin = lattice.origin
	_height_size = heights.get_size()
	_lattice = lattice
	_height_texture = ImageTexture.create_from_image(heights)
	_setup_materials(lattice, _height_texture)
	if CompactedScatterLayer.available(SHADER_CELLS):
		_setup_compacted()
	_near = _layer(NEAR_LAYER, NEAR_CHUNK, masks.area, float(_values["shrub_mesh_range_m"]))
	_near.name_prefix = "ShrubsNear"
	_near.multimesh_for = _near_multimesh
	_near.visibility_end = _mesh_reach * (1.0 + _band) + NEAR_CHUNK * 1.5
	_near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_far = _layer(IMPOSTOR_LAYER, IMPOSTOR_CHUNK, masks.area, _range_m)
	_far.name_prefix = "ShrubImpostors"
	_far.material = _impostor_material
	_far.multimesh_for = func(_chunk: Vector2i) -> MultiMesh: return _impostor_multimesh
	_far.visibility_end = _impostor_reach * (1.0 + _band) + IMPOSTOR_CHUNK * 1.5
	_impostor_multimesh = GpuVegetationLayer.bare_multimesh(
		TreeImpostors.mesh(), VegetationHash.max_cells(IMPOSTOR_CHUNK, rules.spacing)
	)


func _layer(id: StringName, size: float, area: Rect2, reach_m: float) -> GpuVegetationLayer:
	var layer := GpuVegetationLayer.new()
	layer.id = id
	layer.chunk_size = size
	layer.area = area
	layer.spacing = rules.spacing
	layer.reach_m = reach_m
	layer.parent = self
	layer.bounds = _bounds
	return layer


func _setup_materials(lattice: TerrainLattice, heights: ImageTexture) -> void:
	TreeField.prime_sizes()
	var kind_source := PackedInt32Array(ShrubRules.KIND_SOURCE)
	_mesh_materials.clear()
	_model_sizes.clear()
	for n in ShrubRules.SOURCES.size():
		var species := ShrubRules.SOURCES[n]
		var m := TreeField.new_material(species)
		m.shader = SHADER_MESH
		_bind_common(m, lattice, heights, kind_source)
		m.set_shader_parameter(&"placed_source", n)
		var sizes := PackedVector2Array()
		for variant in TreeMeshes.VARIANTS:
			var model := TreeField.model_size(species, variant)
			sizes.append(Vector2(maxf(model.x, model.z), model.y))
		_model_sizes.append_array(sizes)
		m.set_shader_parameter(&"placed_sizes", sizes)
		m.set_shader_parameter(&"hand_over_share", _band)
		_mesh_materials.append(m)
	_impostor_material = TreeImpostors.material(_band, SHADER_IMPOSTOR)
	_bind_common(_impostor_material, lattice, heights, kind_source)
	SpeckLook.bind(_impostor_material)
	var source_sizes := PackedVector4Array()
	var leaves := PackedVector3Array()
	for species in ShrubRules.SOURCES:
		for variant in TreeMeshes.VARIANTS:
			var model := TreeField.model_size(species, variant)
			var row := TreeImpostors.row(species, variant)
			source_sizes.append(
				Vector4(maxf(model.x, model.z), model.y, float(row[0]), float(row[1]))
			)
		var leaf := TreeImpostors.leaf_color(species)
		leaves.append(Vector3(leaf.r, leaf.g, leaf.b))
	_impostor_material.set_shader_parameter(&"source_sizes", source_sizes)
	_impostor_material.set_shader_parameter(&"source_leaf", leaves)
	_impostor_material.set_shader_parameter(&"impostor_reach", _impostor_reach)


## Binds the lattice heights (the drawn terrain lattice, as the shrubs read it) to a material that
## includes shrub_rules.gdshaderinc (the GPU grass, TASK-217b): heights, height_origin,
## height_step, height_cells, water_surface.
func bind_terrain(m: ShaderMaterial) -> void:
	m.set_shader_parameter(&"heights", _height_texture)
	m.set_shader_parameter(&"height_origin", _lattice.origin)
	m.set_shader_parameter(&"height_step", TerrainLattice.STEP)
	m.set_shader_parameter(&"height_cells", _lattice.cells)
	m.set_shader_parameter(&"water_surface", TerrainSurface.WATER_SURFACE)


## The drawn terrain lattice of the last setup (null before).
func lattice() -> TerrainLattice:
	return _lattice


## Lowest (x) and highest (y) lattice height over `rect`.
func height_range(rect: Rect2) -> Vector2:
	return GpuVegetationLayer.height_span(
		_heights,
		_height_origin,
		_height_size,
		TerrainLattice.STEP,
		rect,
		TerrainSurface.WATER_SURFACE
	)


func _bind_common(
	m: ShaderMaterial, lattice: TerrainLattice, heights: ImageTexture, kind_source: PackedInt32Array
) -> void:
	rules.bind(m)
	m.set_shader_parameter(&"heights", heights)
	m.set_shader_parameter(&"height_origin", lattice.origin)
	m.set_shader_parameter(&"height_step", TerrainLattice.STEP)
	m.set_shader_parameter(&"height_cells", lattice.cells)
	m.set_shader_parameter(&"water_surface", TerrainSurface.WATER_SURFACE)
	m.set_shader_parameter(&"kind_source", kind_source)
	m.set_shader_parameter(&"mesh_reach", _mesh_reach)
	m.set_shader_parameter(&"sink", _sink)


## The shared MultiMesh of a near chunk: its model variant, with the juniper's surface only where
## the chunk has heath and the alder model's only where it has riparian belt.
func _near_multimesh(chunk: Vector2i) -> MultiMesh:
	var variant := rules.chunk_variant(chunk)
	var rect := _near.chunk_rect(chunk).grow(rules.spacing)
	var juniper := masks.has_code(rect, VegetationMasks.Habitat.HEATH)
	var trees := false
	for code in [
		VegetationMasks.Habitat.RIPARIAN_OUTER,
		VegetationMasks.Habitat.RIPARIAN_MID,
		VegetationMasks.Habitat.RIPARIAN_NEAR
	]:
		trees = trees or masks.has_code(rect, code)
	if masks.shore != null and not trees:
		var mpu := MapScale.metres_per_unit
		trees = masks.shore.has_carr_ground(Rect2(rect.position * mpu, rect.size * mpu))
	var key := "%d:%s:%s" % [variant, juniper, trees]
	if not _near_multimeshes.has(key):
		var mesh := ArrayMesh.new()
		for n in ShrubRules.SOURCES.size():
			if n == ShrubRules.KIND_SOURCE[ShrubRules.Kind.JUNIPER] and not juniper:
				continue
			if n == ShrubRules.KIND_SOURCE[ShrubRules.Kind.ALDER] and not trees:
				continue
			var source := TreeMeshes.lod0(ShrubRules.SOURCES[n], variant)
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, source.surface_get_arrays(0))
			mesh.surface_set_material(mesh.get_surface_count() - 1, _mesh_materials[n])
		_near_multimeshes[key] = GpuVegetationLayer.identity_multimesh(
			mesh, VegetationHash.max_cells(NEAR_CHUNK, rules.spacing)
		)
	return _near_multimeshes[key]


## Culling bounds of a chunk (node frame: origin at its corner): the lattice heights under it,
## the tallest shrub and the widest crown (a quad turns with the camera).
func _bounds(rect: Rect2) -> AABB:
	var span := GpuVegetationLayer.height_span(
		_heights,
		_height_origin,
		_height_size,
		TerrainLattice.STEP,
		rect,
		TerrainSurface.WATER_SURFACE
	)
	var tallest := MapScale.to_units(ShrubRules.KIND_HEIGHT_M[ShrubRules.Kind.ALDER].y)
	var margin := tallest * 0.6
	var bottom := span.x - _sink - TreeImpostors.BELOW_BASE * tallest - margin * 0.1
	var top := span.y + tallest * TreeImpostors.VERTICAL_SPAN
	return AABB(
		Vector3(-margin, bottom, -margin),
		Vector3(rect.size.x + 2.0 * margin, top - bottom, rect.size.y + 2.0 * margin)
	)


## The compute-compacted shrubs (TASK-236): the near meshes, one list per source species x
## variant, sized for every cell within the mesh range's band holding that model, drawn with the
## mesh material's parameters under shrub_compacted.gdshader; the impostors, one list of quads
## (shrub_impostor_compacted.gdshader) sized for IMPOSTOR_SHARE of the cells of the impostor
## range's band.
func _setup_compacted() -> void:
	var models: Array = []
	var capacity := compacted_capacity(_mesh_reach, _band, rules.spacing)
	for n in ShrubRules.SOURCES.size():
		var material := _mesh_materials[n].duplicate() as ShaderMaterial
		material.shader = SHADER_COMPACTED
		material.set_shader_parameter(&"lod_in", TreeField.NO_LOD_IN)
		material.set_shader_parameter(&"lod_out", TreeField.NO_LOD_OUT)
		for variant in TreeMeshes.VARIANTS:
			(
				models
				. append(
					{
						"mesh": TreeMeshes.lod0(ShrubRules.SOURCES[n], variant),
						"material": material,
						"capacity": capacity,
						"name": "%s_%d" % [ShrubRules.SOURCES[n], variant],
					}
				)
			)
	var verify := OS.get_environment(VERIFY_ENV) != ""
	_compacted = CompactedScatterLayer.new()
	_compacted.name_prefix = "ShrubsNear"
	_compacted.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_compacted.verify = verify
	if verify:
		_compacted.inspect = _verify_sizes
	_compacted.setup(self, SHADER_CELLS, models, rules_block().size, _compacted_textures)
	var impostor_material := _impostor_material.duplicate() as ShaderMaterial
	impostor_material.shader = SHADER_IMPOSTOR_COMPACTED
	var impostor := {
		"mesh": TreeImpostors.mesh(),
		"material": impostor_material,
		"capacity": impostor_capacity(_impostor_reach, _band, rules.spacing),
		"name": "all",
	}
	_compacted_far = CompactedScatterLayer.new()
	_compacted_far.name_prefix = "ShrubImpostors"
	_compacted_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_compacted_far.verify = verify
	_compacted_far.setup(self, SHADER_CELLS, [impostor], rules_block().size, _compacted_textures)
	# TASK-240b: every list's pipelines (colour, depth, the near lists' shadow) compile behind the
	# loading screen, not at the first look at a shrub field (they were the `mid` / `town` views'
	# 6 DRAW compiles); end_warm_up frees the nodes (RealScaleVegetation.end_warm_up).
	_compacted.add_warm_up(self)
	_compacted_far.add_warm_up(self)


## SHRUB_VERIFY, render thread: the drawn near shrubs' heights and widths (metres) per kind, read
## back from the compacted lists (TASK-246), against ShrubRules.cell_shrub for the same cells.
func _verify_sizes(lists: Array) -> void:
	print(verify_sizes_report(lists, _model_sizes, rules))


## The report of _verify_sizes: per kind the count, the height range and quartiles, the width over
## height range, and the largest height / width difference from the reference.
static func verify_sizes_report(
	lists: Array, sizes: PackedVector2Array, rules: ShrubRules
) -> String:
	var heights := {}
	var forms := {}
	var worst := {}
	var unmatched := 0
	var details := PackedStringArray()
	for list in lists.size():
		var bytes: PackedByteArray = lists[list]
		var size := sizes[list] if list < sizes.size() else Vector2.ONE
		for at in range(0, bytes.size(), CompactedScatterLayer.INSTANCE_BYTES):
			var f := bytes.slice(at, at + CompactedScatterLayer.INSTANCE_BYTES).to_float32_array()
			# Rows: (m00, m10, m20, x), (m01, m11, m21, y), (m02, m12, m22, z); columns are axes.
			var sx := Vector3(f[0], f[4], f[8]).length()
			var sy := Vector3(f[1], f[5], f[9]).length()
			var kind := int(round(f[14]))
			var height_m := sy * size.y * MapScale.metres_per_unit
			var width_m := sx * size.x * MapScale.metres_per_unit
			if not heights.has(kind):
				heights[kind] = []
				forms[kind] = []
				worst[kind] = 0.0
			heights[kind].append(height_m)
			forms[kind].append(width_m / maxf(height_m, 1.0e-6))
			var cell := Vector2i(floori(f[3] / rules.spacing), floori(f[11] / rules.spacing))
			var ref := rules.cell_shrub(cell)
			if ref.is_empty() or int(ref["kind"]) != kind:
				unmatched += 1
				continue
			var diff := maxf(
				absf(height_m - float(ref["height_m"])), absf(width_m - float(ref["width_m"]))
			)
			worst[kind] = maxf(worst[kind], diff)
			if diff > VERIFY_TOLERANCE_M and details.size() < VERIFY_DETAILS:
				details.append(
					(
						"  diff: cell %s list %d gpu %.3f x %.3f m, ref %.3f x %.3f m"
						% [cell, list, height_m, width_m, ref["height_m"], ref["width_m"]]
					)
				)
	var lines := PackedStringArray(["ShrubsNear sizes (GPU readback vs ShrubRules):"])
	for kind: int in heights:
		var h: Array = heights[kind]
		var w: Array = forms[kind]
		h.sort()
		w.sort()
		var n := h.size()
		(
			lines
			. append(
				(
					(
						"  kind %d: %d, height %.2f / %.2f / %.2f / %.2f / %.2f m, width/height %.2f-%.2f,"
						+ " max diff %.4f m"
					)
					% [
						kind,
						n,
						h[0],
						h[n / 4],
						h[n / 2],
						h[3 * n / 4],
						h[n - 1],
						w[0],
						w[n - 1],
						worst[kind]
					]
				)
			)
		)
	lines.append("  %d drawn shrubs without a matching reference cell" % unmatched)
	lines.append_array(details)
	return "\n".join(lines)


## The capacity of a compacted near list: every cell within the mesh range's band (`reach`, `band`
## share, cells `spacing` apart) holding that one model (a variant is one per near chunk, so a list
## may get all of them), plus margin.
static func compacted_capacity(reach: float, band: float, spacing: float) -> int:
	var radius := reach * (1.0 + band) + spacing
	return CompactedScatterLayer.list_capacity(
		CompactedScatterLayer.disk_cells(radius, spacing), 1.0
	)


## The capacity of the compacted impostor list: IMPOSTOR_SHARE of the cells within the impostor
## range's band (`reach`, `band`, `spacing` as compacted_capacity), plus margin.
static func impostor_capacity(reach: float, band: float, spacing: float) -> int:
	var radius := reach * (1.0 + band) + spacing
	return CompactedScatterLayer.list_capacity(
		CompactedScatterLayer.disk_cells(radius, spacing), IMPOSTOR_SHARE
	)


## The block layout of the compute pass (RULES_FIELDS).
static func rules_block() -> Std430Block:
	if _rules_block == null:
		_rules_block = Std430Block.new(RULES_FIELDS)
	return _rules_block


## Render thread (CompactedScatterLayer): the rules' textures and the damage field's texture
## (an RID; null without a field: a stand-in the pass does not read, damage_on is 0).
func _compacted_textures() -> Array:
	var result: Array = []
	var source := _mesh_materials[0]
	for name in RULES_TEXTURES:
		result.append(source.get_shader_parameter(name) as Texture2D)
	var field := damage.rd_texture() if damage != null else RID()
	result.append(field if field.is_valid() else null)
	var town := green.textures() if green != null else {}
	for name: StringName in TownGreenMap.TEXTURES:
		result.append(town.get(name))
	return result


## The compute pass's block for now: the mesh materials' rules, the drawn near window, the damage
## field; `impostors` for the impostor pass.
func compacted_block(impostors := false) -> PackedByteArray:
	var overrides := {
		&"model_sizes": _model_sizes,
		&"impostor_pass": impostors,
		&"impostor_reach": _impostor_reach,
		&"source_sizes": _impostor_material.get_shader_parameter(&"source_sizes"),
		&"speck_min_angle": _impostor_material.get_shader_parameter(&"speck_min_angle"),
		&"damage_on": 0.0,
	}
	overrides.merge(rules.town_values())
	if damage != null:
		overrides.merge(damage.block_values(), true)
	return rules_block().pack_material(_mesh_materials[0], overrides)


## Whether the shrubs are compute-compacted (else the "shrubs_near" and "shrubs" chunk layers).
func compacted() -> bool:
	return _compacted != null and _compacted.gpu()


## The compacted layers (near meshes, impostors; tests, debug).
func compacted_layers() -> Array[CompactedScatterLayer]:
	return [_compacted, _compacted_far]


## Switches the compacted near shrubs (`near`) and impostors (`far`) on or off (the camera is low
## enough to see them).
func set_compacted_active(near: bool, far: bool) -> void:
	if _compacted != null:
		_compacted.set_active(near)
		_compacted_far.set_active(far)


## The compute passes of the compacted shrubs for a camera at `camera` (world) with the frustum
## `planes` and the sun towards `toward_sun` (main thread; RealScaleVegetation.set_view).
func update_compacted(camera: Vector3, planes: PackedVector4Array, toward_sun: Vector3) -> void:
	if not compacted():
		return
	var centre := Vector2(camera.x, camera.z)
	var passes := [[_compacted, _mesh_reach, false], [_compacted_far, _impostor_reach, true]]
	for entry: Array in passes:
		var layer: CompactedScatterLayer = entry[0]
		if not layer.is_active():
			continue
		layer.set_view(planes, toward_sun)
		var reach := float(entry[1]) * (1.0 + _band)
		var window := CompactedScatterLayer.window_around(centre, reach, rules.spacing)
		var rect := Rect2(centre - Vector2.ONE * reach, Vector2.ONE * reach * 2.0)
		var local := _bounds(rect)
		var bounds := AABB(
			local.position + Vector3(rect.position.x, 0.0, rect.position.y), local.size
		)
		layer.dispatch(camera, rules.spacing, window, compacted_block(entry[2]), bounds)


func near_layer() -> ChunkLayer:
	return _near.chunk_layer()


func impostor_layer() -> ChunkLayer:
	return _far.chunk_layer()


## The mesh / impostor hand-over (x) and the impostor end (y), metres.
func ranges_m() -> Vector2:
	return Vector2(float(_values.get("shrub_mesh_range_m", 0.0)), _range_m)


func near_nodes() -> Array[MultiMeshInstance3D]:
	if compacted():
		return _compacted.nodes()
	return _near.nodes() if _near != null else ([] as Array[MultiMeshInstance3D])


func impostor_nodes() -> Array[MultiMeshInstance3D]:
	if compacted():
		return _compacted_far.nodes()
	return _far.nodes() if _far != null else ([] as Array[MultiMeshInstance3D])


## The GpuVegetationLayers (near, far).
func layers() -> Array[GpuVegetationLayer]:
	return [_near, _far]


## What the shaders draw for a chunk of `layer`, by the GDScript reference: the shrubs of its
## cells (ShrubRules.cell_shrub). Pure; tests.
func chunk_shrubs(layer: GpuVegetationLayer, chunk: Vector2i) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var cells := layer.cells(chunk)
	for j in range(cells.position.y, cells.end.y):
		for i in range(cells.position.x, cells.end.x):
			var shrub := rules.cell_shrub(Vector2i(i, j))
			if not shrub.is_empty():
				result.append(shrub)
	return result


## Frees the compacted lists' warm-up nodes (the loading screen's warm-up frames are over).
func end_warm_up() -> void:
	if _compacted != null:
		_compacted.end_warm_up()
	if _compacted_far != null:
		_compacted_far.end_warm_up()


func clear() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	if _near != null:
		_near = null
	_far = null
	rules = null
	_near_multimeshes.clear()
	if _compacted != null:
		_compacted.free_all()
		_compacted_far.free_all()
	_compacted = null
	_compacted_far = null
	_impostor_multimesh = null
	_impostor_material = null
	_mesh_materials.clear()
	_near_heights = null
	_height_texture = null
	_lattice = null


## Shrubs near the camera target stand on the drawn near terrain (TASK-217a): `cache` follows
## TerrainNear's chunks; update_near() keeps its window on the target.
func use_near_heights(cache: NearHeightCache) -> void:
	_near_heights = cache
	if cache == null:
		return
	for m in _mesh_materials:
		cache.bind(m)
	if _impostor_material != null:
		cache.bind(_impostor_material)


## Main thread, once a frame: the near height window follows the camera target.
func update_near(target: Vector2) -> void:
	if _near_heights != null:
		_near_heights.update(target)


func near_heights() -> NearHeightCache:
	return _near_heights
