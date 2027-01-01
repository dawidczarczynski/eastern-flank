class_name CropPlantField
extends Node3D
## The GPU-placed standing crops of the real-scale farmland (TASK-217d, ADR 0033; HIGH quality
## only): within the ring of `crop_range_m`
## (LookPreset.vegetation(), 60 m) of the camera every row of a crop parcel carries 1.5 m row
## segments (CropStripMesh: a vertical strip card, a slanted one and the canopy card) that stand in
## the rows the terrain shader draws. Over the ring's outer band (TASK-249, VegetationRing) every
## plant sinks into the ground and its colour blends into the terrain's (CropPlantRules.
## ground_colour, the terrain's own values: TerrainGround.crop_tables and the ground material), so
## the ring has no visible end; nothing is dropped by a hash. Nothing is planned on the CPU.
##
## With a RenderingDevice the layer is compute-compacted (TASK-249, CompactedScatterLayer,
## GPU_SCATTER_PATTERNS section 3): crop_cells.glsl runs the rules once per cell of the window
## around the camera and appends the segments within the ring that touch the view to one list,
## drawn by crop_compacted.gdshader (the vertex work is the segments in view, not the whole rule per
## vertex of every cell: the 60 m ring costs less than the old 40 m vertex-derived one). Without
## one (headless, Compatibility) it is one `instant` GpuVegetationLayer on MapView's camera-centred
## ChunkManager: a chunk is one node sharing one MultiMesh of identity instances (two per 0.6 m
## cell), and crop_plants.gdshader derives each segment from its cell (CropPlantRules is the
## GDScript reference of both). Wheat, green cereal, rape and maize get the three cards, stubble
## one short card, ploughed land and meadow none (CropKind). The masks, the lattice heights and the
## drawn near heights are the shrubs' (ShrubField).

const LAYER := &"crop_plants"
## Chunk size in world units: 36 m at the default scale (60 x 60 cells), so the 60 m ring (TASK-249)
## fits the instant budget of a jump's first frame (the vertex-derived fallback only).
const CHUNK := 0.25
const SHADER := preload("res://assets/shaders/crop_plants.gdshader")
const SHADER_COMPACTED := preload("res://assets/shaders/crop_compacted.gdshader")
## The compute pass of the compacted crops (TASK-249).
const SHADER_CELLS := "res://assets/shaders/crop_cells.glsl"
## The card atlas' seed.
const ATLAS_SEED := 21704
## The drawn near terrain lies up to ~3 m off the lattice the bounds are built from (metres).
const HEIGHT_SLACK_M := 4.0
## Share of its height a plant sways at most is Wind's; this is the room the bounds keep for it.
const SWAY_M := 0.3
## Half size (world units) of the warm-up node's bounds: bigger than any map.
const WARM_UP_BOUNDS := 10000.0
## Prints the compute pass's capacity and counts now and then (CompactedScatterLayer.verify).
const VERIFY_ENV := "CROP_VERIFY"
## The fields of the compute pass's block (crop_cells.glsl binding 3) after the shrub rules'
## (ShrubField.RULES_FIELDS up to the damage field): the crop materials' parameters by name.
const CROP_FIELDS: Array = [
	[&"crop_cell", "float"],
	[&"crop_segment_m", "float"],
	[&"crop_border_m", "float"],
	[&"crop_ring", "vec4"],
	[&"crop_jitter", "float"],
	[&"crop_height_var", "float"],
	[&"crop_track_m", "float"],
	[&"crop_gauge_m", "float"],
	[&"crop_spacing", "float", 10],
	[&"crop_mesh", "float", 10],
	[&"crop_height_m", "vec2", 10],
	[&"crop_keep", "float", 10],
	[&"crop_tram", "float", 10],
	[&"crop_margin", "float"],
]
## The textures of the compute pass (bindings 4..) by their uniform names, then the damage field
## (crop_cells.glsl declares the shrub rules' bindings; the crops read none of the damage).
const COMPUTE_TEXTURES: Array[StringName] = [
	&"habitat", &"forest_edge", &"parcels", &"heights", &"shore_map", &"near_heights"
]
## The terrain material's parameters the plants' colour blends into (crop_card.gdshaderinc
## ground_*: the plant's parameter <- the terrain's). The satellite layer's keep their names.
const GROUND_PARAMS := {
	&"ground_saturation": &"crop_saturation",
	&"ground_tint": &"crop_tint",
	&"ground_tint_lod": &"crop_tint_lod",
	&"ground_real": &"parcel_real",
	&"ground_parcel_hue": &"parcel_satellite_hue",
	&"satellite_on": &"satellite_on",
	&"satellite_map": &"satellite_map",
	&"satellite_rect": &"satellite_rect",
	&"satellite_edge": &"satellite_edge",
	&"satellite_gain": &"satellite_gain",
	&"satellite_saturation": &"satellite_saturation",
}

