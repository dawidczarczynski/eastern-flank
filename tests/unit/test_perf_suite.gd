extends TestCase

const FILE := """{"groups": [
	{"name": "a", "views": [{"name": "one"}, {"name": "two", "focus": [1, 2, 3, 0.5]}]},
	{"name": "b", "views": [{"name": "x", "stress": {"units": 1}}, {"name": "y"}]},
	{"name": "c", "views": []},
	{"name": "d", "views": [{"name": "dup"}, {"name": "dup"}]},
	{"name": "e", "views": [{"name": "bad focus", "focus": [1, 2]}]},
	{"name": "f", "views": [{"name": "far", "focus": [1, 2, 3, 0]}]}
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
