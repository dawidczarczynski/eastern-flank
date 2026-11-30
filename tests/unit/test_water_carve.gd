extends TestCase
## The carved near mesh (TASK-223e playtest 2): WaterTerrain.drawn_height_at lowers the vertices
## beside a river towards its surface (at most carve_max_m) and lifts the bed of a channel too
## narrow for the mesh to the surface, TerrainSurface forwards it, the near terrain uses it for
## every vertex.

static var _grid: HexGrid
static var _surface: TerrainSurface
static var _water: WaterTerrain
static var _near: TerrainNear
static var _lattice: TerrainLattice


func before_all() -> void:
	var map := ImportedMap.find(&"suwalki")
	_grid = map.to_grid()
	MapScale.apply_map_id(&"suwalki")
	_surface = TerrainSurface.new(_grid)
	_surface.prime()
	_water = WaterTerrain.for_grid(_grid, map.metres_per_world_unit())
	_surface.water = _water
	var centers: Array[Vector3] = []
	for c in _grid.coords():
		centers.append(Hex.to_world(c, 1.0))
	_lattice = TerrainLattice.new(CameraMath.map_bounds(centers, 1.0), _surface)
	_near = TerrainNear.new(TerrainChunks.new(_grid, 1.0, _lattice, null), _surface)


func after_all() -> void:
	_grid = null
	_surface = null
	_water = null
	_near = null
	_lattice = null


## Points (world units) on the reaches that lie on the playable map, every ~40 m.
func _reach_points() -> Array[Vector2]:
	var out: Array[Vector2] = []
	var mpu := _water.metres_per_unit
	var rect := _lattice.rect()
	for reach in _water.network.reaches:
		for i in range(0, reach.points.size(), 3):
			var w := reach.points[i] / mpu
			if rect.has_point(w):
				out.append(w)
	return out


## True when `q` and the points `margin` (world units) around it lie on the map: the near mesh's
## vertices there are carved (off the map the ground is drawn as it is).
func _inside_map(q: Vector2, margin: float) -> bool:
	if not _lattice.rect().grow(-margin).has_point(q):
		return false
	for offset in [
		Vector2.ZERO,
		Vector2(margin, 0.0),
		Vector2(-margin, 0.0),
		Vector2(0.0, margin),
		Vector2(0.0, -margin)
	]:
		var w: Vector2 = q + offset
		if not _grid.has_tile(Hex.from_world(Vector3(w.x, 0.0, w.y), TerrainField.HEX_SIZE)):
			return false
	return true


func _cap_y() -> float:
	return _water.settings.carve_max_m * _water.vertical.x


func test_carving_lowers_by_at_most_the_cap_and_raises_only_to_the_water_level() -> void:
	var lowered := 0
	var points := _reach_points()
	assert_true(points.size() > 100, "reach points: %d" % points.size())
	for p in points:
		for offset in [Vector2.ZERO, Vector2(0.03, 0.0), Vector2(0.0, -0.05), Vector2(0.08, 0.08)]:
			var q: Vector2 = p + offset
			var plain := _surface.height_at(q.x, q.y)
			var drawn := _surface.drawn_height_at(q.x, q.y, TerrainNear.STEP)
			if drawn > plain + 1e-6:
				var level := _water.water_level_at(q.x, q.y)
				assert_false(is_nan(level), "raised only in the water")
				assert_true(
					drawn <= level + 0.02 * _water.vertical.x,
					(
						"raised at most to the water level: %.3f m"
						% ((drawn - level) / _water.vertical.x)
					)
				)
			assert_true(plain - drawn <= _cap_y() + 1e-5, "cap holds: %f" % (plain - drawn))
			lowered += 1 if plain - drawn > 1e-5 else 0
	assert_true(lowered > 0, "some vertices beside streams are carved")


## A channel narrower than the mesh can hold (a 2 m ditch between vertices 4.5 m apart) has no bed
## on the near mesh: its triangles would pull a trough several metres wider than the water, and the
## flat water strip would hang over it (playtest: a dark straight strip above the ground). Its
## vertices lie at the water level, so the drawn ground at the strip edge is not below the water.
func test_the_near_mesh_is_not_below_the_water_at_the_edge_of_a_narrow_channel() -> void:
	var mpu := _water.metres_per_unit
	var step_m := TerrainNear.STEP * mpu
	var tol_y := 0.1 * _water.vertical.x
	var checked := 0
	var worst := 0.0
	for reach in _water.network.reaches:
		for i in reach.points.size() - 1:
			var hw := reach.width[i] * 0.5
			if 2.0 * hw >= _water.settings.bed_min_steps * step_m:
				continue
			var p := reach.points[i].lerp(reach.points[i + 1], 0.5)
			var dir := (reach.points[i + 1] - reach.points[i]).normalized()
			var normal := Vector2(-dir.y, dir.x)
			var level := _water.to_world_y(lerpf(reach.surface[i], reach.surface[i + 1], 0.5))
			for sign in [1.0, -1.0]:
				var q: Vector2 = (p + normal * hw * sign) / mpu
				if not _inside_map(q, 2.0 * TerrainNear.STEP):
					continue
				if _water.network.body_at(q * mpu, true) >= 0:
					continue  # a mouth's bay (TASK-229): the lake's bed
				var drawn := _near.surface_height_at(q.x, q.y)
				worst = maxf(worst, (level - drawn) / _water.vertical.x)
				assert_true(
					drawn >= level - tol_y,
					"edge %s: %.2f m below" % [q, (level - drawn) / _water.vertical.x]
				)
				checked += 1
	print("narrow channel edges: %d checked, worst %.2f m below the water" % [checked, worst])
	assert_true(checked > 100, "edges checked: %d" % checked)


