extends TestCase

const FILE := """{"hitch_ms": 25, "groups": [
	{"name": "a", "views": [{"name": "one"}, {"name": "two", "focus": [1, 2, 3, 0.5]}]},
	{"name": "b", "views": [{"name": "x", "stress": {"units": 1}}, {"name": "y"}]},
	{"name": "c", "views": []},
	{"name": "d", "views": [{"name": "dup"}, {"name": "dup"}]},
	{"name": "e", "views": [{"name": "bad focus", "focus": [1, 2]}]},
	{"name": "f", "views": [{"name": "far", "focus": [1, 2, 3, 0]}]},
	{"name": "g", "views": [{"name": "o"},
		{"name": "ff", "first_fight": true, "focus": [1, 2, 3, 1]},
		{"name": "s", "stress": {}}]},
	{"name": "h", "views": [{"name": "s", "stress": {}},
		{"name": "ff", "first_fight": true, "focus": [1, 2, 3, 1]}]},
	{"name": "i", "views": [
		{"name": "ff", "first_fight": true, "focus": [1, 2, 3, 1]},
		{"name": "o"}, {"name": "s", "stress": {}}]},
	{"name": "j", "views": [{"name": "ff", "first_fight": true}]},
	{"name": "k", "views": [
		{"name": "ff", "first_fight": true, "focus": [1, 2, 3, 1]},
		{"name": "o"}]}
]}"""


func test_a_group_is_found() -> void:
	var parsed := PerfSuite.parse(FILE, "a")
	assert_eq(parsed["error"], "")
	assert_eq((parsed["group"]["views"] as Array).size(), 2)


func test_unknown_group_and_broken_file() -> void:
	assert_true(String(PerfSuite.parse(FILE, "zzz")["error"]).contains("no group"))
	assert_true(String(PerfSuite.parse("not json", "a")["error"]) != "")


func test_stress_must_be_the_last_view() -> void:
	assert_true(String(PerfSuite.parse(FILE, "b")["error"]).contains("last"))


func test_bad_views_are_rejected() -> void:
	assert_true(String(PerfSuite.parse(FILE, "c")["error"]).contains("no views"))
	assert_true(String(PerfSuite.parse(FILE, "d")["error"]).contains("unique"))
	assert_true(String(PerfSuite.parse(FILE, "e")["error"]) != "")
	assert_true(String(PerfSuite.parse(FILE, "f")["error"]).contains("focus"))


func test_stress_view_is_the_first_view_with_stress() -> void:
	var found := PerfSuite.stress_view(FILE)
	assert_eq(found["group"], "b")
	assert_eq(found["view"]["name"], "x")
	assert_eq(PerfSuite.stress_view('{"groups": []}'), {})


func test_the_real_views_file_is_valid() -> void:
	var text := FileAccess.get_file_as_string(PerfSuite.VIEWS_PATH)
	var data: Dictionary = JSON.parse_string(text)
	assert_true((data["groups"] as Array).size() >= 2, "default battle and Suwalki")
	for group: Dictionary in data["groups"]:
		var parsed := PerfSuite.parse(text, group["name"])
		assert_eq(parsed["error"], "", group["name"])
	var stress := PerfSuite.stress_view(text)
	assert_eq(stress["group"], "suwalki")
	for key in ["units", "wrecks", "craters", "burns", "center"]:
		assert_true((stress["view"]["stress"] as Dictionary).has(key), key)


func test_the_hitch_threshold_is_read_from_the_file() -> void:
	assert_eq(PerfSuite.parse(FILE, "a")["hitch_ms"], 25.0)
	for bad in [
		'{"groups": []}', '{"hitch_ms": 0, "groups": []}', '{"hitch_ms": -3, "groups": []}'
	]:
		assert_true(String(PerfSuite.parse(bad, "a")["error"]).contains("hitch_ms"), bad)


func test_a_quality_level_may_have_its_own_hitch_threshold() -> void:
	var text := FileAccess.get_file_as_string(PerfSuite.VIEWS_PATH)
	assert_eq(PerfSuite.parse(text, "suwalki", "HIGH")["hitch_ms"], 25.0)
	assert_eq(PerfSuite.parse(text, "suwalki", "ULTRA")["hitch_ms"], 50.0)


## The cameras of the model scene (TASK-317b): the later parts are measured and judged from them.
func test_the_model_scene_views() -> void:
	var text := FileAccess.get_file_as_string(PerfSuite.VIEWS_PATH)
	var group: Dictionary = PerfSuite.parse(text, "model_scene")["group"]
	assert_eq(group["scenario"], "contact_battle")
	var focus := {}
	for view: Dictionary in group["views"]:
		focus[view["name"]] = view["focus"]
	assert_eq(
		focus,
		{
			"scene_estate_main": [65.0, 6.0, 30.0, 4.0],
			"scene_estate_200": [65.0, 6.0, 30.0, 1.39],
			"scene_estate_700": [65.0, 6.0, 30.0, 4.85],
			"scene_estate_1500": [65.0, 6.0, 30.0, 10.4],
			"scene_estate_street": [65.0, 6.0, 30.0, 0.25],
			"scene_lake_main": [61.0, 30.5, 20.0, 3.0],
			"scene_lake_200": [61.0, 30.5, 20.0, 1.39],
			"scene_lake_700": [61.0, 30.5, 20.0, 4.85],
		}
	)


func test_first_fight_order() -> void:
	assert_eq(PerfSuite.parse(FILE, "g")["error"], "", "directly before stress")
	assert_true(String(PerfSuite.parse(FILE, "h")["error"]) != "", "after stress")
	assert_true(
		String(PerfSuite.parse(FILE, "i")["error"]).contains("first_fight"), "not before stress"
	)
	assert_true(String(PerfSuite.parse(FILE, "j")["error"]).contains("focus"))
	assert_true(String(PerfSuite.parse(FILE, "k")["error"]).contains("first_fight"), "not last")


func test_the_real_views_file_orders_the_suwalki_views() -> void:
	var text := FileAccess.get_file_as_string(PerfSuite.VIEWS_PATH)
	assert_eq(float(PerfSuite.parse(text, "suwalki")["hitch_ms"]), 25.0)
	var names: Array[String] = []
	for view: Dictionary in PerfSuite.parse(text, "suwalki")["group"]["views"]:
		names.append(view["name"])
	assert_eq(
		names,
		(
			[
				"start",
				"overview",
				"mid",
				"shore",
				"in_forest",
				"crop_field",
				"village",
				"first_fight",
				"stress"
			]
			as Array[String]
		)
	)