static var _compute_block: Std430Block

var rules: CropPlantRules
## The mid band beyond the ring (TASK-251; null when not built: below HIGH, without a GPU).
var far: CropFarBand

var _shrubs: ShrubField
var _layer: GpuVegetationLayer
var _multimesh: MultiMesh
var _material: ShaderMaterial
var _compacted: CompactedScatterLayer
## The compacted layer's draw material (the crop material on crop_compacted.gdshader).
var _compacted_draw: ShaderMaterial
var _values: Dictionary = {}
var _tallest := 0.0


## Prepares the crops over the maps of `shrubs` (a set-up ShrubField: masks, lattice heights, the
## drawn near heights) and the map's `parcels`; `quality` the GraphicsQuality features: without
## "gpu_crops" nothing is built. `ground` is the terrain's material (TerrainGround: the colour the
## plants blend into; null: the look's defaults). Returns whether the layer exists.
func setup(
	shrubs: ShrubField,
	seed_value: int,
	parcels: ParcelMap,
	quality: Dictionary,
	ground: ShaderMaterial = null
) -> bool:
	clear()
	if (
		shrubs == null
		or shrubs.rules == null
		or parcels == null
		or not bool(quality.get("gpu_crops", false))
	):
		return false
	_shrubs = shrubs
	_values = LookPreset.vegetation()
	rules = CropPlantRules.new(shrubs.masks, parcels, seed_value, _values, null, quality)
	_material = _make_material(shrubs, ground)
	var mesh := CropStripMesh.build()
	_tallest = 0.0
	for h in rules.heights_max:
		_tallest = maxf(_tallest, h)
	_tallest *= 1.0 + rules.height_var
	if CompactedScatterLayer.available(SHADER_CELLS):
		_setup_compacted(mesh)
		_add_warm_up(mesh, _compacted_material())
		_setup_far(quality)
		return true
	_multimesh = GpuVegetationLayer.identity_multimesh(
		mesh, VegetationHash.max_cells(CHUNK, rules.cell_units) * CropPlantRules.SLOTS
	)
	_multimesh.mesh.surface_set_material(0, _material)
	_layer = GpuVegetationLayer.new()
	_layer.id = LAYER
	_layer.chunk_size = CHUNK
	_layer.area = shrubs.masks.area
	_layer.spacing = rules.cell_units
	# The chunk manager builds within build_factor x the reach, centred on the camera: the build
	# ring is larger than the draw range, so a pan never outruns it (GPU_SCATTER_PATTERNS 5).
	_layer.reach_m = rules.ring.reach_m()
	_layer.parent = self
	_layer.name_prefix = "Crops"
	_layer.layers = MapView.GRASS_LAYER_MASK
	# After the shrubs and the grass when a jump asks for everything at once.
	_layer.priority = -1
	_layer.visibility_end = ring() + CHUNK * 1.5
	_layer.bounds = _bounds
	_layer.multimesh_for = func(_chunk: Vector2i) -> MultiMesh: return _multimesh
	_add_warm_up(_multimesh.mesh, null)
	return true


## One collapsed instance of the plants' mesh and draw material that is always in view (its
## bounds cover the world; every vertex collapses to a point, nothing is drawn), so the shader's
## pipeline compiles while the battle loads (behind the loading screen), not when the camera first
## reaches a field. `material` overrides the mesh's own (the compacted draw material).
func _add_warm_up(mesh: Mesh, material: Material) -> void:
	add_child(CropStripMesh.warm_up_node(mesh, material, "CropsWarmUp"))


## The mid band (TASK-251): a child next to the ring, on a quality with "gpu_crops_far" only.
func _setup_far(quality: Dictionary) -> void:
	var band := CropFarBand.new()
	band.name = "CropsFar"
	add_child(band)
	if band.setup(self, quality):
		far = band
	else:
		remove_child(band)
		band.free()


