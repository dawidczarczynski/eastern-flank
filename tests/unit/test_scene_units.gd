extends TestCase
## The units of the battle look on the drawn ground (TASK-317f): real sizes beside houses and cars,
## standing on the slope with their own wheelbase, the lanes they flatten.

const CATALOG := "res://docs/design/units/units/%s/unit.json"
const Fixtures := preload("res://tests/fixtures.gd")
const Bounds := preload("res://tests/unit/test_unit_models.gd")
## Share a size may be off (the review's limit).
const TOLERANCE := 0.1
## Units with a model of their own and the faction that has them.
const UNITS := {
	&"m1a2_sepv3": &"poland",
	&"rosomak": &"poland",
	&"k9_thunder": &"poland",
	&"homar_k": &"poland",
	&"t72b3": &"russia",
	&"bmp_3": &"russia",
	&"btr_82a": &"russia",
	&"2s19_msta_s": &"russia",
	&"bm27_uragan": &"russia",
}


func before_all() -> void:
	ModelParts.merging = false
	MapScale.apply_map_id(&"suwalki_tactical")


func after_all() -> void:
	ModelParts.merging = true
	MapScale.reset()
	VisualScale.reset()


static func _built(id: StringName, faction: StringName) -> Node3D:
	var model := UnitModels.build(id, 0, FactionRegistry.get_faction(faction))
	model.rotation.y = 0.0
	return model


## Bounds in metres; the open window shutters of the Uragan stand off its cab and are left out.
static func _metres(model: Node3D) -> AABB:
	for shutter: Node in model.find_children("BlastShield*", "", true, false):
		shutter.get_parent().remove_child(shutter)
		shutter.free()
	var counter := Bounds.new()
	var box: AABB = counter._bounds(model, Transform3D.IDENTITY)
	return AABB(box.position * MapScale.metres_per_unit, box.size * MapScale.metres_per_unit)


func test_vehicles_are_as_long_and_wide_as_the_real_ones() -> void:
	for id: StringName in UNITS:
		var real: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CATALOG % id))
		var dims: Dictionary = real["dimensions"]
		var model := _built(id, UNITS[id])
		var size := _metres(model).size
		var length: float = dims.get("overall_length", dims.get("hull_length", 0.0))
		assert_true(absf(size.x / length - 1.0) <= TOLERANCE, "%s: %f m long" % [id, size.x])
		var width: float = dims["width"]
		assert_true(absf(size.z / width - 1.0) <= TOLERANCE, "%s: %f m wide" % [id, size.z])
		# Never lower than the real one; aerials and roof machine guns may stand above the figure.
		assert_true(size.y >= float(dims["height"]) * (1.0 - TOLERANCE), "%s: %f" % [id, size.y])
		model.free()


func test_soldiers_are_as_tall_as_people() -> void:
	for entry: Array in [[&"pl_mech_infantry", &"poland"], [&"ru_motor_rifle", &"russia"]]:
		var model := _built(entry[0], entry[1])
		var tall := _metres(model).size.y
		assert_true(tall >= 1.6 and tall <= 1.9, "%s: %f m" % [entry[0], tall])
		model.free()


func test_a_vehicle_stands_on_the_slope_under_its_own_wheels() -> void:
	var u := MapScale.to_units(1.0)
	var model := _built(&"m1a2_sepv3", &"poland")
	var stance := UnitModels.stance(model.get_node("Model"), model) / u
	assert_true(stance.x > 1.8 and stance.x < 3.5, "half a wheelbase %f m" % stance.x)
	assert_true(stance.y > 1.0 and stance.y < 1.9, "half a track %f m" % stance.y)
	model.free()
	# A 12 % slope up along x: tilt and height put both ends on it.
	var slope := func(x: float, _z: float) -> float: return 0.12 * x
	var at := Vector3(3.0, 0.0, 2.0)
	var y := Locomotion.stand_height(slope, at, 0.0, stance.x * u, stance.y * u)
	var tilt := Locomotion.slope_tilt(slope, at, 0.0, stance.x * u, stance.y * u)
	for side: float in [-1.0, 1.0]:
		var end := Vector2(at.x, y) + Vector2.from_angle(tilt.x) * side * stance.x * u
		var gap: float = (end.y - float(slope.call(end.x, 0.0))) / u
		assert_true(absf(gap) < 0.1, "%f m off the ground" % gap)


func test_a_level_hull_shares_the_gap_between_its_ends_and_its_middle() -> void:
	var dip := func(x: float, _z: float) -> float: return absf(x)
	# Ends 0.2 above the middle: 0.1 over the one is 0.1 in the others, nothing does better.
	assert_true(is_equal_approx(Locomotion.stand_height(dip, Vector3.ZERO, 0.0, 0.2, 0.0), 0.1))
	assert_eq(Locomotion.stand_height(dip, Vector3.ZERO, 0.0, 0.0, 0.0), 0.0)
	var hill := func(x: float, _z: float) -> float: return -absf(x)
	assert_true(is_equal_approx(Locomotion.stand_height(hill, Vector3.ZERO, 0.0, 0.2, 0.0), -0.1))


