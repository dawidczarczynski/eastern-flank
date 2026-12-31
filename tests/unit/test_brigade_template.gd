extends TestCase
## TASK-345b (GDD "Brigades"): the saved form of a brigade – JSON round trip, the structure codes,
## and a template that breaks today's rules.


static func _brigade() -> Brigade:
	var brigade := Brigade.create(&"poland")
	brigade.rows[0][3] = &"rosomak"
	brigade.rows[0][11] = &"m1a2_sepv3"
	brigade.rows[1][5] = &"k9_thunder"
	return brigade


static func _data() -> Dictionary:
	return BrigadeTemplate.create("Steel", _brigade()).to_dict()


static func _error(data: Variant) -> String:
	var loaded := BrigadeTemplate.from_dict(data)
	assert((loaded["template"] == null) == (loaded["error"] != ""))
	return loaded["error"]


func test_json_shape() -> void:
	var data := _data()
	assert_eq(data.keys(), ["version", "name", "faction", "rows"])
	assert_eq(data["version"], 1)
	assert_eq(data["faction"], "poland")
	assert_eq((data["rows"] as Dictionary).keys(), ["front", "artillery"])
	assert_eq(data["rows"]["front"].size(), 12)
	assert_eq(data["rows"]["artillery"].size(), 6)
	assert_eq(data["rows"]["front"][3], "rosomak")
	assert_true(data["rows"]["front"][0] == null)
	assert_false(JSON.stringify(data).contains("emblem"))


func test_round_trip() -> void:
	var text := JSON.stringify(_data())
	var loaded := BrigadeTemplate.from_dict(JSON.parse_string(text))
	assert_eq(loaded["error"], "")
	var template: BrigadeTemplate = loaded["template"]
	assert_eq(template.name, "Steel")
	assert_eq(template.brigade.faction, &"poland")
	assert_eq(template.brigade.rows, _brigade().rows)
	assert_eq(JSON.stringify(template.to_dict()), text)
	assert_true(template.playable())


func test_missing_or_wrong_typed_field_is_corrupt() -> void:
	for wrong: Variant in [null, 1, "x", []]:
		assert_eq(_error(wrong), "corrupt", str(wrong))
	for key: String in ["version", "name", "faction", "rows"]:
		var data := _data()
		data.erase(key)
		assert_eq(_error(data), "corrupt", "without " + key)
		data = _data()
		data[key] = true
		assert_eq(_error(data), "corrupt", "wrong type of " + key)
	for wrong: Variant in [1, true, "", {}]:
		var data := _data()
		data["rows"]["front"][0] = wrong
		assert_eq(_error(data), "corrupt", "slot " + str(wrong))


func test_wrong_number_of_slots_is_corrupt() -> void:
	var data := _data()
	data["rows"]["front"].pop_back()
	assert_eq(_error(data), "corrupt")
	data = _data()
	data["rows"]["artillery"].append(null)
	assert_eq(_error(data), "corrupt")
	data = _data()
	data["rows"].erase("artillery")
	assert_eq(_error(data), "corrupt")
	data = _data()
	data["rows"]["support"] = []
	assert_eq(_error(data), "corrupt")
	data = _data()
	data["rows"]["front"] = "rosomak"
	assert_eq(_error(data), "corrupt")


func test_another_version_is_unsupported() -> void:
	for version: Variant in [2, 0, 2.0]:
		var data := _data()
		data["version"] = version
		assert_eq(_error(data), "unsupported_version", str(version))
	var data := _data()
	data["version"] = 1.0  # as JSON parses it
	assert_eq(_error(data), "")


func test_name_is_trimmed_and_limited() -> void:
	var data := _data()
	data["name"] = "  Iron Fist \n"
	assert_eq(BrigadeTemplate.from_dict(data)["template"].name, "Iron Fist")
	data["name"] = "x".repeat(40)
	assert_eq(_error(data), "")
	for bad: String in ["", "   ", "x".repeat(41)]:
		data["name"] = bad
		assert_eq(_error(data), "bad_name", "'%s'" % bad)
		assert_eq(BrigadeTemplate.name_problem(bad), "bad_name")
	assert_eq(BrigadeTemplate.name_problem(" a "), "")
	assert_eq(BrigadeTemplate.create(" a ", _brigade()).name, "a")


func test_a_broken_template_loads_unchanged_and_is_not_playable() -> void:
	var data := _data()
	data["rows"]["front"][0] = "zeppelin"
	data["rows"]["front"][1] = "k9_thunder"
	for i in range(4, 11):
		data["rows"]["front"][i] = "m1a2_sepv3"
	var loaded := BrigadeTemplate.from_dict(data)
	assert_eq(loaded["error"], "")
	var template: BrigadeTemplate = loaded["template"]
	assert_eq(template.to_dict(), data, "nothing is trimmed or rewritten")
	assert_false(template.playable())
	var rules := BrigadeRules.shipped()
	assert_eq(template.problems(), template.brigade.problems(rules, rules.budget))
	var codes: Array = template.problems().map(func(p: Dictionary) -> String: return p["code"])
	assert_eq(codes, ["unknown_detachment", "wrong_row", "over_budget"])


func test_an_unknown_faction_loads_and_is_not_playable() -> void:
	var data := _data()
	data["faction"] = "atlantis"
	var template: BrigadeTemplate = BrigadeTemplate.from_dict(data)["template"]
	assert_eq(template.to_dict(), data)
	assert_eq(template.problems()[0]["code"], "unknown_faction")


func test_the_budget_of_the_battle_decides() -> void:
	var template := BrigadeTemplate.create("a", _brigade())  # 91 points
	assert_true(template.playable(null, 91))
	assert_false(template.playable(null, 90))
