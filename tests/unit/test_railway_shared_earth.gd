extends TestCase
## Two real tracks in one cutting or on one embankment (TASK-309, RailwaySharedEarth): the ground
## between them lies at the height of the beds, outside it slopes to the terrain as ever.

const Geometry := preload("res://tests/unit/test_rail_geometry.gd")
const Lines := preload("res://tests/unit/test_rail_lines.gd")
const Planner := preload("res://tests/unit/test_railway_planner.gd")
const MAIN := RailStyle.Kind.MAIN


func after_each() -> void:
	MapScale.reset()


static func _solved(runs: Array) -> RailwayPlanner:
	var grid := Lines.rail_grid(Lines.straight())
	grid.set_rails(Geometry.rails(runs))
	var planner := RailwayPlanner.new(grid, Planner.waves)
	planner.solve()
	return planner


static func _pair(apart: float) -> RailwayPlanner:
	return _solved(
		[
			[1, 0, [Vector2(-1200, 0), Vector2(1200, 0)], MAIN, 1, 0],
			[2, 0, [Vector2(-1200, apart), Vector2(1200, apart)], MAIN, 1, 0],
		]
	)


static func _over(track: RailwayPlanner.Track, k: int) -> float:
	return track.height[k] - track.ground[k]


static func _height_at(track: RailwayPlanner.Track, x: float) -> float:
	for k in range(1, track.points.size()):
		var a := track.points[k - 1].x
		var b := track.points[k].x
		if (x - a) * (x - b) <= 0.0 and absf(b - a) > 0.01:
			return lerpf(track.height[k - 1], track.height[k], (x - a) / (b - a))
	return track.height[-1] if x > 0.0 else track.height[0]


static func _all(track: RailwayPlanner.Track) -> PackedInt32Array:
	return PackedInt32Array(range(track.points.size()))


func test_between_two_tracks_the_ground_lies_at_the_beds() -> void:
	for apart: float in [8.5, 12.0, 16.0, 20.0]:
		var planner := _pair(apart)
		var seen := {-1.0: 0, 1.0: 0}
		for t in 2:
			var track := planner.tracks[t]
			# Track 1 lies at z = 0 and the other to its right (+z) or, for track 2, to its left.
			var inner := (
				1 if track.normals[0].y * (1.0 if track.points[0].y < 1.0 else -1.0) > 0 else 0
			)
			var sections := RailwayMesh.sections_of(planner, track, _all(track))
			for k in track.points.size():
				var over := _over(track, k)
				# Deep enough that the two slopes would run into each other.
				if absf(over) * 2.0 * planner.styles.slope < apart - 2.0 * track.half[k] + 0.1:
					continue
				if absf(over) < RailwaySharedEarth.LEAST_M:
					continue
				seen[signf(over)] += 1
				var i := sections.slot[k] + inner
				if sections.beside[i] == 1:
					continue
				assert_eq(sections.shared[i], 1, "%f m apart at %s" % [apart, track.points[k]])
				assert_true(absf(sections.toe[i].y - track.height[k]) < 0.3, "level with the beds")
				var middle := track.half[k] + (apart - 2.0 * track.half[k]) * 0.5
				assert_true(absf(sections.reach[i] - middle) < 0.5, "as far as the middle")
		# The wider the gap, the fewer places are deep (high) enough for it.
		assert_true(int(seen[-1.0]) + int(seen[1.0]) > 1, "%f m: %s" % [apart, seen])
		if apart < 16.0:
			assert_true(seen[-1.0] > 3 and seen[1.0] > 3, "%f m: %s" % [apart, seen])


func test_the_outer_slopes_still_reach_the_terrain() -> void:
	var planner := _pair(12.0)
	var alone := _solved([[1, 0, [Vector2(-1200, 0), Vector2(1200, 0)], MAIN, 1, 0]])
	var track := planner.tracks[0]
	var free := alone.tracks[0]
	var outer := 0 if track.normals[0].y * (1.0 if track.points[0].y < 1.0 else -1.0) > 0 else 1
	var sections := RailwayMesh.sections_of(planner, track, _all(track))
	var checked := 0
	for k in track.points.size():
		var over := absf(_over(track, k))
		if over < 1.0:
			continue
		checked += 1
		var i := sections.slot[k] + outer
		assert_eq(sections.shared[i], 0)
		assert_true(sections.reach[i] > track.half[k] + over * planner.styles.slope * 0.45)
	assert_true(checked > 6)
	assert_true(free.meet.is_empty(), "a track alone shares nothing")


func test_tracks_that_part_get_their_own_slopes_little_by_little() -> void:
	# The second track turns away from the first inside the cutting at x = 700.
	var planner := _solved(
		[
			[1, 0, [Vector2(-1200, 0), Vector2(1200, 0)], MAIN, 1, 0],
			[2, 0, [Vector2(500, 6), Vector2(640, 8), Vector2(1100, 60)], MAIN, 1, 0],
		]
	)
	var track := planner.tracks[0]
	assert_false(track.meet.is_empty())
	var before := -1.0
	var kinds := {}
	for k in track.points.size():
		for side in 2:
			if not track.meets(k, side):
				continue
			var meet := track.meet[2 * k + side]
			var rise := (meet.y - track.height[k]) / maxf(meet.z - track.height[k], 0.1)
			kinds[0 if rise < 0.1 else (1 if rise < 0.9 else 2)] = true
			if before >= 0.0 and track.points[k].x > 640.0:
				assert_true(absf(rise - before) < 0.6, "%f after %f" % [rise, before])
			before = rise
	assert_true(kinds.has(0) and kinds.has(1), "level first, then rising: %s" % kinds)


func test_far_apart_tracks_keep_their_slopes() -> void:
	assert_true(_pair(60.0).tracks[0].meet.is_empty())


func test_a_branch_in_the_bed_of_its_trunk_has_no_slope_over_the_next_track() -> void:
	# Track 3 leaves track 1 at x = 695, in the cutting, towards track 2 beside it.
	var planner := _solved(
		[
			[1, 0, [Vector2(-1200, 0), Vector2(1200, 0)], MAIN, 1, 0],
			[2, 0, [Vector2(-1200, 5), Vector2(1200, 5)], MAIN, 1, 0],
			[3, 0, [Vector2(695, 0), Vector2(795, -8), Vector2(895, -30)], MAIN, 1, 0],
		]
	)
	var branch: RailwayPlanner.Track = null
	for track in planner.tracks:
		if track.along[-1] < 400.0:
			branch = track
	var side := 1 if branch.normals[0].y > 0.0 else 0
	assert_true(absf(_over(branch, 0)) > 1.0, "in the cutting")
	assert_eq((branch.beside[0] >> side) & 1, 1)


func test_no_wall_stands_between_the_tracks_where_one_ends() -> void:
	var planner := _solved(
		[
			[1, 0, [Vector2(-1200, 0), Vector2(1200, 0)], MAIN, 1, 0],
			[2, 0, [Vector2(-1200, 9), Vector2(710, 9)], MAIN, 1, 0],
		]
	)
	var slope := planner.styles.slope
	var seen := 0
	for t in 2:
		var track := planner.tracks[t]
		var other := planner.tracks[1 - t]
		for k in track.points.size():
			for side in 2:
				if track.points[k].x < 600.0 or not track.meets(k, side):
					continue
				seen += 1
				var meet := track.meet[2 * k + side]
				var beds := (track.height[k] + _height_at(other, track.points[k].x)) * 0.5
				assert_true(
					absf(meet.y - beds) <= meet.x / slope + 0.1, "%s, beds %f" % [meet, beds]
				)
	assert_true(seen > 4, "%d places" % seen)
