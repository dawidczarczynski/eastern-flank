extends TestCase
## The moods of the battle look (TASK-317b): data, choice, and how they reach the look.


func after_each() -> void:
	MoodAir.prepare(null)


func assert_almost_eq(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(absf(actual - expected) <= tolerance, "%s: %s != %s" % [message, actual, expected])


func test_every_mood_loads_and_is_valid() -> void:
	assert_eq(BattleMood.NAMES.size(), 5)
	for mood_name in BattleMood.NAMES:
		var mood := BattleMood.load_named(mood_name)
		assert_eq(mood.resource_path.get_file().get_basename(), String(mood_name))
		assert_eq(mood.problem(), "", mood_name)


func test_the_default_is_storm() -> void:
	for text: String in ["", "  ", "storm", "STORM"]:
		assert_eq(BattleMood.load_named(text).resource_path.get_file(), "storm.tres", text)


func test_an_unknown_mood_falls_back_to_the_default() -> void:
	assert_eq(BattleMood.load_named("sunny_beach").resource_path.get_file(), "storm.tres")


## The human judged this light; a change here is a change of the picture.
func test_the_storm_values() -> void:
	var storm := BattleMood.load_named("storm")
	assert_eq(storm.sun_elevation_deg, 15.0)
	assert_almost_eq(storm.sun_energy, 4.2, 1e-4)
	assert_eq(storm.sun_color.to_html(false), "ffc894")
	assert_eq(storm.haze_color.to_html(false), "d6ddd4")
	assert_eq(storm.haze_begin_m, 2200.0)
	assert_eq(storm.haze_end_m, 30000.0)
	assert_almost_eq(storm.cloud_shadow_strength, 0.8, 1e-4)
	assert_almost_eq(storm.exposure, 1.25, 1e-4)
	assert_almost_eq(storm.contrast, 1.01, 1e-4)
	assert_almost_eq(storm.ambient_energy, 2.4, 1e-4)


func test_a_mood_replaces_the_look_and_null_puts_it_back() -> void:
	var sun := LookPreset.sun()
	var air := LookPreset.air()
	var storm := BattleMood.load_named("storm")
	MoodAir.prepare(storm)
	assert_almost_eq(LookPreset.sun()["elevation_deg"], 15.0, 1e-4)
	assert_eq(LookPreset.air()["color"], storm.haze_color)
	assert_eq(LookPreset.clouds()["height_m"], storm.cloud_height_m)
	assert_eq(LookPreset.water_sky()["color"], storm.water_sky)
	MoodAir.prepare(null)
	assert_eq(LookPreset.sun(), sun)
	assert_eq(LookPreset.air(), air)
	assert_eq(LookPreset.water_sky(), {}, "LOW's water keeps the shader's sky")


func _attached(mood: BattleMood) -> Node3D:
	var battle := Node3D.new()
	var env := Environment.new()
	env.sky = Sky.new()
	var quality := GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	MoodAir.prepare(mood, battle)
	GraphicsQuality.apply_renderer(quality)
	MoodAir.attach(battle, mood, env, quality)
	return battle


## The lit air's shader is compiled in attach: without the cloud globals it is broken for good
## ("Shader uses global parameter 'cloud_drift', but it was removed at some point").
func test_the_cloud_globals_exist_before_the_lit_air() -> void:
	CloudShadows._added.clear()  # as in a new process, where no map was built yet
	assert_false(CloudShadows.is_registered())
	var battle := _attached(BattleMood.load_named("storm"))
	assert_true(battle.has_node("MoodAir/SunShafts"))
	assert_true(CloudShadows.is_registered())
	MoodAir.release(battle)
	battle.free()


func test_the_end_of_a_battle_restores_look_and_renderer() -> void:
	var project := GraphicsQuality.renderer_settings({})
	var sun := LookPreset.sun()
	var battle := _attached(BattleMood.load_named("storm"))
	var state := GraphicsQuality.renderer_state()
	for key: String in project:
		assert_true(state[key] != project[key], "the battle look has its own %s" % key)
	MoodAir.release(battle)
	assert_eq(GraphicsQuality.renderer_state(), project)
	assert_eq(LookPreset.sun(), sun)
	battle.free()


func test_an_older_battle_does_not_take_the_next_ones_light() -> void:
	var storm := BattleMood.load_named("storm")
	var first := _attached(storm)
	var look := LookPreset.sun()
	var state := GraphicsQuality.renderer_state()
	var second := _attached(storm)
	MoodAir.release(first)
	assert_eq(LookPreset.sun(), look)
	assert_eq(GraphicsQuality.renderer_state(), state, "the second looks like the first")
	MoodAir.release(second)
	first.free()
	second.free()


func test_the_grade_is_baked_again_only_for_another_mood() -> void:
	var shipped := ColorGrade.cached_texture()
	MoodAir.prepare(null)
	assert_true(ColorGrade.cached_texture() == shipped, "LOW after LOW keeps it")
	MoodAir.prepare(BattleMood.load_named("storm"))
	assert_true(ColorGrade.cached_texture() != shipped)


func test_wrong_data_is_named() -> void:
	var mood := BattleMood.load_named("storm").duplicate() as BattleMood
	mood.haze_end_m = 10.0
	assert_true(mood.problem().contains("haze"))
	mood = BattleMood.new()
	assert_true(mood.problem().contains("panorama"))


func test_the_haze_moves_away_as_the_camera_climbs() -> void:
	assert_eq(MoodAir.climb_factor(100.0, 400.0), 1.0)
	assert_eq(MoodAir.climb_factor(400.0, 400.0), 1.0)
	assert_true(MoodAir.climb_factor(1500.0, 400.0) > MoodAir.climb_factor(700.0, 400.0))


func test_the_sky_takes_the_moods_colours() -> void:
	var storm := BattleMood.load_named("storm")
	var material := MoodAir.sky_material(storm)
	assert_eq(material.get_shader_parameter("haze"), storm.haze_color)
	assert_eq(material.get_shader_parameter("panorama"), storm.panorama)
	assert_almost_eq(
		material.get_shader_parameter("cloud_height"), MapScale.to_units(storm.cloud_height_m), 1e-4
	)


func test_a_pick_is_steady_and_reaches_every_mood() -> void:
	for names: Array[StringName] in [
		BattleMood.DAY_NAMES, BattleMood.NIGHT_NAMES, BattleMood.NAMES
	]:
		var seen := {}
		for number in 40:
			var picked := BattleMood.pick(names, 12345, number)
			assert_eq(BattleMood.pick(names, 12345, number), picked)
			seen[picked] = true
		assert_eq(seen.size(), names.size(), "all of %s" % [names])


func test_day_and_night_share_the_moods_out() -> void:
	var all := BattleMood.DAY_NAMES + BattleMood.NIGHT_NAMES
	all.sort()
	var names := BattleMood.NAMES.duplicate()
	names.sort()
	assert_eq(all, names)


func test_every_scenario_names_its_mood() -> void:
	assert_eq(Scenario.MOODS["suwalki_battle"], &"rain")
	assert_eq(Scenario.MOODS["contact_battle"], &"dusk")
	for scenario in Scenario.NAMES + Scenario.SIMULATION_NAMES:
		assert_true(BattleMood.NAMES.has(Scenario.MOODS.get(scenario)), scenario)
	assert_eq(Scenario.suwalki_battle_setup(1).mood, &"rain")
	assert_eq(Scenario.contact_battle_setup(1).mood, &"dusk", "kept when the map is cut")
