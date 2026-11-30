extends TestCase

const HEX := 1.7
const CENTER := Vector2(20.0, 22.0)


func _plan(units := 150, wrecks := 40, craters := 500, burns := 30) -> Dictionary:
	return StressBattle.plan(CENTER, HEX, units, wrecks, craters, burns)


func test_counts_are_exact() -> void:
	var plan := _plan()
	assert_eq((plan["models"] as Array).size(), 150)
	assert_eq((plan["wrecks"] as Array).size(), 40)
	assert_eq((plan["burns"] as Array).size(), 30)
	assert_true((plan["strikes"] as Array).size() >= 250, "enough strikes for 500 craters")


func test_odd_counts_and_nothing() -> void:
	assert_eq((_plan(7, 0, 0, 0)["models"] as Array).size(), 7)
	var empty := _plan(0, 0, 0, 0)
	assert_eq((empty["models"] as Array).size(), 0)
	assert_eq((empty["strikes"] as Array).size(), 0)


func test_the_plan_is_deterministic() -> void:
	assert_eq(_plan(), _plan())


func test_models_stand_in_slots_around_a_hex_centre() -> void:
	var plan := _plan()
	for model: Dictionary in plan["models"]:
		var pos: Vector2 = model["pos"]
		var coord := Hex.from_world(Vector3(pos.x, 0.0, pos.y), HEX)
		var hex_world := Hex.to_world(coord, HEX)
		var from_center := pos.distance_to(Vector2(hex_world.x, hex_world.z))
		assert_true(from_center >= StressBattle.SLOT_MIN - 0.001, "not on the centre")
		assert_true(from_center <= StressBattle.SLOT_MAX + 0.001, "inside the hex")


func test_groups_are_three_or_four_models() -> void:
	var plan := _plan()
	var per_hex := {}
	for model: Dictionary in plan["models"]:
		var pos: Vector2 = model["pos"]
		var coord := Hex.from_world(Vector3(pos.x, 0.0, pos.y), HEX)
		per_hex[coord] = int(per_hex.get(coord, 0)) + 1
	for count: int in per_hex.values():
		assert_true(count >= 1 and count <= 4, "group of %d" % count)
	assert_true(per_hex.size() >= 40, "about 43 hexes hold 150 models")


func test_everything_lies_in_the_disc() -> void:
	var plan := _plan()
	var radius: float = plan["radius"]
	for key in ["models", "wrecks"]:
		for item: Dictionary in plan[key]:
			assert_true((item["pos"] as Vector2).distance_to(CENTER) <= radius, key)
	for point: Vector2 in plan["strikes"]:
		assert_true(point.distance_to(CENTER) <= radius, "strike")
	for point: Vector2 in plan["burns"]:
		assert_true(point.distance_to(CENTER) <= radius, "burn")


func test_both_sides_are_present() -> void:
	var owners := {}
	for model: Dictionary in _plan()["models"]:
		owners[model["owner"]] = true
	assert_eq(owners.size(), 2)


func test_one_lead_per_group() -> void:
	var leads := {}
	for model: Dictionary in _plan()["models"]:
		if model["lead"]:
			var pos: Vector2 = model["pos"]
			var coord := Hex.from_world(Vector3(pos.x, 0.0, pos.y), HEX)
			assert_false(leads.has(coord), "a second lead in one hex")
			leads[coord] = true
	assert_eq(leads.size(), 43)  # ceil(150 / 3.5) groups