func test_a_point_far_from_any_river_is_unchanged() -> void:
	var mpu := _water.metres_per_unit
	var checked := 0
	var rect := _lattice.rect()
	var x := rect.position.x
	while x < rect.end.x:
		var z := rect.position.y
		while z < rect.end.y:
			var near := _water.network.nearest_reach(Vector2(x, z) * mpu, 400.0)
			if near.is_empty():
				assert_eq(
					_surface.drawn_height_at(x, z, TerrainNear.STEP), _surface.height_at(x, z)
				)
				checked += 1
			z += 0.9
		x += 0.9
	assert_true(checked > 20, "points checked: %d" % checked)


func test_the_carve_is_deterministic() -> void:
	for p in _reach_points().slice(0, 40):
		assert_eq(
			_surface.drawn_height_at(p.x, p.y, TerrainNear.STEP),
			_surface.drawn_height_at(p.x, p.y, TerrainNear.STEP)
		)


func test_a_surface_without_water_draws_its_ground() -> void:
	var plain := TerrainSurface.new(_grid)
	plain.prime()
	for p in [Vector2(5.0, 5.0), Vector2(12.3, 7.1), Vector2(20.0, 11.0)]:
		assert_eq(plain.drawn_height_at(p.x, p.y, 0.03), plain.height_at(p.x, p.y))


func test_the_surface_forwards_the_water_carve() -> void:
	var forwarded := 0
	for reach_point in _reach_points():
		var p := reach_point + Vector2(0.03, 0.02)
		var drawn := _surface.drawn_height_at(p.x, p.y, 0.03)
		if drawn != _surface.height_at(p.x, p.y):
			assert_eq(drawn, _water.drawn_height_at(p.x, p.y, 0.03))
			forwarded += 1
	assert_true(forwarded > 0)


## Neighbouring near vertices beside a stream differ by no more than the ground itself does plus
## the cap: no pit or spike (lattice nodes carve like every other vertex).
func test_no_step_between_near_vertices_beside_a_stream_beyond_slope_plus_cap() -> void:
	var cap := _cap_y()
	var worst := 0.0
	var checked := 0
	for p in _reach_points():
		var gi := floori((p.x - _lattice.origin.x) / TerrainNear.STEP)
		var gj := floori((p.y - _lattice.origin.y) / TerrainNear.STEP)
		for dj in range(-3, 4):
			for di in range(-3, 4):
				var a := Vector2i(gi + di, gj + dj)
				for step in [Vector2i(1, 0), Vector2i(0, 1)]:
					var b: Vector2i = a + step
					var plain := absf(
						(
							_surface.height_at(_near.x_of(a.x), _near.z_of(a.y))
							- _surface.height_at(_near.x_of(b.x), _near.z_of(b.y))
						)
					)
					var drawn := absf(_near.raw_height(a.x, a.y) - _near.raw_height(b.x, b.y))
					worst = maxf(worst, drawn - plain)
					checked += 1
					assert_true(drawn <= plain + cap + 1e-5, "step %s-%s" % [a, b])
	print(
		(
			"near carve: %d neighbour pairs, largest step beyond the ground's %.2f m"
			% [checked, worst / _water.vertical.x]
		)
	)


## What stands on the true ground (units at tile centres) next to what is drawn: informational, how
## many tile centres lie where the near mesh is carved by more than 0.3 m.
func test_tile_centres_rarely_lie_in_a_carved_strip() -> void:
	var count := 0
	var floating := 0.0
	for c in _grid.coords():
		var w := Hex.to_world(c, TerrainField.HEX_SIZE)
		var cut := (
			(_surface.height_at(w.x, w.z) - _surface.drawn_height_at(w.x, w.z, TerrainNear.STEP))
			/ _water.vertical.x
		)
		if cut > 0.3:
			count += 1
			floating = maxf(floating, cut)
	print(
		(
			"tile centres in a carved strip (> 0.3 m): %d of %d, worst %.2f m"
			% [count, _grid.coords().size(), floating]
		)
	)
	assert_true(count * 50 < _grid.coords().size(), "units rarely stand in a carved strip")
