extends TestCase
## The weather on the ground of the ULTRA level (TASK-317g): wet variants, lit windows, the horizon.

const ROAD := preload("res://assets/shaders/road.gdshader")
const CANOPY := preload("res://assets/shaders/canopy.gdshader")


func after_each() -> void:
	MoodAir.prepare(null)


func _prepare(mood_name: String) -> BattleMood:
	var mood := BattleMood.load_named(mood_name)
	MoodAir.prepare(mood, null, SceneLook.shipped())
	return mood


func test_only_the_morning_after_rain_is_wet() -> void:
	for mood_name in BattleMood.NAMES:
		var wet := SceneGround.wet_of(BattleMood.load_named(mood_name))
		assert_eq(wet != Vector4.ZERO, mood_name == &"rain", String(mood_name))
	assert_eq(SceneGround.wet_of(null), Vector4.ZERO, "HIGH is dry")


func test_the_project_starts_dry() -> void:
	var setting: Dictionary = ProjectSettings.get_setting("shader_globals/scene_wet")
	assert_eq(setting["value"], Vector4.ZERO)


func test_the_road_follows_the_weather() -> void:
	MoodAir.prepare(null)
	assert_eq(SceneGround.shader_of(ROAD), ROAD, "HIGH")
	_prepare("rain")
	var wet := SceneGround.shader_of(ROAD)
	assert_true(wet.code.contains("#define SCENE_WET"))
	assert_eq(SceneGround.shader_of(ROAD), wet, "made once")
	MoodAir.prepare(null)
	assert_eq(SceneGround.shader_of(ROAD), ROAD, "HIGH after rain")


func test_dry_and_wet_variants_do_not_mix() -> void:
	_prepare("storm")
	var dry := SceneGround.variant_of(ROAD)
	assert_false(dry.code.contains("#define SCENE_WET"))
	_prepare("rain")
	var wet := SceneGround.variant_of(ROAD)
	assert_true(wet != dry)
	for shader: Shader in [ROAD, dry, wet]:
		assert_true(SceneGround.is_variant(shader, ROAD))
	assert_false(SceneGround.is_variant(Shader.new(), ROAD))
	assert_false(SceneGround.is_variant(null, ROAD))
	_prepare("storm")
	assert_eq(SceneGround.variant_of(ROAD), dry)


func test_only_shaders_with_wet_code_get_a_wet_variant() -> void:
	var found: Array[String] = []
	for file in DirAccess.get_files_at("res://assets/shaders"):
		var path := "res://assets/shaders/" + file
		if file.ends_with(".gdshader") and _source(path).contains("#ifdef SCENE_WET"):
			found.append(path)
	found.sort()
	var listed := SceneGround.WET_SHADERS.duplicate()
	listed.sort()
	assert_eq(listed, found)
	_prepare("storm")
	var dry := SceneGround.variant_of(CANOPY)
	_prepare("rain")
	assert_eq(SceneGround.variant_of(CANOPY), dry, "no second compile of a shader without wet code")


## The text of a shader with that of the files it includes.
func _source(path: String) -> String:
	var text := FileAccess.get_file_as_string(path)
	for line in text.split("\n"):
		if line.begins_with("#include"):
			text += _source(line.get_slice('"', 1))
	return text


func test_the_far_forest_has_its_own_ultra_shader() -> void:
	assert_eq(BackdropCanopy.material().shader, CANOPY, "HIGH: as shipped")
	_prepare("storm")
	var ultra := BackdropCanopy.material().shader
	assert_true(ultra != CANOPY)
	assert_true(ultra.code.begins_with(SceneGround.DEFINE))
	assert_true(SceneGround.is_variant(ultra, CANOPY))


## A broken variant has no uniforms; the globals of the include are no uniforms either.
func test_the_wet_shaders_compile() -> void:
	_prepare("rain")
	for name: String in [
		"road", "terrain", "canopy", "building_lod0", "building_lod1", "building_far"
	]:
		var path := "res://assets/shaders/%s.gdshader" % name
		var variant := SceneGround.variant_of(load(path) as Shader)
		assert_true(variant.get_shader_uniform_list().size() > 0, name)


func test_windows_are_lit_by_the_time_of_day() -> void:
	var look := SceneBuildings.new()
	look.lit_share = 0.1
	_prepare("clear")
	assert_eq((SceneFacade.uniforms(look)[&"scene_shares"] as Vector4).y, 0.0, "noon")
	var dusk := _prepare("dusk")
	assert_true(dusk.window_light > 1.0)
	var lit := (SceneFacade.uniforms(look)[&"scene_shares"] as Vector4).y
	assert_true(absf(lit - 0.1 * dusk.window_light) < 1e-5)
	look.lit_share = 0.9
	assert_eq((SceneFacade.uniforms(look)[&"scene_shares"] as Vector4).y, 1.0, "never over all")
	MoodAir.prepare(null)
	assert_eq(SceneGround.window_light(), 1.0)


func test_the_sky_takes_the_horizon() -> void:
	for mood_name in BattleMood.NAMES:
		var mood := BattleMood.load_named(mood_name)
		var horizon: Vector2 = MoodAir.cloud_values(mood)["horizon"]
		assert_true(horizon.x > 0.0 and horizon.x < 0.1, "%s: a band, no wall" % mood_name)
		assert_true(absf(horizon.y * mood.sky_energy - mood.horizon_light) < 1e-5)


func test_wrong_weather_is_named() -> void:
	for case: Array in [["horizon_deg", 0.0], ["horizon_light", 0.0], ["window_light", -1.0]]:
		var mood := BattleMood.load_named("storm").duplicate() as BattleMood
		mood.set(case[0], case[1])
		assert_true(mood.problem().contains(case[0]), case[0])