func test_on_a_bank_steeper_than_the_hull_may_lean_the_gaps_are_shared() -> void:
	var u := MapScale.to_units(1.0)
	var steep := tan(Locomotion.TILT_LIMIT) + 0.3
	var bank := func(x: float, _z: float) -> float: return steep * x
	var half := 2.5 * u
	var tilt := Locomotion.slope_tilt(bank, Vector3.ZERO, 0.0, half, 0.0)
	assert_true(is_equal_approx(absf(tilt.x), Locomotion.TILT_LIMIT), "as far as it leans")
	var y := Locomotion.stand_height(bank, Vector3.ZERO, 0.0, half, 0.0, tilt)
	var low := y - half * tan(Locomotion.TILT_LIMIT) + steep * half
	var high := y + half * tan(Locomotion.TILT_LIMIT) - steep * half
	assert_true(low > 0.0 and high < 0.0, "hangs below, digs in above")
	assert_true(absf(low + high) < 0.01 * u, "%f and %f" % [low / u, high / u])


func test_every_soldier_stands_on_the_slope() -> void:
	var model := _built(&"pl_mech_infantry", &"poland")
	var slope := func(x: float, z: float) -> float: return 0.3 * x - 0.1 * z
	var level := func(_x: float, _z: float) -> float: return 0.0
	var at := Vector3(2.0, 0.6, 0.0)
	for yaw: float in [0.0, 2.1]:
		var footing := UnitFooting.new(slope, model.get_node("Model"), model, false)
		assert_true(is_equal_approx(footing.point(at, yaw).y, slope.call(2.0, 0.0)))
		var steps := footing.steps(at, yaw)
		assert_eq(steps.size(), footing.spots.size())
		assert_true(steps.size() >= 4, "%d soldiers" % steps.size())
		for i in steps.size():
			var spot := footing.spots[i]
			var place := at + Basis(Vector3.UP, yaw) * Vector3(spot.x, 0.0, spot.z)
			var feet := at.y + steps[i] * spot.y
			var gap := absf(feet - float(slope.call(place.x, place.z)))
			assert_true(gap < MapScale.to_units(0.01), "%f m" % (gap / MapScale.to_units(1.0)))
	var flat := UnitFooting.new(level, model.get_node("Model"), model, false)
	assert_true(flat.steps(Vector3.ZERO, 0.0).is_empty(), "one merged squad on level ground")
	model.free()


func test_posed_soldiers_are_moved_by_their_steps() -> void:
	var model := _built(&"pl_mech_infantry", &"poland")
	var squad: Node3D = model.get_node("Model")
	UnitModels.pose_infantry(squad, 0.0, 0.0, false)
	var before := UnitModels.soldier_spots(squad, model)
	var heights := _soldier_heights(squad)
	var steps := PackedFloat32Array()
	for i in before.size():
		steps.append(0.1 * (i + 1))
	UnitModels.pose_infantry(squad, 0.0, 0.0, false, steps)
	var after := _soldier_heights(squad)
	for i in heights.size():
		assert_true(is_equal_approx(after[i] - heights[i], steps[i]), "soldier %d" % i)
	UnitModels.pose_infantry(squad, 0.0, 0.0, false)
	assert_eq(_soldier_heights(squad), heights, "and back on level ground")
	model.free()


func _soldier_heights(squad: Node3D) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in UnitModels.SQUAD_SIZE:
		out.append((squad.get_node("Soldier%d/Rig" % i) as Node3D).position.y)
	return out


func test_units_stand_on_the_water_not_on_its_bed() -> void:
	var water := Fixtures.lake_and_rivers_water()
	var bed := func(_x: float, _z: float) -> float: return -5.0
	var dry := func(_x: float, _z: float) -> float: return 0.0
	var ground := UnitGround.new(bed, dry, water)
	var checked := 0
	for p: Vector2 in [Vector2(-700, 0), Vector2(0, 500), Vector2(700, 0), Vector2(600, -620)]:
		var level := water.water_level_at(p.x, p.y)
		assert_false(is_nan(level), "%s is water" % p)
		assert_eq(ground.height(p.x, p.y), maxf(level, TerrainSurface.WATER_SURFACE))
		checked += 1
	assert_eq(checked, 4)
	assert_true(is_nan(water.water_level_at(0.0, 0.0)))
	assert_eq(ground.height(0.0, 0.0), TerrainSurface.WATER_SURFACE, "never below the lowest water")
	var hill := UnitGround.new(func(_x: float, _z: float) -> float: return 90.0, dry, water)
	assert_eq(hill.height(0.0, 0.0), 90.0, "dry land as drawn")
	var crater := UnitGround.new(
		func(_x: float, _z: float) -> float: return 90.0,
		func(_x: float, _z: float) -> float: return 0.02,
		water
	)
	assert_true(is_equal_approx(crater.height(0.0, 0.0), 89.98), "in its craters")


