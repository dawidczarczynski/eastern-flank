extends TestCase
## CropFarBand, the crops' mid band (TASK-251): the compute pass's block, shader and compile, the
## band material and packed values, the capacity of the full 250 m disc, the reference of what the
## pass appends, HIGH only and nothing without a GPU (no chunk layer, no CPU plan), and the
## terrain's canopy tone under the band. Over the crop field fixture's real-scale view (all fields).

const CropFieldTest := preload("res://tests/unit/test_crop_plant_field.gd")

static var _view: MapView
static var _target := Vector2.ZERO


func before_all() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	_view = MapView.new()
	_view._ready()
	_view.quality = GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	_view.build(CropFieldTest._fields_grid())
	var c := _view.center()
	_target = Vector2(c.x + 0.3, c.z + 0.2)
	var ground := _view.vegetation_ground_height(_target.x, _target.y)
	_view.set_camera_position(Vector3(_target.x, ground + 0.003, _target.y))
	_view.finish_chunks(_target)
	VisualScale.reset()


func after_all() -> void:
	_view.free()
	_view = null
	VisualScale.reset()
	MapScale.reset()


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


## TASK-251, the mid band: the compute pass carries the declaration of its block as generated from
## the data (the near crops' block, then the band's), binds the near crops' textures and compiles;
## the draw shader parses with the band's uniforms.
func test_the_band_compute_pass_declares_its_block_and_compiles() -> void:
	var text := FileAccess.get_file_as_string(CropFarBand.SHADER_CELLS)
	var block := CropFarBand.compute_block()
	assert_true(text.contains(block.glsl("CropFarRules", 3)), "block text")
	assert_true(block.has(&"crop_ring") and block.has(&"crop_far") and block.has(&"crop_far_card"))
	for n in CropPlantField.COMPUTE_TEXTURES.size():
		var binding := CompactedScatterLayer.TEXTURE_BINDING + n
		var line := (
			"layout(set = 0, binding = %d) uniform sampler2D %s;"
			% [binding, CropPlantField.COMPUTE_TEXTURES[n]]
		)
		assert_true(text.contains(line), line)
	assert_true(text.contains('#include "res://assets/shaders/crop_far_rules.gdshaderinc"'))
	var file := load(CropFarBand.SHADER_CELLS) as RDShaderFile
	assert_true(file != null, "imported")
	if file != null:
		assert_eq(file.get_spirv().compile_error_compute, "", "compiles")
	var names: Array[String] = []
	for u: Dictionary in CropFarBand.SHADER.get_shader_uniform_list():
		names.append(u["name"])
	for name: String in ["crop_far", "crop_far_card", "crop_far_cell", "crop_ring", "card"]:
		assert_true(names.has(name), "draw shader uniform %s" % name)


## TASK-251: the band's material carries the near crops' values and its own; the packed block holds
## them for the compute pass.
func test_the_band_material_and_block_carry_the_band_values() -> void:
	var crops := _view.vegetation().crops
	var far_rules := CropFarRules.new(crops.rules, LookPreset.vegetation())
	var material := CropFarBand.make_material(crops.material(), far_rules)
	assert_eq(material.shader, CropFarBand.SHADER)
	assert_eq(material.get_shader_parameter(&"crop_far"), far_rules.uniform())
	assert_eq(material.get_shader_parameter(&"crop_far_card"), far_rules.card_uniform())
	assert_eq(material.get_shader_parameter(&"crop_ring"), crops.rules.ring.uniform())
	assert_eq(
		material.get_shader_parameter(&"ground_plant"),
		crops.material().get_shader_parameter(&"ground_plant"),
		"the near crops' blend target"
	)
	var block := CropFarBand.compute_block()
	var bytes := CropFarBand.compute_values_of(material, far_rules)
	assert_eq(bytes.size(), block.size)
	var at := block.offset(&"crop_far")
	assert_eq(bytes.decode_float(at), 250.0, "reach")
	assert_true(is_equal_approx(bytes.decode_float(at + 8), far_rules.height_k))
	assert_true(
		is_equal_approx(bytes.decode_float(block.offset(&"crop_far_cell")), far_rules.cell_units)
	)
	assert_true(
		is_equal_approx(bytes.decode_float(block.offset(&"crop_cell")), crops.rules.cell_units)
	)


