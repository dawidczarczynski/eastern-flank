extends TestCase
## The small signs of life of the battle look (TASK-317f): the numbers, the things on the balconies,
## the denser street furniture; and that LOW has none of it.


func test_the_shipped_numbers_are_sane() -> void:
	var life := SceneLook.shipped().life
	assert_true(life != null)
	assert_true(life.car_types() >= 3, "%d types" % life.car_types())
	assert_eq(life.car_shapes.size(), life.car_types() * SceneLife.SHAPE_FIELDS)
	assert_eq(life.car_type_weights.size(), life.car_types())
	assert_eq(life.car_colour_weights.size(), life.car_colours.size())
	assert_eq(life.home_colours.size(), 8)
	assert_false(life.boat_colours.is_empty())
	# Muted paints: none is a pure bright colour.
	for colour in life.car_colours:
		assert_true(colour.s < 0.68, "%s is loud" % colour)
	for share: float in [
		life.park_fill.y,
		life.street_fill,
		life.washing_share,
		life.flowers_share,
		life.stored_share
	]:
		assert_true(share > 0.0 and share < 0.8, "not all and not none: %f" % share)


func test_only_the_number_of_benches_and_bins_changes() -> void:
	var rules := TownFurnitureRules.shipped()
	var dense := SceneLook.shipped().life.furniture_of(rules)
	assert_eq(dense.problem(), "")
	assert_true(dense.bench_every_m < rules.bench_every_m)
	assert_true(dense.bin_every_m < rules.bin_every_m)
	var changed: Array[StringName] = [&"bench_every_m", &"bin_every_m", &"blocks_per_bin_shelter"]
	for property in rules.get_property_list():
		var name := StringName(property["name"])
		if property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and name not in changed:
			assert_eq(dense.get(name), rules.get(name), name)


func test_things_stand_on_the_balcony_they_belong_to() -> void:
	var box := SceneParts.home_mesh().get_aabb()
	var balcony := SceneParts.stack_mesh().get_aabb()
	assert_true(box.position.x >= balcony.position.x - 0.1 and box.end.x <= balcony.end.x + 0.1)
	assert_true(box.position.y >= 0.0, "on the slab")
	assert_true(box.end.y < 2.2, "under the balcony above")
	assert_true(box.position.z >= 0.0 and box.end.z < 1.25, "%f" % box.end.z)


func test_low_has_no_life() -> void:
	assert_false(GraphicsQuality.features(GraphicsQuality.Level.LOW).get("scene_look", false))
	assert_true(SceneGround.life() == null, "no look in use, no life")
	assert_eq(SceneFacade.homes(null), Vector4.ZERO)