func test_units_cross_a_river_on_the_deck_of_its_bridge() -> void:
	var u := MapScale.to_units(1.0)
	var site := {
		"position": Vector2(1.0, 2.0),
		"direction": Vector2(1.0, 0.0),
		"span_m": 40.0,
		"width_m": 8.0,
	}
	var drape := func(line: PackedVector2Array, lift: float) -> PackedVector3Array:
		var out := PackedVector3Array()
		for p in line:
			# The banks 3 m above the bed.
			var high := 3.0 * u if absf(p.x - 1.0) > 15.0 * u else 0.0
			out.append(Vector3(p.x, high + lift, p.y))
		return out
	var bed := func(x: float, _z: float) -> float:
		return 3.0 * u if absf(x - 1.0) > 15.0 * u else 0.0
	var dry := func(_x: float, _z: float) -> float: return 0.0
	var sites: Array[Dictionary] = [site]
	var ground := UnitGround.new(bed, dry, null, BridgeSiteLookup.fixed(sites), drape)
	var deck := Bridges.profile(site, drape)
	var middle: Vector3 = deck["mid"]
	assert_true(is_equal_approx(ground.height(1.0, 2.0), middle.y), "on the deck")
	assert_true(middle.y > 2.9 * u, "above the bed")
	assert_true(is_equal_approx(ground.height(1.0, 2.0 + 3.0 * u), middle.y), "at its side")
	assert_true(ground.height(1.0, 2.0 + 6.0 * u) < 1.0 * u, "beside it on the river bed")
	assert_true(ground.height(1.0 + 40.0 * u, 2.0) <= 3.01 * u, "on the bank past it")


func test_a_lane_lies_flat_between_the_tracks_and_ends_beside_them() -> void:
	var width := MapScale.to_units(3.6)
	var stamp := DamageStamp.lane(Vector2(1.0, 1.0), Vector2(1.4, 1.0), width)
	var old := Vector4(0.2, 0.3, 0.4, 0.0)
	var on := DamageStamp.apply(stamp, Vector2(1.2, 1.0), old)
	assert_eq(on, Vector4(0.2, 0.3, 0.4, 1.0), "only the lane's channel")
	assert_eq(DamageStamp.apply(stamp, Vector2(1.2, 1.0 + 4.0 * width), old).w, 0.0)
	assert_eq(DamageStamp.apply(stamp, Vector2(1.6, 1.0), old).w, 0.0)
	var bound := DamageStamp.bound_radius(stamp)
	assert_true(bound >= 0.2 + width * 0.5, "bound %f" % bound)


func test_lanes_follow_the_tracks_as_they_are_revealed() -> void:
	var field := DamageField.new(Rect2(0.0, 0.0, 6.0, 4.0), MapScale.to_units(4.0))
	field.lanes = true
	var points := PackedVector3Array([Vector3(1.0, 0.0, 2.0), Vector3(3.0, 0.0, 2.0)])
	var segments := GroundMarks.track_segments(points, &"tank")
	var lanes := TrackLanes.new(field, segments)
	lanes.advance(PackedFloat32Array([0.0]))
	assert_true(field.lane_at(Vector2(1.5, 2.0)) < 0.01, "nothing before the vehicle comes")
	lanes.advance(PackedFloat32Array([0.5]))
	assert_true(field.lane_at(Vector2(1.5, 2.0)) > 0.7, "flat behind it")
	assert_true(field.lane_at(Vector2(2.7, 2.0)) < 0.01, "standing ahead of it")
	lanes.advance(PackedFloat32Array([1.0]))
	assert_true(field.lane_at(Vector2(2.7, 2.0)) > 0.7)


func test_hulls_are_muddy_only_with_the_scene_look() -> void:
	var material := ShaderMaterial.new()
	material.shader = ModelMerge.PAINT_SHADER
	ModelMerge.use_look(material)
	assert_eq(material.shader, ModelMerge.PAINT_SHADER, "LOW keeps the shipped shader")
	material.shader = SceneGround.variant_of(ModelMerge.PAINT_SHADER)
	assert_true(ModelMerge.is_paint(material), "the variant is paint too")
	ModelMerge.use_look(material)
	assert_eq(material.shader, ModelMerge.PAINT_SHADER, "and gets it back afterwards")
