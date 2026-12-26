extends TestCase
## Jetties and stones on the lake shores of ULTRA (ShoreProps, TASK-317e) on the real shores,
## houses and roads of the contact battle.

const Paving := preload("res://tests/unit/test_town_paving.gd")

static var _water: WaterTerrain
static var _houses: BuildingFootprints
static var _streets: BuildingStreets
static var _clip := Rect2()
static var _plan: ShoreProps


func before_all() -> void:
	MapScale.apply_map_id(&"suwalki_tactical")
	var factions: Array[StringName] = [&"poland", &"russia"]
	var grid := Scenario.build("contact_battle", 1, factions).grid
	_water = WaterTerrain.for_grid(grid, MapScale.metres_per_unit)
	_houses = BuildingFootprints.new(grid.buildings())
	_streets = BuildingStreets.make(grid.roads())
	_clip = MapRing.playable_rect(grid, MapScale.metres_per_unit)
	_plan = _planned()


func after_all() -> void:
	_water = null
	_houses = null
	_streets = null
	_plan = null
	MapScale.reset()
	VisualScale.reset()


static func _planned() -> ShoreProps:
	return ShoreProps.plan(_water, _houses, _streets, SceneWater.new(), _clip)


static func _depth(level: float, p: Vector2) -> float:
	return level - _water.height_m(p)


func test_jetties_start_on_land_and_end_in_deep_enough_water() -> void:
	assert_true(_plan.jetties.size() >= 2, "%d jetties" % _plan.jetties.size())
	# One on the park shore of the lake views (world units).
	var park := Rect2(60.5, 29.9, 1.6, 0.8)
	var at_park := false
	for j in _plan.jetties:
		at_park = at_park or park.has_point(Vector2(j.z, j.w) / MapScale.metres_per_unit)
	assert_true(at_park, "a jetty on the park shore")
	for i in _plan.jetties.size():
		var from := Vector2(_plan.jetties[i].x, _plan.jetties[i].y)
		var to := Vector2(_plan.jetties[i].z, _plan.jetties[i].w)
		var length := from.distance_to(to)
		assert_true(length >= 8.0 and length <= 20.0, "%f m long" % length)
		assert_true(_depth(_plan.levels[i], from) <= 0.0, "starts on land")
		assert_true(_depth(_plan.levels[i], to) >= ShoreProps.JETTY_DEPTH_M, "ends in water")
		for k in 21:
			var p := from.lerp(to, k / 20.0)
			assert_false(_houses.contains(p, 1.0), "a jetty in a house at %s" % p)
			assert_true(
				_streets.distance_to(p) >= ShoreProps.ROAD_CLEAR_M - 0.6,
				"a jetty on a road at %s" % p
			)


func test_stones_lie_along_the_shore_off_houses_and_roads() -> void:
	assert_true(_plan.stones.size() > 100, "%d stones" % _plan.stones.size())
	var scene := SceneWater.new()
	for s in _plan.stones:
		var p := Vector2(s.x, s.y)
		assert_true(absf(_water.shore_at(p.x, p.y)) < 4.0, "off its band at %s" % p)
		assert_false(_houses.contains(p, 0.5), "in a house at %s" % p)
		assert_true(_streets.distance_to(p) >= ShoreProps.ROAD_CLEAR_M, "road at %s" % p)
		assert_true(s.z >= scene.stone_m.x and s.z <= scene.stone_m.y, "size %f" % s.z)


func test_the_plan_is_the_same_every_time() -> void:
	var again := _planned()
	assert_eq(again.jetties, _plan.jetties)
	assert_eq(again.stones, _plan.stones)
	assert_eq(again.grounds, _plan.grounds)


func test_a_house_or_dry_land_in_the_way_refuses_a_jetty() -> void:
	var j := _plan.jetties[0]
	var from := Vector2(j.x, j.y)
	var to := Vector2(j.z, j.w)
	var body: WaterNetwork.Body = null
	for b in _water.network.bodies:
		if is_equal_approx(b.level, _plan.levels[0]) and b.box.has_point(to):
			body = b
	assert_true(ShoreProps.fits(_water, _houses, _streets, body, from, to))
	assert_false(ShoreProps.fits(_water, _houses, _streets, body, to, from), "from water to land")
	assert_false(ShoreProps.fits(_water, _houses, _streets, body, from, from - (to - from)), "land")
	var geometry := Paving.buildings_of(
		[Rect2(from.lerp(to, 0.5) - Vector2.ONE, Vector2.ONE * 2.0)]
	)
	var house := BuildingFootprints.new(geometry)
	assert_false(ShoreProps.fits(_water, house, _streets, body, from, to), "a house in the way")
	var side := (to - from).orthogonal().normalized() * 20.0
	for at: float in [0.0, 0.5, 1.0]:
		var middle := from.lerp(to, at)
		var across := _road(middle - side, middle + side)
		assert_true(is_zero_approx(across.distance_to(middle)))
		assert_false(ShoreProps.fits(_water, null, across, body, from, to), "a road at %f" % at)
	# A road behind the shore: too near the deck's start, then far enough.
	var back := (from - to).normalized()
	var near := from + back * (ShoreProps.ROAD_CLEAR_M - 1.0)
	assert_false(ShoreProps.fits(_water, null, _road(near - side, near + side), body, from, to))
	var far := from + back * (ShoreProps.ROAD_CLEAR_M + 1.0)
	assert_true(ShoreProps.fits(_water, null, _road(far - side, far + side), body, from, to))


static func _road(a: Vector2, b: Vector2) -> BuildingStreets:
	var streets := BuildingStreets.new()
	streets._add(a, b)
	return streets


func test_the_nodes_stand_at_the_water_and_the_meshes_have_real_sizes() -> void:
	var node := _plan.build(_water)
	var jetty := node.get_node("Jetty0") as MeshInstance3D
	assert_true(
		is_equal_approx(jetty.position.y, _water.to_world_y(_plan.levels[0])), "on the lake's level"
	)
	var stones := 0
	for child in node.get_children():
		if child is MultiMeshInstance3D:
			stones += (child as MultiMeshInstance3D).multimesh.instance_count
	assert_eq(stones, _plan.stones.size())
	node.free()
	var box := ShoreProps.jetty_mesh(12.0).get_aabb()
	assert_true(absf(box.size.x - ShoreProps.DECK_WIDTH_M) < 0.4, "%s" % box)
	assert_true(absf(box.size.z - 12.0) < 0.3, "%s" % box)
	assert_true(ShoreProps.stone_mesh(0).get_aabb().size.x < 2.5)