func _make_material(shrubs: ShrubField, ground: ShaderMaterial) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SceneGround.shader_of(SHADER)
	m.set_shader_parameter(&"card", ImageTexture.create_from_image(CropTexture.atlas(ATLAS_SEED)))
	shrubs.rules.bind(m)
	shrubs.bind_terrain(m)
	var cache := shrubs.near_heights()
	if cache != null:
		cache.bind(m)
	m.set_shader_parameter(&"crop_cell", rules.cell_units)
	m.set_shader_parameter(&"crop_segment_m", rules.segment_m)
	m.set_shader_parameter(&"crop_border_m", rules.border_m)
	m.set_shader_parameter(&"crop_ring", rules.ring.uniform())
	m.set_shader_parameter(&"crop_jitter", rules.jitter)
	m.set_shader_parameter(&"crop_height_var", rules.height_var)
	m.set_shader_parameter(&"crop_track_m", rules.track_m)
	m.set_shader_parameter(&"crop_gauge_m", rules.gauge_m)
	m.set_shader_parameter(&"crop_lean", float(_values["crop_lean"]))
	m.set_shader_parameter(&"crop_canopy_height", float(_values["crop_canopy_height"]))
	m.set_shader_parameter(&"crop_canopy_width", float(_values["crop_canopy_width"]))
	m.set_shader_parameter(&"crop_spacing", rules.spacings)
	var meshes := PackedFloat32Array()
	var heights := PackedVector2Array()
	for k in CropPlantRules.KINDS:
		meshes.append(float(rules.meshes[k]))
		heights.append(Vector2(rules.heights_min[k], rules.heights_max[k]))
	m.set_shader_parameter(&"crop_mesh", meshes)
	m.set_shader_parameter(&"crop_height_m", heights)
	m.set_shader_parameter(&"crop_keep", rules.keeps)
	m.set_shader_parameter(&"crop_tram", rules.trams)
	var look := LookPreset.fields()
	var head := PackedVector3Array()
	var stem := PackedVector3Array()
	var harvest := PackedVector3Array()
	var style := PackedFloat32Array()
	var catalog := CropCatalog.load_default()
	for k in CropPlantRules.KINDS:
		var entry := catalog.get_kind(FieldParcels.CROPS[k])
		var crop: Dictionary = look["crops"].get(FieldParcels.CROPS[k], look["balk"])
		head.append(_linear(crop["plant"]))
		stem.append(_linear(crop["furrow"]))
		harvest.append(_linear(crop.get("harvest", crop["plant"])))
		style.append(float(entry.plant_texture) if entry != null else 0.0)
	m.set_shader_parameter(&"crop_head", head)
	m.set_shader_parameter(&"crop_stem", stem)
	m.set_shader_parameter(&"crop_harvest", harvest)
	m.set_shader_parameter(&"crop_style", style)
	CropLook.bind_variation(m, catalog)
	FieldStructure.bind(m, catalog)
	m.set_shader_parameter(&"harvest_share", look["harvest_share"])
	m.set_shader_parameter(&"crop_saturation", look["saturation"])
	_bind_ground(m, ground, look)
	return m


## The terrain colour the plants blend into (crop_card.gdshaderinc ground_*): the terrain's crop
## tables, and its tint / saturation / satellite values from `ground` (the terrain's material;
## null or unset: the look's defaults).
static func _bind_ground(m: ShaderMaterial, ground: ShaderMaterial, look: Dictionary) -> void:
	var tables := TerrainGround.crop_tables()
	m.set_shader_parameter(&"ground_plant", tables["plant"])
	m.set_shader_parameter(&"ground_furrow", tables["furrow"])
	m.set_shader_parameter(&"ground_harvest", tables["harvest"])
	m.set_shader_parameter(&"ground_row", tables["rows"])
	m.set_shader_parameter(&"ground_canopy", tables["canopy"])
	m.set_shader_parameter(&"ground_saturation", look["saturation"])
	m.set_shader_parameter(&"ground_tint", look["tint"])
	if ground == null:
		return
	for name: StringName in GROUND_PARAMS:
		var value: Variant = ground.get_shader_parameter(GROUND_PARAMS[name])
		if value != null:
			m.set_shader_parameter(name, value)


