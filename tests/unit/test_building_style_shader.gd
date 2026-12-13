extends TestCase
## The material detail of the building shaders (TASK-196a): the fade constants the shader holds are
## BuildingStyle's, the layer encoding agrees, the LODs use the shared body.

const BODY := "res://assets/shaders/building_body.gdshaderinc"


func _body() -> String:
	return FileAccess.get_file_as_string(BODY)


func test_the_shader_fades_the_detail_between_100_and_200_m() -> void:
	var expected := (
		"const vec2 BUILDING_DETAIL_FADE_M = vec2(%.1f, %.1f);"
		% [BuildingStyle.FADE_START_M, BuildingStyle.FADE_END_M]
	)
	assert_true(_body().contains(expected), "shader constant differs from BuildingStyle")
	assert_eq(BuildingStyle.FADE_START_M, 100.0)
	assert_eq(BuildingStyle.FADE_END_M, 200.0)


func test_the_fade_mips_blur_before_the_detail_is_gone() -> void:
	var regex := RegEx.create_from_string("BUILDING_FADE_MIP_BIAS = ([0-9.]+);")
	var found := regex.search(_body())
	assert_true(found != null)
	assert_true(float(found.get_string(1)) >= 2.0)


func test_the_layer_alpha_round_trips_and_no_layer_is_beyond_the_layers() -> void:
	var regex := RegEx.create_from_string("BUILDING_NO_LAYER = ([0-9.]+);")
	var no_layer := float(regex.search(_body()).get_string(1))
	assert_true(
		no_layer >= BuildingTextures.MAX_LAYERS - 1 and no_layer < BuildingTextures.MAX_LAYERS
	)
	for layer in BuildingTextures.MAX_LAYERS:
		assert_eq(roundi(BuildingStyle.layer_alpha(layer) * 255.0), layer)
	assert_true(BuildingStyle.NO_LAYER >= BuildingTextures.MAX_LAYERS)


func test_the_body_reads_the_material_layers_by_metres() -> void:
	var body := _body()
	for needle in [
		"building_albedo_rough",
		"building_normal",
		"building_layer_metres",
		"building_layer_lattice",
		"v_uv / ",
		"textureGrad",
	]:
		assert_true(body.contains(needle), needle)


func test_the_lod_shaders_share_the_body() -> void:
	for lod in ["building_lod0", "building_lod1", "building_far"]:
		var text := FileAccess.get_file_as_string("res://assets/shaders/%s.gdshader" % lod)
		assert_true(text.contains("building_body.gdshaderinc"), lod)
