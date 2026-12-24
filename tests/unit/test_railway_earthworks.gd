extends TestCase
## The ground a railway's cuttings and embankments take (TASK-306, RailwayEarthworks): plants keep
## off all of it, and it gives way to the buildings beside the line.

const Elevation := preload("res://tests/unit/test_road_elevation.gd")
const Lines := preload("res://tests/unit/test_rail_lines.gd")
const Planner := preload("res://tests/unit/test_railway_planner.gd")


func after_each() -> void:
	MapScale.reset()


static func _solved(ground: Callable, buildings: BuildingFootprints = null) -> RailwayPlanner:
	var planner := RailwayPlanner.new(Lines.rail_grid(Lines.straight()), ground)
	planner.buildings = buildings
	planner.solve()
	return planner


## The sample of the deepest cutting (`way` -1) or the highest embankment (1).
static func _extreme(track: RailwayPlanner.Track, way: float) -> int:
	var best := 0
	for k in track.points.size():
		if (
			(track.height[k] - track.ground[k]) * way
			> (track.height[best] - track.ground[best]) * way
		):
			best = k
	return best


static func _house(ring: PackedVector2Array) -> BuildingFootprints:
	var made := BuildingGeometry.new()
	made.ids = PackedInt64Array([7])
	made.points = ring
	for column: StringName in [
		&"types", &"flags", &"levels", &"materials", &"roof_shapes", &"roof_materials"
	]:
		made.set(column, PackedByteArray([0]))
	made.heights_dm = PackedInt32Array([60])
	made.roof_colours = PackedInt32Array([0])
	made.ring_sizes = PackedInt32Array([ring.size()])
	made.ring_counts = PackedInt32Array([1])
	return BuildingFootprints.new(made)


func test_plants_keep_off_the_slopes_of_cuttings_and_embankments() -> void:
	var planner := _solved(Planner.waves)
	var track := planner.tracks[0]
	var mpu := MapScale.metres_per_unit
	var plan := planner.footprints()
	var area := Rect2(-7, -2, 14, 4)
	var bare := VegetationMasks.build(area, {"grid": planner._grid})
	var with := VegetationMasks.build(area, {"grid": planner._grid, "footprints": plan})
	for way: float in [-1.0, 1.0]:
		var k := _extreme(track, way)
		var high := absf(track.height[k] - track.ground[k])
		assert_true(high > 3.0, "%f m" % high)
		for side: float in [-1.0, 1.0]:
			var out := track.normals[k] * side
			var slope := (track.points[k] + out * (track.half[k] + high * 1.5 - 0.5)) / mpu
			var beyond := (track.points[k] + out * (track.half[k] + high * 1.5 + 6.0)) / mpu
			assert_true(bare.habitat_at(slope.x, slope.y) != VegetationMasks.Habitat.KEEP_OFF)
			assert_eq(
				with.habitat_at(slope.x, slope.y),
				VegetationMasks.Habitat.KEEP_OFF,
				"way %s side %s high %s half %s" % [way, side, high, track.half[k]]
			)
			assert_true(with.habitat_at(beyond.x, beyond.y) != VegetationMasks.Habitat.KEEP_OFF)


func test_level_track_has_no_footprint() -> void:
	assert_eq((_solved(Planner.flat).footprints()["lines"] as Array).size(), 0)


