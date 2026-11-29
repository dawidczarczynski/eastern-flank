extends TestCase
## One smoothing of the network's lines (TASK-223e playtest 2): reaches and shore rings are
## resampled once so every consumer reads the same smooth line.

static var _water: WaterTerrain


func before_all() -> void:
	var map := ImportedMap.find(&"suwalki")
	var grid := map.to_grid()
	MapScale.apply_map_id(&"suwalki")
	_water = WaterTerrain.for_grid(grid, map.metres_per_world_unit())


func after_all() -> void:
	_water = null


## Largest turn between consecutive edges of `ring` (closed), degrees.
func _max_turn(ring: PackedVector2Array) -> float:
	var worst := 0.0
	var n := ring.size()
	for i in n:
		var a := ring[(i + 1) % n] - ring[i]
		var b := ring[(i + 2) % n] - ring[(i + 1) % n]
		if a.length() > 0.01 and b.length() > 0.01:
			worst = maxf(worst, rad_to_deg(absf(a.angle_to(b))))
	return worst


func test_ring_keeps_its_points_and_loses_the_angles() -> void:
	var ring := PackedVector2Array()
	for i in 12:
		ring.append(Vector2.from_angle(TAU * i / 12.0) * 100.0)
	var smooth := WaterSmoothing.smooth_ring(ring, 8.0, 16)
	assert_true(smooth.size() > 60, "edges are split")
	for corner in ring:
		var nearest := 1e9
		for p in smooth:
			nearest = minf(nearest, p.distance_to(corner))
		assert_true(nearest < 1e-3, "the data points stay on the curve")
	assert_true(_max_turn(smooth) < 10.0, "turn left %.1f degrees" % _max_turn(smooth))
	for p in smooth:
		assert_true(p.length() < 101.0 and p.length() > 95.0, "bounded deviation %.1f" % p.length())


func test_short_edges_are_left_alone() -> void:
	var tri := PackedVector2Array([Vector2(0, 0), Vector2(1.5, 0), Vector2(0, 1.5)])
	assert_eq(WaterSmoothing.smooth_ring(tri, 8.0, 16).size(), 3)


func test_reaches_are_dense_and_keep_their_profile() -> void:
	for reach in _water.network.reaches:
		var n := reach.points.size()
		assert_eq(reach.along.size(), n)
		assert_eq(reach.surface.size(), n)
		assert_eq(reach.width.size(), n)
		assert_eq(reach.cut_bank_left.size(), n)
		for i in range(1, n):
			assert_true(reach.surface[i] <= reach.surface[i - 1] + 1e-4, "surface never rises")
			assert_true(reach.along[i] > reach.along[i - 1], "along ascends")


func test_lake_rings_are_round() -> void:
	var sharp := 0
	var total := 0
	for body in _water.network.bodies:
		for ring in body.rings:
			var n := ring.size()
			for i in n:
				var a := ring[(i + 1) % n] - ring[i]
				var b := ring[(i + 2) % n] - ring[(i + 1) % n]
				if a.length() > 0.01 and b.length() > 0.01:
					total += 1
					if rad_to_deg(absf(a.angle_to(b))) > 30.0:
						sharp += 1
	print("sharp ring vertices ", sharp, " of ", total)
	assert_true(
		sharp * 12 < total, "%d of %d ring vertices turn more than 30 degrees" % [sharp, total]
	)
