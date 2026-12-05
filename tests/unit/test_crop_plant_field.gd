extends TestCase
## CropPlantField, the GPU-placed standing crops (TASK-217d, ADR 0033): an instant chunk layer
## without worker plans or instance data, the range from LookPreset.vegetation(), none on LOW or
## under `balanced`, the shader's uniforms carrying the CropCatalog data, the segments the reference
## derives over real fields, and the terrain shader's tramline strips.

const Fixtures := preload("res://tests/fixtures.gd")

static var _view: MapView
static var _target := Vector2.ZERO


func before_all() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	_view = MapView.new()
	_view._ready()
	_view.quality = GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	_view.build(_fields_grid())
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


static func _fields_grid() -> HexGrid:
	var grid := Fixtures.plains_grid(5)
	for c in grid.coords():
		grid.set_terrain(c, Terrain.Type.FIELDS)
	return grid


func test_the_crop_chunks_are_instant_and_carry_no_instance_data() -> void:
	var crops := _view.vegetation().crops
	var nodes := crops.nodes()
	assert_true(crops.is_built() and nodes.size() > 0, "%d crop chunks" % nodes.size())
	var shared := nodes[0].multimesh
	assert_false(shared.use_colors or shared.use_custom_data, "no per-instance colour or custom")
	assert_eq(shared.mesh.get_surface_count(), 1, "one surface: the three cards")
	for node in nodes:
		assert_true(node.multimesh == shared, "one MultiMesh for every chunk")
		var chunk: Vector2i = node.get_meta(&"chunk")
		var cells := crops.layer().cells(chunk)
		assert_eq(
			node.get_instance_shader_parameter(&"cells"),
			Vector4(cells.position.x, cells.position.y, cells.size.x, cells.size.y)
		)
		assert_true(cells.size.x * cells.size.y * CropPlantRules.SLOTS <= shared.instance_count)
		assert_eq(node.layers, MapView.GRASS_LAYER_MASK)
	var layer := crops.chunk_layer()
	assert_true(layer.instant and not layer.plan_chunk.is_valid(), "no worker plan")
	var stats := _view.vegetation().chunks.stats()[CropPlantField.LAYER] as Dictionary
	assert_eq(float(stats["plan_ms"]), 0.0, "0 CPU plan ms")
	assert_true(int(stats["live"]) > 0)


func test_the_range_is_the_look_value_and_no_chunk_lies_beyond_the_build_ring() -> void:
	var values := LookPreset.vegetation()
	var crops := _view.vegetation().crops
	assert_eq(crops.ring_m(), float(values["crop_range_m"]))
	assert_true(crops.ring_m() >= 30.0 and crops.ring_m() <= 50.0)
	var camera := _view.vegetation().camera_position
	var at := Vector2(camera.x, camera.z)
	var build_ring := _view.vegetation().chunks.build_radius(CropPlantField.LAYER)
	for node in crops.nodes():
		var rect := crops.layer().chunk_rect(node.get_meta(&"chunk"))
		var gap := at.distance_to(at.clamp(rect.position, rect.end))
		assert_true(gap <= build_ring + CropPlantField.CHUNK, "chunk %.3f units off" % gap)
	assert_eq(float(crops.material().get_shader_parameter(&"crop_range_m")), crops.ring_m())


func test_the_material_carries_the_catalog_data_per_kind() -> void:
	var material := _view.vegetation().crops.material()
	var meshes: PackedFloat32Array = material.get_shader_parameter(&"crop_mesh")
	var heights: PackedVector2Array = material.get_shader_parameter(&"crop_height_m")
	var trams: PackedFloat32Array = material.get_shader_parameter(&"crop_tram")
	var spacing: PackedFloat32Array = material.get_shader_parameter(&"crop_spacing")
	assert_eq(meshes.size(), CropPlantRules.KINDS)
	for kind in CropCatalog.load_default().kinds:
		var k := FieldParcels.CROPS.find(kind.kind_name)
		assert_eq(int(meshes[k]), kind.plant_mesh, "%s mesh" % kind.kind_name)
		assert_eq(heights[k], kind.plant_height_m, "%s height" % kind.kind_name)
		assert_eq(trams[k], kind.tramline_m, "%s tramline" % kind.kind_name)
		assert_true(absf(spacing[k] - kind.row_spacing_m) < 1.0e-6, "%s spacing" % kind.kind_name)
	var heads: PackedVector3Array = material.get_shader_parameter(&"crop_head")
	assert_eq(heads.size(), CropPlantRules.KINDS)


