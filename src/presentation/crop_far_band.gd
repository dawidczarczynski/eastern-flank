class_name CropFarBand
extends Node3D
## The crops' mid band (TASK-251; HIGH only, under the `true` VisualScale preset, built by
## CropPlantField next to its near ring): beyond the near crops' 60 m ring a standing crop keeps its
## height out to `crop_far_range_m` (LookPreset.vegetation(), 250 m), so a vehicle in a wheat field
## has its tracks hidden at the middle zoom too. One coarse card group per 2 m cell of a standing
## crop (CropFarRules: the near segment's three cards, longer, wider and taller, on the near rows,
## in the near plants' colours) grows in while the near plants sink (the same band, near + band = 1)
## and sinks / blends into the terrain colour at the far end.
##
## A compute window around the camera (CompactedScatterLayer, GPU_SCATTER_PATTERNS section 3):
## crop_far_cells.glsl runs CropFarRules' twin once per cell and appends the cards within the band
## that touch the view to one list, drawn by crop_far.gdshader with the near crops' material
## values (colours, ground blend target, atlas). No chunks and no CPU plan. Without a
## RenderingDevice (headless, Compatibility) nothing is built and nothing is drawn: the near ring
## and the terrain's crop colours carry the field. Casts no shadow (TASK-251 decision: the near
## crops cast none either).

const LAYER := &"crop_far"
const SHADER := preload("res://assets/shaders/crop_far.gdshader")
## The compute pass.
const SHADER_CELLS := "res://assets/shaders/crop_far_cells.glsl"
## The nodes' name prefix (perf_profile.gd hides the band by it).
const PREFIX := "CropsFar"
## Prints the compute pass's capacity and counts now and then (CompactedScatterLayer.verify).
const VERIFY_ENV := "CROP_FAR_VERIFY"
## The band's fields of the compute pass's block (crop_far_cells.glsl binding 3) after the near
## crops' (CropPlantField.compute_block()).
const FAR_FIELDS: Array = [
	[&"crop_far_cell", "float"],
	[&"crop_far", "vec4"],
	[&"crop_far_card", "vec2"],
]

static var _compute_block: Std430Block

var rules: CropFarRules

var _near: CropPlantField
var _material: ShaderMaterial
var _compacted: CompactedScatterLayer
var _tallest := 0.0


## Prepares the band over the built near crops `near` (their rules, material and maps) for the
## GraphicsQuality features `quality`: without "gpu_crops_far", or without a RenderingDevice,
## nothing is built. Returns whether the band exists.
func setup(near: CropPlantField, quality: Dictionary) -> bool:
	clear()
	if (
		near == null
		or near.rules == null
		or near.material() == null
		or not bool(quality.get("gpu_crops_far", false))
		or not CompactedScatterLayer.available(SHADER_CELLS)
	):
		return false
	_near = near
	rules = CropFarRules.new(near.rules, LookPreset.vegetation())
	_material = make_material(near.material(), rules)
	_tallest = 0.0
	for k in CropPlantRules.KINDS:
		if rules.is_standing(k):
			_tallest = maxf(_tallest, near.rules.heights_max[k])
	_tallest *= (1.0 + near.rules.height_var) * rules.height_k
	var mesh := CropStripMesh.build()
	_compacted = CompactedScatterLayer.new()
	_compacted.name_prefix = PREFIX
	_compacted.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_compacted.layers = MapView.GRASS_LAYER_MASK
	_compacted.verify = OS.get_environment(VERIFY_ENV) != ""
	_compacted.setup(
		self,
		SHADER_CELLS,
		[{"mesh": mesh, "material": _material, "capacity": capacity(), "name": "cards"}],
		compute_block().size,
		near.compute_textures
	)
	add_child(CropStripMesh.warm_up_node(mesh, _material, PREFIX + "WarmUp"))
	return true


## The band's draw material: the near crops' `near_material` (colours, atlas, ground blend target,
## rules) on crop_far.gdshader with the band's values of `far_rules`.
static func make_material(near_material: ShaderMaterial, far_rules: CropFarRules) -> ShaderMaterial:
	var m := near_material.duplicate() as ShaderMaterial
	m.shader = SHADER
	m.set_shader_parameter(&"crop_far_cell", far_rules.cell_units)
	m.set_shader_parameter(&"crop_far", far_rules.uniform())
	m.set_shader_parameter(&"crop_far_card", far_rules.card_uniform())
	m.set_shader_parameter(&"card_albedo", far_rules.albedo)
	m.set_shader_parameter(&"root_darkening", far_rules.root_darkening)
	return m


## The most cards the band can hold (the list's capacity).
func capacity() -> int:
	return capacity_of(rules)