static func _linear(colour: Color) -> Vector3:
	var linear := colour.srgb_to_linear()
	return Vector3(linear.r, linear.g, linear.b)


## The compute-compacted crops (TASK-249): one list of segments, sized for every segment of the
## densest crop in the whole ring (its end plus the noise), drawn by crop_compacted.gdshader with
## the crop material's parameters.
func _setup_compacted(mesh: Mesh) -> void:
	var models: Array = [
		{
			"mesh": mesh,
			"material": _compacted_material(),
			"capacity": capacity(),
			"name": "segments",
		}
	]
	_compacted = CompactedScatterLayer.new()
	_compacted.name_prefix = "Crops"
	_compacted.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_compacted.layers = MapView.GRASS_LAYER_MASK
	_compacted.verify = OS.get_environment(VERIFY_ENV) != ""
	_compacted.setup(self, SHADER_CELLS, models, compute_block().size, compute_textures)


func _compacted_material() -> ShaderMaterial:
	if _compacted_draw == null:
		_compacted_draw = _material.duplicate() as ShaderMaterial
		_compacted_draw.shader = SceneGround.shader_of(SHADER_COMPACTED)
	return _compacted_draw


## The most segments the ring can hold (the list's capacity): every cell of the disc of the
## ring's reach (plus a cell) carries the densest crop's segments, a cell's area over a segment's
## (the narrowest row spacing x the segment length), with the list's sigma margin.
func capacity() -> int:
	var spacing := 1000.0
	for k in CropPlantRules.KINDS:
		if rules.meshes[k] != CropKind.PlantMesh.NONE:
			spacing = minf(spacing, rules.spacings[k])
	var cells := CompactedScatterLayer.disk_cells(
		MapScale.to_units(rules.ring.reach_m()) + rules.cell_units, rules.cell_units
	)
	var per_cell := rules.cell_m * rules.cell_m / (spacing * rules.segment_m)
	return CompactedScatterLayer.list_capacity(cells * per_cell, 1.0)


## The block layout of the compute pass: the shrub rules' fields up to the damage field, then
## CROP_FIELDS.
static func compute_block() -> Std430Block:
	if _compute_block == null:
		var fields: Array = []
		for f: Array in ShrubField.RULES_FIELDS:
			fields.append(f)
			if f[0] == &"damage_depth_max":
				break
		fields.append_array(CROP_FIELDS)
		_compute_block = Std430Block.new(fields)
	return _compute_block


## Render thread (CompactedScatterLayer): the rules' textures, then the damage field where its lanes
## count (battle look: crops lie flat where vehicles drove), else a stand-in (the crops read no
## damage: damage_on is 0). The mid band's pass binds the same.
func compute_textures() -> Array:
	var result: Array = []
	for name in COMPUTE_TEXTURES:
		result.append(_material.get_shader_parameter(name) as Texture2D)
	var damage := _shrubs.damage
	var field := damage.rd_texture() if damage != null and damage.lanes else RID()
	result.append(field if field.is_valid() else null)
	return result


## The compute pass's block: the crop material's rules, no damage, the wind's sway as the view
## margin.
func compute_values() -> PackedByteArray:
	var overrides := {
		&"damage_on": 0.0,
		&"crop_margin": Wind.MAX_OFFSET + 0.5 * rules.cell_units,
	}
	var damage := _shrubs.damage
	if damage != null and damage.lanes:
		overrides.merge(damage.block_values(), true)
	return compute_block().pack_material(_material, overrides)


## Whether the crops are compute-compacted (else the chunk layer, or none).
func compacted() -> bool:
	return _compacted != null and _compacted.gpu()


## The compacted layer (tests, debug; null when not built).
func compacted_layer() -> CompactedScatterLayer:
	return _compacted


## Switches the compacted crops on or off (the camera is low enough to see them).
func set_active(on: bool) -> void:
	if _compacted != null:
		_compacted.set_active(on)