func test_the_reference_finds_segments_around_the_camera() -> void:
	var crops := _view.vegetation().crops
	var total := 0
	for node in crops.nodes():
		var chunk: Vector2i = node.get_meta(&"chunk")
		if crops.layer().chunk_rect(chunk).grow(0.2).has_point(_target):
			total += crops.chunk_segments(chunk).size()
	assert_true(total > 50, "%d segments in the chunks around the camera" % total)


func test_low_quality_builds_no_crop_layer_but_high_does() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var source := _view.vegetation().shrubs
	var parcels := _view._parcels
	var low_features := GraphicsQuality.features(GraphicsQuality.Level.LOW)
	assert_false(bool(low_features["gpu_crops"]))
	var low := CropPlantField.new()
	assert_false(low.setup(source, 7, parcels, low_features))
	assert_false(low.is_built())
	assert_true(low.chunk_layer() == null and low.nodes().is_empty())
	var high := CropPlantField.new()
	var high_features := GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	assert_true(bool(high_features["gpu_crops"]))
	assert_true(high.setup(source, 7, parcels, high_features))
	assert_false(high.setup(source, 7, null, high_features), "no parcels, no crops")
	low.free()
	high.free()


func test_balanced_builds_no_crop_layer() -> void:
	var view := Fixtures.map_view(
		_fields_grid(), GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	)
	assert_true(view.vegetation().chunks.layer(CropPlantField.LAYER) == null, "no GPU layer")
	assert_false(view.vegetation().crops.is_built())
	view.free()


func test_the_terrain_darkens_tramlines_on_high_only() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var parcels := _view._parcels
	var high := ShaderMaterial.new()
	high.shader = TerrainGround.SHADER
	TerrainGround.set_parcels(high, parcels, GraphicsQuality.features(GraphicsQuality.Level.HIGH))
	var trams: PackedFloat32Array = high.get_shader_parameter(&"crop_tram")
	assert_eq(trams[FieldParcels.Kind.WHEAT], 18.0)
	assert_eq(trams[FieldParcels.Kind.MAIZE], 0.0)
	assert_eq(trams[FieldParcels.Kind.BALK], 0.0)
	assert_eq(high.get_shader_parameter(&"crop_tram_geometry"), Vector2(1.8, 0.45))
	var low := ShaderMaterial.new()
	low.shader = TerrainGround.SHADER
	TerrainGround.set_parcels(low, parcels, GraphicsQuality.features(GraphicsQuality.Level.LOW))
	for t in low.get_shader_parameter(&"crop_tram") as PackedFloat32Array:
		assert_eq(t, 0.0, "LOW draws no tramline")
	VisualScale.reset()
	var balanced := ShaderMaterial.new()
	balanced.shader = TerrainGround.SHADER
	TerrainGround.set_parcels(
		balanced, parcels, GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	)
	for t in balanced.get_shader_parameter(&"crop_tram") as PackedFloat32Array:
		assert_eq(t, 0.0, "balanced draws no tramline")


func test_the_terrain_shader_draws_the_same_tramline_strips_as_the_rules() -> void:
	var text := FileAccess.get_file_as_string("res://assets/shaders/terrain_material.gdshaderinc")
	assert_true(text.contains("uniform float crop_tram[10];"))
	assert_true(text.contains("pv_tram_factor(across, tram, row.x, crop_tram_geometry,"))
	# The strips themselves (TASK-250b: parcel_variation.gdshaderinc, CropLook.tram_factor).
	var include := FileAccess.get_file_as_string(
		"res://assets/shaders/parcel_variation.gdshaderinc"
	)
	assert_true(include.contains("abs(mod(across_m + 0.5 * tram_m, tram_m) - 0.5 * tram_m)"))
	assert_true(include.contains("abs(track_d - 0.5 * geometry.x)"))
	var values := LookPreset.vegetation()
	assert_eq(values["crop_gauge_m"], 1.8)
	assert_eq(values["crop_track_m"], 0.45)
