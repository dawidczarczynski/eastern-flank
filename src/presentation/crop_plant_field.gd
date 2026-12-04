class_name CropPlantField
extends Node3D
## The GPU-placed standing crops of the real-scale farmland (TASK-217d, ADR 0033; only under the
## `true` VisualScale preset and the HIGH quality): within `crop_range_m` (LookPreset.vegetation(),
## 40 m) of the camera every row of a crop parcel carries 1.5 m row segments (CropStripMesh: a
## vertical strip card, a slanted one and the canopy card) that stand in the rows the terrain
## shader draws, thinned out into them from 25 m. Nothing is planned on the CPU: one `instant`
## GpuVegetationLayer on MapView's camera-centred ChunkManager, a chunk is one node sharing one
## MultiMesh of identity instances (one per 0.6 m cell), and crop_plants.gdshader derives each
## segment from its cell (CropPlantRules is its GDScript reference). Wheat, green cereal, rape and
## maize get the three cards, stubble one short card, ploughed land and meadow none (CropKind).
## The masks, the lattice heights and the drawn near heights are the shrubs' (ShrubField).

const LAYER := &"crop_plants"
## Chunk size in world units: 18 m at the default scale (30 x 30 cells).
const CHUNK := 0.125
const SHADER := preload("res://assets/shaders/crop_plants.gdshader")
## The card atlas' seed.
const ATLAS_SEED := 21704
## The drawn near terrain lies up to ~3 m off the lattice the bounds are built from (metres).
const HEIGHT_SLACK_M := 4.0
## Share of its height a plant sways at most is Wind's; this is the room the bounds keep for it.
const SWAY_M := 0.3
## Half size (world units) of the warm-up node's bounds: bigger than any map.
const WARM_UP_BOUNDS := 10000.0

var rules: CropPlantRules

var _shrubs: ShrubField
var _layer: GpuVegetationLayer
var _multimesh: MultiMesh
var _material: ShaderMaterial
var _values: Dictionary = {}
var _tallest := 0.0


## Prepares the crops over the maps of `shrubs` (a set-up ShrubField: masks, lattice heights, the
## drawn near heights) and the map's `parcels`; `quality` the GraphicsQuality features: without
## "gpu_crops" nothing is built. Returns whether the layer exists.
func setup(shrubs: ShrubField, seed_value: int, parcels: ParcelMap, quality: Dictionary) -> bool:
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
	rules = CropPlantRules.new(shrubs.masks, parcels, seed_value, _values)
	_material = _make_material(shrubs)
	_multimesh = GpuVegetationLayer.identity_multimesh(
		CropStripMesh.build(),
		VegetationHash.max_cells(CHUNK, rules.cell_units) * CropPlantRules.SLOTS
	)
	_multimesh.mesh.surface_set_material(0, _material)
	_tallest = 0.0
	for h in rules.heights_max:
		_tallest = maxf(_tallest, h)
	_tallest *= 1.0 + rules.height_var
	_layer = GpuVegetationLayer.new()
	_layer.id = LAYER
	_layer.chunk_size = CHUNK
	_layer.area = shrubs.masks.area
	_layer.spacing = rules.cell_units
	# The chunk manager builds within build_factor x the reach, centred on the camera: the build
	# ring is larger than the draw range, so a pan never outruns it (GPU_SCATTER_PATTERNS 5).
	_layer.reach_m = rules.range_m
	_layer.parent = self
	_layer.name_prefix = "Crops"
	_layer.layers = MapView.GRASS_LAYER_MASK
	# After the shrubs and the grass when a jump asks for everything at once.
	_layer.priority = -1
	_layer.visibility_end = ring() + CHUNK * 1.5
	_layer.bounds = _bounds
	_layer.multimesh_for = func(_chunk: Vector2i) -> MultiMesh: return _multimesh
	_add_warm_up()
	return true


## One collapsed instance of the plants' mesh and material that is always in view (its bounds
## cover the world; every vertex collapses to a point, nothing is drawn), so the shader's
## pipeline compiles while the battle loads, not when the camera first reaches a field.
func _add_warm_up() -> void:
	var node := MultiMeshInstance3D.new()
	node.name = "CropsWarmUp"
	node.multimesh = GpuVegetationLayer.identity_multimesh(_multimesh.mesh, 1)
	node.custom_aabb = AABB(Vector3.ONE * -WARM_UP_BOUNDS, Vector3.ONE * 2.0 * WARM_UP_BOUNDS)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.layers = MapView.GRASS_LAYER_MASK
	add_child(node)


func _make_material(shrubs: ShrubField) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter(&"card", ImageTexture.create_from_image(CropTexture.atlas(ATLAS_SEED)))
	shrubs.rules.bind(m)
	shrubs.bind_terrain(m)
	var cache := shrubs.near_heights()
	if cache != null:
		cache.bind(m)
	m.set_shader_parameter(&"crop_cell", rules.cell_units)
	m.set_shader_parameter(&"crop_segment_m", rules.segment_m)
	m.set_shader_parameter(&"crop_border_m", rules.border_m)
	m.set_shader_parameter(&"crop_range_m", rules.range_m)
	m.set_shader_parameter(&"crop_reach_m", rules.range_m)
	m.set_shader_parameter(&"crop_fade_from", rules.fade_from)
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
	m.set_shader_parameter(&"parcel_brightness", look["parcel_brightness"])
	m.set_shader_parameter(&"parcel_hue", look["parcel_hue"])
	m.set_shader_parameter(&"harvest_share", look["harvest_share"])
	m.set_shader_parameter(&"crop_saturation", look["saturation"])
	return m


static func _linear(colour: Color) -> Vector3:
	var linear := colour.srgb_to_linear()
	return Vector3(linear.r, linear.g, linear.b)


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


## The draw range in metres (0 when not built).
func ring_m() -> float:
	return rules.range_m if _layer != null else 0.0


## The draw range in world units.
func ring() -> float:
	return MapScale.to_units(ring_m())


func is_built() -> bool:
	return _layer != null


func layer() -> GpuVegetationLayer:
	return _layer


func chunk_layer() -> ChunkLayer:
	return _layer.chunk_layer() if _layer != null else null


func nodes() -> Array[MultiMeshInstance3D]:
	return _layer.nodes() if _layer != null else ([] as Array[MultiMeshInstance3D])


func material() -> ShaderMaterial:
	return _material


## What the shader derives for a chunk, by the GDScript reference: the segments of its cells
## (CropPlantRules.segment). Pure; tests.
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
	for child in get_children():
		remove_child(child)
		child.free()
	_layer = null
	_multimesh = null
	_material = null
	_shrubs = null
	_values = {}
	rules = null