## The compute pass for a camera at `camera` (world) with the frustum `planes` and the sun towards
## `toward_sun` (main thread; RealScaleVegetation.set_view): the crop grid's cells within the
## ring's reach.
func update_compacted(camera: Vector3, planes: PackedVector4Array, toward_sun: Vector3) -> void:
	if far != null:
		far.update_compacted(camera, planes, toward_sun)
	if not compacted() or not _compacted.is_active():
		return
	_compacted.set_view(planes, toward_sun)
	var reach := MapScale.to_units(rules.ring.reach_m())
	var centre := Vector2(camera.x, camera.z)
	var window := CompactedScatterLayer.window_around(centre, reach, rules.cell_units)
	var rect := Rect2(centre - Vector2.ONE * reach, Vector2.ONE * reach * 2.0)
	var local := _bounds(rect)
	var bounds := AABB(local.position + Vector3(rect.position.x, 0.0, rect.position.y), local.size)
	_compacted.dispatch(camera, rules.cell_units, window, compute_values(), bounds)


## What the compute pass appends for a cell, by the GDScript reference (crop_cells.glsl without
## the frustum and the drawn near heights: the lattice ground): the segments of the cell within
## the ring of a camera at `camera` (world), each {segment (CropPlantRules.segment), height_factor
## (VegetationRing), blend}. Pure; tests.
func ring_segments(cell: Vector2i, camera: Vector3) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var mpu := MapScale.metres_per_unit
	var lattice := _shrubs.lattice()
	for slot in CropPlantRules.SLOTS:
		var segment := rules.segment(cell, slot)
		if segment.is_empty():
			continue
		var p: Vector2 = segment["position"] / mpu
		var origin := Vector3(p.x, lattice.mesh_height_at(p.x, p.y), p.y)
		var distance_m := origin.distance_to(camera) * mpu
		var k := rules.height_factor(distance_m, segment["position"])
		if distance_m >= rules.ring.reach_m() or k <= 0.0:
			continue
		result.append({"segment": segment, "height_factor": k, "blend": 1.0 - k})
	return result


## The shrubs' maps the plants stand on (the mid band's bounds and reference; null when not built).
func shrubs() -> ShrubField:
	return _shrubs


## Culling bounds of a chunk (node frame: origin at its corner): the lattice heights under it
## (and the drawn near terrain's slack), the tallest plant, a segment's half length and a cell.
func _bounds(rect: Rect2) -> AABB:
	var span := _shrubs.height_range(rect)
	var slack := MapScale.to_units(HEIGHT_SLACK_M)
	var bottom := span.x - slack
	var top := span.y + slack + MapScale.to_units(_tallest + SWAY_M)
	var wide := MapScale.to_units(0.5 * rules.segment_m + rules.cell_m)
	return AABB(
		Vector3(-wide, bottom, -wide),
		Vector3(rect.size.x + 2.0 * wide, top - bottom, rect.size.y + 2.0 * wide)
	)


## The draw range in metres: the ring's end plus its noise (0 when not built).
func ring_m() -> float:
	return rules.ring.reach_m() if is_built() else 0.0


## The draw range in world units.
func ring() -> float:
	return MapScale.to_units(ring_m())


func is_built() -> bool:
	return _layer != null or _compacted != null


func layer() -> GpuVegetationLayer:
	return _layer


## The chunk layer (null when the crops are compute-compacted: no chunks).
func chunk_layer() -> ChunkLayer:
	return _layer.chunk_layer() if _layer != null else null


func nodes() -> Array[MultiMeshInstance3D]:
	if _compacted != null:
		return _compacted.nodes()
	return _layer.nodes() if _layer != null else ([] as Array[MultiMeshInstance3D])


func material() -> ShaderMaterial:
	return _material


## What the shader derives for a chunk, by the GDScript reference: the segments of its cells
## (CropPlantRules.segment). Pure; tests (the vertex-derived layer).
func chunk_segments(chunk: Vector2i) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var cells := _layer.cells(chunk)
	for j in range(cells.position.y, cells.end.y):
		for i in range(cells.position.x, cells.end.x):
			for slot in CropPlantRules.SLOTS:
				var segment := rules.segment(Vector2i(i, j), slot)
				if not segment.is_empty():
					result.append(segment)
	return result


func clear() -> void:
	if far != null:
		far.clear()
		far = null
	for child in get_children():
		remove_child(child)
		child.free()
	if _compacted != null:
		_compacted.free_all()
		_compacted = null
	_layer = null
	_multimesh = null
	_material = null
	_compacted_draw = null
	_shrubs = null
	_values = {}
	rules = null