## The capacity for `far_rules`: every cell of the disc of the band's reach (plus a cell) carries a
## card (the densest crop: one per cell, times the density), with the list's sigma margin.
static func capacity_of(far_rules: CropFarRules) -> int:
	var cells := CompactedScatterLayer.disk_cells(
		MapScale.to_units(far_rules.far_m()) + far_rules.cell_units, far_rules.cell_units
	)
	return CompactedScatterLayer.list_capacity(cells, far_rules.density)


## The block layout of the compute pass: the near crops' block, then FAR_FIELDS.
static func compute_block() -> Std430Block:
	if _compute_block == null:
		var fields: Array = []
		for f: Array in CropPlantField.compute_block().fields:
			fields.append(f)
		fields.append_array(FAR_FIELDS)
		_compute_block = Std430Block.new(fields)
	return _compute_block


## The compute pass's block: the band material's values (the near rules, the band's), no damage,
## the wind's sway as the view margin.
func compute_values() -> PackedByteArray:
	return compute_values_of(_material, rules)


## compute_values for the band material `material` of `far_rules` (tests without a GPU).
static func compute_values_of(material: ShaderMaterial, far_rules: CropFarRules) -> PackedByteArray:
	var overrides := {
		&"damage_on": 0.0,
		&"crop_margin": Wind.MAX_OFFSET + 0.5 * far_rules.cell_units,
	}
	return compute_block().pack_material(material, overrides)


## Whether the band is built (a RenderingDevice, HIGH).
func is_built() -> bool:
	return _compacted != null and _compacted.gpu()


## The compacted layer (tests, debug; null when not built).
func compacted_layer() -> CompactedScatterLayer:
	return _compacted


## Switches the band on or off (the camera is low enough to see it).
func set_active(on: bool) -> void:
	if _compacted != null:
		_compacted.set_active(on)


func is_active() -> bool:
	return _compacted != null and _compacted.is_active()


## The compute pass for a camera at `camera` (world) with the frustum `planes` and the sun towards
## `toward_sun` (main thread; RealScaleVegetation.set_view): the band grid's cells within its reach.
func update_compacted(camera: Vector3, planes: PackedVector4Array, toward_sun: Vector3) -> void:
	if not is_built() or not _compacted.is_active():
		return
	_compacted.set_view(planes, toward_sun)
	var reach := MapScale.to_units(rules.far_m())
	var centre := Vector2(camera.x, camera.z)
	var window := CompactedScatterLayer.window_around(centre, reach, rules.cell_units)
	var rect := Rect2(centre - Vector2.ONE * reach, Vector2.ONE * reach * 2.0)
	var span := _near.shrubs().height_range(rect)
	var slack := MapScale.to_units(CropPlantField.HEIGHT_SLACK_M)
	span = Vector2(span.x - slack, span.y + slack)
	var top := span.y + MapScale.to_units(_tallest + CropPlantField.SWAY_M)
	var bounds := AABB(
		Vector3(rect.position.x, span.x, rect.position.y),
		Vector3(rect.size.x, top - span.x, rect.size.y)
	)
	_compacted.dispatch(camera, rules.cell_units, window, compute_values(), bounds)


## The band's reach in world units (0 when not built): the camera-height switch.
func ring() -> float:
	return MapScale.to_units(rules.far_m()) if is_built() else 0.0


## What the compute pass appends for a cell, by the GDScript reference (crop_far_cells.glsl without
## the frustum and the drawn near heights: the lattice ground): the cell's card for a camera at
## `camera` (world) with its factors, or {}: {card (CropFarRules.card), height_factor, blend}.
## Pure; tests.
func band_card(cell: Vector2i, camera: Vector3) -> Dictionary:
	return band_card_of(rules, _near.shrubs().lattice(), cell, camera)


## band_card for `far_rules` over the lattice `lattice` (tests without a GPU).
static func band_card_of(
	far_rules: CropFarRules, lattice: TerrainLattice, cell: Vector2i, camera: Vector3
) -> Dictionary:
	var c := far_rules.card(cell)
	if c.is_empty():
		return {}
	var mpu := MapScale.metres_per_unit
	var p: Vector2 = c["position"] / mpu
	var ground := lattice.mesh_height_at(p.x, p.y) if lattice != null else 0.0
	var distance_m := Vector3(p.x, ground, p.y).distance_to(camera) * mpu
	var k := far_rules.height_factor(distance_m, c["position"])
	if distance_m >= far_rules.far_m() or k <= 0.0:
		return {}
	return {"card": c, "height_factor": k, "blend": far_rules.blend(distance_m, c["position"])}


func nodes() -> Array[MultiMeshInstance3D]:
	if _compacted != null:
		return _compacted.nodes()
	return [] as Array[MultiMeshInstance3D]


func material() -> ShaderMaterial:
	return _material


func clear() -> void:
	if _compacted != null:
		_compacted.free_all()
		_compacted = null
	for child in get_children():
		remove_child(child)
		child.free()
	_material = null
	_near = null
	rules = null
