extends TestCase
## LatticeDrape (TASK-266): many points draped on a height function sampled once per lattice vertex,
## on the near mesh's triangles.

const ORIGIN := Vector2(-3.3, 1.7)
const STEP := 0.25


static func _bumpy(x: float, z: float) -> float:
	return sin(x * 3.1) * cos(z * 2.3) + 0.2 * x


static func _plane(x: float, z: float) -> float:
	return 0.4 * x - 0.7 * z + 2.0


static func _points(count: int, seed_value := 7) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out := PackedVector2Array()
	for k in count:
		out.append(Vector2(rng.randf_range(-2.0, 4.0), rng.randf_range(-1.0, 5.0)))
	return out


func test_every_point_lies_on_its_lattice_triangle() -> void:
	var points := _points(500)
	var draped := LatticeDrape.drape(points, _bumpy, ORIGIN, STEP, 0.0, false)
	assert_eq(draped.size(), points.size())
	for k in points.size():
		var want := LatticeDrape.height_at(points[k], _bumpy, ORIGIN, STEP)
		assert_true(absf(draped[k].y - want) < 1e-5, "point %d: %f vs %f" % [k, draped[k].y, want])
		assert_eq(Vector2(draped[k].x, draped[k].z), points[k])


func test_a_plane_is_draped_exactly_and_the_lift_added() -> void:
	var points := _points(300, 3)
	var draped := LatticeDrape.drape(points, _plane, ORIGIN, STEP, 0.05, false)
	for k in points.size():
		var p := points[k]
		assert_true(absf(draped[k].y - (_plane(p.x, p.y) + 0.05)) < 1e-4, "point %d" % k)


func test_lattice_vertices_keep_their_exact_height() -> void:
	var points := PackedVector2Array()
	for i in 5:
		for j in 4:
			points.append(ORIGIN + Vector2(i + 2, j - 1) * STEP)
	var draped := LatticeDrape.drape(points, _bumpy, ORIGIN, STEP, 0.0, false)
	for k in points.size():
		var p := points[k]
		assert_true(absf(draped[k].y - _bumpy(p.x, p.y)) < 1e-4, "vertex %d" % k)


func test_the_triangles_split_as_the_near_mesh() -> void:
	# Cell (0, 0) with heights a = 0, b = 1, c = 2, d = 10: a point past the b-c diagonal reads d.
	var heights := {
		Vector2i(0, 0): 0.0, Vector2i(1, 0): 1.0, Vector2i(0, 1): 2.0, Vector2i(1, 1): 10.0
	}
	var height := func(x: float, z: float) -> float:
		return heights.get(Vector2i(roundi(x), roundi(z)), 0.0)
	var points := PackedVector2Array([Vector2(0.25, 0.25), Vector2(0.75, 0.75)])
	var draped := LatticeDrape.drape(points, height, Vector2.ZERO, 1.0, 0.0, false)
	assert_true(absf(draped[0].y - (0.25 * 1.0 + 0.25 * 2.0)) < 1e-6, "a b c triangle")
	assert_true(absf(draped[1].y - (10.0 + 0.25 * (2.0 - 10.0) + 0.25 * (1.0 - 10.0))) < 1e-6)


func test_threads_give_the_same_result() -> void:
	# More points than one worker block, so several jobs run.
	var points := _points(LatticeDrape.BLOCK * 2 + 100, 11)
	var alone := LatticeDrape.drape(points, _bumpy, ORIGIN, STEP, 0.01, false)
	var pooled := LatticeDrape.drape(points, _bumpy, ORIGIN, STEP, 0.01, true)
	assert_eq(pooled, alone)


func test_each_lattice_vertex_is_sampled_once() -> void:
	var calls := [0]
	var counting := func(x: float, z: float) -> float:
		calls[0] += 1
		return x + z
	# A dense line of points through a few cells.
	var points := PackedVector2Array()
	for k in 1000:
		points.append(Vector2(0.1 + k * 0.001, 0.1))
	LatticeDrape.drape(points, counting, Vector2.ZERO, 0.25, 0.0, false)
	assert_eq(calls[0], LatticeDrape.vertex_count(points, Vector2.ZERO, 0.25))
	assert_eq(calls[0], 12, "five cells in a row share their corners")


func test_no_points_no_work() -> void:
	var draped := LatticeDrape.drape(PackedVector2Array(), _bumpy, ORIGIN, STEP, 0.0, true)
	assert_eq(draped.size(), 0)