## TASK-251: the list holds a card in every cell of the full 250 m disc (and a cell beyond): no
## overflow.
func test_the_band_capacity_covers_the_full_disc() -> void:
	var far_rules := CropFarRules.new(_view.vegetation().crops.rules, LookPreset.vegetation())
	var full := PI * 250.0 * 250.0 / (far_rules.cell_m * far_rules.cell_m)
	var capacity := CropFarBand.capacity_of(far_rules)
	assert_true(capacity >= full, "%d >= %d" % [capacity, int(full)])
	assert_true(capacity < full * 1.2, "not far beyond it: %d" % capacity)


## TASK-251: the reference of what the pass appends: nothing inside the near ring's solid zone or
## beyond the reach; full cards in the middle of the band; every factor from CropFarRules.
func test_the_band_reference_appends_only_within_the_band() -> void:
	var crops := _view.vegetation().crops
	var far_rules := CropFarRules.new(crops.rules, LookPreset.vegetation())
	var lattice := crops.shrubs().lattice()
	var cells := VegetationHash.cells_of(
		Rect2(_target - Vector2.ONE * 0.05, Vector2.ONE * 0.1), far_rules.cell_units
	)
	var mpu := MapScale.metres_per_unit
	var appended := 0
	var full := 0
	for j in range(cells.position.y, cells.end.y):
		for i in range(cells.position.x, cells.end.x):
			var cell := Vector2i(i, j)
			var c := far_rules.card(cell)
			if c.is_empty():
				continue
			var p: Vector2 = c["position"] / mpu
			var ground := lattice.mesh_height_at(p.x, p.y)
			for d_m: float in [10.0, 45.0, 120.0, 260.0]:
				var camera := Vector3(p.x + d_m / mpu, ground, p.y)
				var got := CropFarBand.band_card_of(far_rules, lattice, cell, camera)
				if d_m <= 10.0 or d_m >= 250.0:
					assert_true(got.is_empty(), "nothing at %.0f m" % d_m)
				elif not got.is_empty():
					appended += 1
					if d_m == 120.0:
						assert_eq(got["height_factor"], 1.0)
						assert_eq(got["blend"], 0.0)
						full += 1
	assert_true(full > 20, "%d full cards at 120 m" % full)
	assert_true(appended > full, "the hand-over band appends grown-in cards too")


## TASK-251: the band is HIGH only, and needs a RenderingDevice (a compute pass): headless no band,
## no node, no chunk layer and no error; no level registers a chunk layer (no CPU plan).
func test_the_band_is_high_only_and_absent_without_a_gpu() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	for level: int in [GraphicsQuality.Level.LOW, GraphicsQuality.Level.HIGH]:
		var features := GraphicsQuality.features(level)
		assert_eq(bool(features["gpu_crops_far"]), level == GraphicsQuality.Level.HIGH)
	var crops := _view.vegetation().crops
	var low := CropFarBand.new()
	assert_false(low.setup(crops, GraphicsQuality.features(GraphicsQuality.Level.LOW)))
	assert_false(low.is_built())
	assert_true(low.nodes().is_empty() and low.get_child_count() == 0)
	assert_eq(low.ring(), 0.0)
	var high := CropFarBand.new()
	var built := high.setup(crops, GraphicsQuality.features(GraphicsQuality.Level.HIGH))
	assert_eq(built, CompactedScatterLayer.available(CropFarBand.SHADER_CELLS), "a GPU or none")
	if not built:
		assert_true(high.nodes().is_empty() and high.get_child_count() == 0, "nothing drawn")
		assert_true(crops.far == null, "the view built no band headless")
	assert_true(_view.vegetation().chunks.layer(CropFarBand.LAYER) == null, "no chunk layer")
	# The terrain keeps the canopy tone under the whole band, and fades it out before the far macro
	# texture (which bakes the ground without it).
	var high_features := GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	var ramp := TerrainGround.canopy_ramp_m(high_features)
	assert_true(ramp.x >= 250.0, "full tone under the band: %s" % ramp)
	assert_true(ramp.y > ramp.x and ramp.y <= high_features["terrain_macro_band_m"].x, "%s" % ramp)
	# The pass on a missing band is a no-op.
	crops.update_compacted(Vector3.ZERO, PackedVector4Array(), Vector3.UP)
	low.free()
	high.free()