func test_the_slope_gives_way_to_a_house() -> void:
	var free := _solved(Planner.waves)
	var k := _extreme(free.tracks[0], -1.0)
	var at := free.tracks[0].points[k]
	var out := free.tracks[0].normals[k]
	var along := out.orthogonal()
	var near := free.tracks[0].half[k] + 2.0
	var ring := PackedVector2Array(
		[
			at + out * near - along * 6.0,
			at + out * near + along * 6.0,
			at + out * (near + 10.0) + along * 6.0,
			at + out * (near + 10.0) - along * 6.0,
		]
	)
	var house := _house(ring)
	assert_eq(house.count(), 1)
	var planner := _solved(Planner.waves, house)
	assert_eq(planner.in_the_way, PackedInt32Array([0]))
	assert_eq(free.in_the_way.size(), 0)
	var mpu := MapScale.metres_per_unit
	var plan := planner.footprints()
	for n in (plan["lines"] as Array).size():
		var line: PackedVector2Array = plan["lines"][n]
		var half: PackedFloat32Array = plan["half_widths"][n]
		for j in range(1, line.size()):
			var reach := maxf(half[j - 1], half[j]) * mpu - RailwayEarthworks.PLANT_MARGIN_M
			for p in ring:
				var on := Geometry2D.get_closest_point_to_segment(
					p, line[j - 1] * mpu, line[j] * mpu
				)
				assert_true(on.distance_to(p) > reach, "the slopes end before the house")
	# The far side keeps its slope, and the drawn cutting ends before the house.
	var track := planner.tracks[0]
	var sections := RailwayMesh.sections_of(planner, track, PackedInt32Array([k]))
	var reaches := [sections.reach[0], sections.reach[1]]
	assert_true(reaches[1] < near and reaches[1] > track.half[k], "%s" % [reaches])
	assert_true(reaches[0] > near + 2.0, "%s" % [reaches])


## A road bridge over a railway in an embankment-free plain: the deck clears the rails, the track
## keeps its height, and the approaches rise to the deck.
func test_a_road_bridge_rises_over_the_rails() -> void:
	var roads := RoadGeometry.new()
	Elevation.add_run(
		roads,
		PackedVector2Array([Vector2(20, -15), Vector2(20, 15)]),
		3,
		RoadGeometry.FLAG_BRIDGE,
		1
	)
	Elevation.add_run(roads, PackedVector2Array([Vector2(20, -300), Vector2(20, -15)]), 3)
	Elevation.add_run(roads, PackedVector2Array([Vector2(20, 15), Vector2(20, 300)]), 3)
	var grid := Lines.rail_grid(Lines.straight())
	grid.set_roads(roads)
	var planner := _over(grid, true)
	var widths := Elevation.widths(roads)
	var solved := RoadElevation.solve(
		roads,
		Elevation.courses(roads),
		Planner.flat,
		widths[0],
		widths[1],
		Callable(),
		Callable(),
		planner.under_course
	)
	assert_eq(solved.crossings.size(), 1)
	assert_eq(solved.crossings[0]["lower"], RoadElevation.RAIL)
	var clear := RoadElevation.CLEARANCE_M + RoadElevation.DECK_M
	assert_true(absf(solved.profile(0).height_at(15.0) - 20.0 - clear) < 0.05)
	for run: int in [1, 2]:
		assert_true(solved.profile(run) != null, "approach %d rises" % run)
	assert_eq(planner.tracks[0].decks.size(), 0)
	# Without the railway nothing lifts it.
	assert_true(Elevation.solve(roads, Planner.flat).is_empty())


## Under a road bridge the track runs through its cutting; crossed at grade it would climb out.
func test_the_track_keeps_its_height_under_a_road_bridge() -> void:
	var free := _solved(Planner.waves).tracks[0]
	var k := _extreme(free, -1.0)
	var x := free.points[k].x
	var roads := RoadGeometry.new()
	Elevation.add_run(
		roads, PackedVector2Array([Vector2(x, -90), Vector2(x, 90)]), 3, RoadGeometry.FLAG_BRIDGE, 1
	)
	var grid := Lines.rail_grid(Lines.straight())
	grid.set_roads(roads)
	var cut := [0.0, 0.0]
	for rises: bool in [true, false]:
		var track := _over(grid, rises, Planner.waves).tracks[0]
		var j := track.along.bsearch(free.along[k])
		cut[int(rises)] = track.ground[j] - track.height[j]
	assert_true(cut[1] > 3.0 and cut[0] < 0.5, "%s" % [cut])


static func _over(grid: HexGrid, rises: bool, ground := Planner.flat) -> RailwayPlanner:
	var all := func(_rect: Rect2) -> PackedInt32Array:
		return PackedInt32Array(range(grid.roads().run_count()))
	var up := func(_run: int) -> bool: return rises
	var planner := RailwayPlanner.new(grid, ground, null, all, up)
	planner.solve()
	return planner
