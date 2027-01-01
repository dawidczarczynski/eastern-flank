extends TestCase
## The parked cars of the battle look (TASK-317f): sizes, closed outside, one mesh for every type.

const PART := SceneCarModels.Part


func _life() -> SceneLife:
	return SceneLook.shipped().life


func test_the_types_have_the_size_of_real_cars() -> void:
	var life := _life()
	assert_true(life.car_types() >= 3, "%d types" % life.car_types())
	assert_eq(life.car_type_weights.size(), life.car_types())
	for type in life.car_types():
		var size := SceneCarModels.size_of(life, type)
		assert_true(size.x >= 3.8 and size.x <= 5.0, "type %d is %.2f m long" % [type, size.x])
		assert_true(size.z >= 1.6 and size.z <= 1.95, "type %d is %.2f m wide" % [type, size.z])
		assert_true(size.y >= 1.4 and size.y <= 2.0, "type %d is %.2f m high" % [type, size.y])


func test_every_type_has_the_same_quads() -> void:
	var life := _life()
	for near: bool in [true, false]:
		var count := SceneCarModels.body(life, 0, near).points.size()
		assert_eq(count % 4, 0)
		assert_true(count <= (2600 if near else 200), "%d vertices" % count)
		for type in life.car_types():
			var quads := SceneCarModels.body(life, type, near)
			assert_eq(quads.points.size(), count, "type %d" % type)
			assert_true(PART.GLASS in quads.parts and PART.WHEEL in quads.parts)


func test_the_wheels_stand_on_the_ground_and_the_faces_look_outwards() -> void:
	var life := _life()
	for type in life.car_types():
		var quads := SceneCarModels.body(life, type, true)
		var normals := SceneCarModels.normals(quads)
		var lowest := INF
		var inwards := 0
		for k in quads.points.size():
			lowest = minf(lowest, quads.points[k].y)
			var from := quads.points[k] - Vector3(0.0, 0.7, 0.0)
			if quads.parts[k] == PART.GLASS and normals[k].dot(from) < 0.0:
				inwards += 1
		assert_true(absf(lowest) < 0.01, "type %d stands at %.3f" % [type, lowest])
		assert_eq(inwards, 0, "type %d" % type)


func test_paints_are_muted() -> void:
	var life := _life()
	assert_eq(life.car_colours.size(), life.car_colour_weights.size())
	for colour in life.car_colours:
		assert_true(colour.s < 0.7 and colour.v < 0.85, "%s" % colour)


func test_a_street_has_the_paints_of_polish_cars() -> void:
	var life := _life()
	var total := 0.0
	var grey := 0.0
	for k in life.car_colours.size():
		total += life.car_colour_weights[k]
		grey += life.car_colour_weights[k] if life.car_colours[k].s < 0.15 else 0.0
	assert_true(absf(total - 1.0) < 0.001, "shares add up to %f" % total)
	assert_true(grey > 0.6 and grey < 0.8, "silver, grey, white and black: %f" % grey)
	# What the plan rolls for neighbouring bays has the same shares.
	var plan := SceneCarPlan.new(TownPaving.new(), life, 11)
	var seen := PackedInt32Array()
	seen.resize(life.car_colours.size())
	for n in 4000:
		seen[plan._car(Vector2(n % 63 * 2.5, n / 63 * 5.0), Vector2.RIGHT, Vector2.ZERO).colour] += 1
	for k in seen.size():
		var share := seen[k] / 4000.0
		assert_true(absf(share - life.car_colour_weights[k]) < 0.03, "paint %d: %f" % [k, share])


## A hatchback, an estate and a van are told apart by their outline: how far back the roof runs,
## how upright the rear is, how high they are.
func test_the_types_have_outlines_of_their_own() -> void:
	var life := _life()
	var seen: Array[Vector3] = []
	for type in life.car_types():
		var length := life.shape(type, SceneCarModels.Shape.LENGTH)
		var roof := life.shape(type, SceneCarModels.Shape.ROOF_REAR)
		seen.append(Vector3(length, length - roof, life.shape(type, SceneCarModels.Shape.HEIGHT)))
	for a in seen.size():
		for b in a:
			var off := (seen[a] - seen[b]).abs()
			assert_true(off.x > 0.3 or off.y > 0.3 or off.z > 0.15, "types %d and %d" % [a, b])


func test_a_body_is_round_at_its_corners() -> void:
	var life := _life()
	for type in life.car_types():
		var quads := SceneCarModels.body(life, type, true)
		var half := life.shape(type, SceneCarModels.Shape.LENGTH) * 0.5
		var tip := 0.0
		var middle := 0.0
		for k in quads.points.size():
			var p := quads.points[k]
			if quads.parts[k] == PART.DARK or quads.parts[k] == PART.WHEEL:
				continue
			if absf(absf(p.x) - half) < 0.001:
				tip = maxf(tip, absf(p.z))
			middle = maxf(middle, absf(p.z))
		assert_true(tip < middle * 0.9, "type %d: %.2f of %.2f" % [type, tip, middle])
