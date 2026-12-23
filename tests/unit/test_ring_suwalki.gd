extends TestCase
## TASK-204 on the Suwalki map under the `true` preset (HIGH): the map edge is no raised step of
## hexes, the ring follows the theatre layer's real DEM, land cover and colour cover the whole
## ring, one height raster carries the ring ground, the ring trees and the ring shell, the ring
## trees are the GPU forest over the tree band (no CPU ring scatter), the ring is split for
## culling and its shell stays cheap.

static var _view: MapView
static var _grid: HexGrid


func before_all() -> void:
	_grid = ImportedMap.find(Scenario.SUWALKI_MAP_ID).to_grid()
	_view = MapView.new()
	_view._ready()
	_view.quality = GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	_view.land_cover = BattleCover.for_battle(null, "suwalki_battle", 1, _grid)
	_view.satellite = BattleCover.colour_for_battle(null, "suwalki_battle", 1)
	_view.theatre = BattleCover.theatre_for_battle(null, "suwalki_battle", 1)
	_view.build(_grid)


func after_all() -> void:
	_view.free()
	_view = null
	VisualScale.reset()


func _surface() -> RingSurface:
	return _view.surface() as RingSurface


## The land border tiles of the highest and the lowest elevation.
func _extreme_border_tiles() -> Array[Vector2i]:
	var hi := Vector2i.ZERO
	var lo := Vector2i.ZERO
	var hv := -INF
	var lv := INF
	for c in _grid.coords():
		if _grid.get_terrain(c) == Terrain.Type.WATER:
			continue
		var border := false
		for n in Hex.neighbors(c):
			border = border or not _grid.has_tile(n)
		if not border:
			continue
		if _grid.elevation(c) > hv:
			hv = _grid.elevation(c)
			hi = c
		if _grid.elevation(c) < lv:
			lv = _grid.elevation(c)
			lo = c
	return [hi, lo]


## The direction from tile `c` straight out of the map (towards its off-map neighbour).
func _outwards(c: Vector2i) -> Vector2:
	var w := Hex.to_world(c, 1.0)
	for n in Hex.neighbors(c):
		if not _grid.has_tile(n):
			var o := Hex.to_world(n, 1.0)
			return Vector2(o.x - w.x, o.z - w.z).normalized()
	return Vector2.RIGHT


func _h(p: Vector2) -> float:
	return _view.visible_ground_height(p.x, p.y)


func test_surface_is_the_ring_surface_with_a_real_dem() -> void:
	assert_true(_view.surface() is RingSurface, "RingSurface under the true preset")
	assert_true(_view.theatre != null, "the Suwalki theatre layer holds the map")
	var outer := _view._backdrop.outer_rect()
	assert_true(_surface().is_real(outer.position.x + 0.5, outer.position.y + 0.5), "corner real")
	assert_true(_surface().is_real(outer.end.x - 0.5, outer.end.y - 0.5), "corner real")


## Across the hex edge of the highest and the lowest border tile, and across the seam of the
## playable mesh and the ring: no step, the slope carries on.
func test_no_raised_step_at_the_border() -> void:
	for c in _extreme_border_tiles():
		var w := Hex.to_world(c, 1.0)
		var out := _outwards(c)
		var edge := Vector2(w.x, w.z) + out * Hex.SQRT3 * 0.5
		var step := absf(_h(edge + out * 0.125) - _h(edge - out * 0.125))
		assert_true(step <= 0.1, "tile %s: step %.3f at its hex edge" % [c, step])
		var slope_in := (_h(edge) - _h(edge - out)) / 1.0
		var slope_out := (_h(edge + out) - _h(edge)) / 1.0
		assert_true(
			absf(slope_in - slope_out) <= 0.15,
			"tile %s: slope %.3f in, %.3f out" % [c, slope_in, slope_out]
		)
		# The seam of the playable mesh (the lattice edge) on the same line.
		var lattice := _view._lattice.rect()
		var t := INF
		for k in 2:
			if absf(out[k]) > 1e-3:
				var bound := lattice.end[k] if out[k] > 0.0 else lattice.position[k]
				t = minf(t, (bound - w[k * 2]) / out[k])
		var seam := Vector2(w.x, w.z) + out * t
		var last := _view.mesh_height_at(seam.x - out.x * 0.01, seam.y - out.y * 0.01)
		var first := _view._backdrop.mesh_height_at(seam.x + out.x * 0.01, seam.y + out.y * 0.01)
		assert_true(absf(last - first) <= 0.1, "tile %s: seam step %.3f" % [c, last - first])
		var seam_in := _h(seam) - _h(seam - out)
		var seam_out := _h(seam + out) - _h(seam)
		assert_true(
			absf(seam_in - seam_out) <= 0.15,
			"tile %s: seam slope %.3f in, %.3f out" % [c, seam_in, seam_out]
		)


## Within 2 units of the playable mesh the ring is the real DEM (the theatre layer's metres on
## the map's relief scale), never the border height repeated. Points where the off-map water
## shapes the ground (TASK-226b: a lake bed or a river bank within a ring mesh cell) are skipped.
func test_ring_follows_the_real_dem() -> void:
	var vertical := WaterTerrain.vertical_of(_grid, MapScale.metres_per_unit)
	var lattice := _view._lattice.rect()
	var outer := _view._backdrop.outer_rect()
	var points: Array[Vector2] = []
	for k in 10:
		var t := (k + 0.5) / 10.0
		points.append(Vector2(lattice.end.x + 1.5, lerpf(lattice.position.y, lattice.end.y, t)))
		points.append(Vector2(lerpf(outer.position.x, outer.end.x, t), outer.position.y + 6.0))
	var worst := 0.0
	var shaped := 0
	for p in points:
		var metres := _view.theatre.metres_at(p.x, p.y)
		assert_false(is_nan(metres), "DEM at %s" % p)
		if _water_shapes(p):
			shaped += 1
			continue
		var dem := metres * vertical.x + vertical.y
		worst = maxf(worst, absf(_view._backdrop.mesh_height_at(p.x, p.y) - dem))
	assert_true(shaped <= points.size() / 4, "%d of %d points on water" % [shaped, points.size()])
	assert_true(worst <= 0.1, "ring vs DEM: worst %.3f" % worst)


## Whether the water shapes the ground within a ring mesh cell of world point `p`.
func _water_shapes(p: Vector2) -> bool:
	var water := _surface().water
	var cell := _view._backdrop.step()
	for d: Vector2 in [
		Vector2.ZERO,
		Vector2(cell.x, 0.0),
		Vector2(-cell.x, 0.0),
		Vector2(0.0, cell.y),
		Vector2(0.0, -cell.y)
	]:
		var m := (p + d) * water.metres_per_unit
		if absf(water.height_m(m) - water.base_m(m)) > 0.01:
			return true
	return false


## The height along the border hexes' edges follows the triangulated DEM (no hex plateaus).
func test_border_outline_follows_the_landscape() -> void:
	var total := 0.0
	var count := 0
	for c in _grid.coords():
		var border := false
		for n in Hex.neighbors(c):
			border = border or not _grid.has_tile(n)
		if not border or _grid.get_terrain(c) == Terrain.Type.WATER:
			continue
		var w := Hex.to_world(c, 1.0)
		var out := _outwards(c)
		for s in [0.2, 0.6, 1.0, 1.4]:
			var p := Vector2(w.x, w.z) + out * float(s)
			var d := _h(p) - _surface().dem_height(p.x, p.y)
			total += d * d
			count += 1
	var rms := sqrt(total / maxi(count, 1))
	assert_true(count > 100, "%d samples" % count)
	assert_true(rms <= 0.1, "RMS vs triangulated DEM %.3f" % rms)


## The land-cover raster (and the satellite colour) reach past the ring on all four sides.
func test_cover_and_colour_cover_the_ring() -> void:
	var outer := _view._backdrop.outer_rect()
	assert_true(_view.land_cover.world_rect().encloses(outer), "cover over the ring")
	assert_true(_view.satellite.rect.encloses(outer), "colour over the ring")
	var types := _view._backdrop_types
	for corner: Vector2 in [
		outer.position + Vector2(0.1, 0.1),
		Vector2(outer.end.x - 0.1, outer.position.y + 0.1),
		Vector2(outer.position.x + 0.1, outer.end.y - 0.1),
		outer.end - Vector2(0.1, 0.1)
	]:
		var shares := types.shares_at(corner.x, corner.y, 0, 0)
		assert_eq(shares.size(), 1, "raster data at %s" % corner)
		assert_eq(shares, {_view._look.terrain_at(corner.x, corner.y): 1.0})


## The ring ground mesh, the ring trees' ground and the ring shell read one height raster.
func test_one_ring_height_raster() -> void:
	var ground := _view._vegetation.forest.ground()
	var outer := _view._backdrop.outer_rect()
	var lattice := _view._lattice.rect()
	var ring_vertices := {}
	for piece: MeshInstance3D in _view._tiles_root.get_node("Backdrop").get_children():
		for v: Vector3 in piece.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			ring_vertices[Vector2(snappedf(v.x, 0.001), snappedf(v.z, 0.001))] = v.y
	var shell_ground := {}
	var lift := ForestShell.lift_units()
	for piece: MeshInstance3D in _view._tiles_root.get_node(ForestShell.RING_NODE).get_children():
		var arrays := piece.mesh.surface_get_arrays(0)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for k in vertices.size():
			var key := Vector2(snappedf(vertices[k].x, 0.001), snappedf(vertices[k].z, 0.001))
			shell_ground[key] = vertices[k].y - lift * colors[k].r
	var checked := 0
	for key: Vector2 in shell_ground:
		if checked >= 20 or lattice.grow(0.6).has_point(key) or not ring_vertices.has(key):
			continue
		if not _view._vegetation.forest.fill().area.has_point(key):
			continue  # the trees' ground covers the tree band only
		var i := roundi((key.x - ground.origin.x) / TerrainLattice.STEP)
		var j := roundi((key.y - ground.origin.y) / TerrainLattice.STEP)
		var tree := ground.vertex_height(i, j)
		var mesh: float = ring_vertices[key]
		assert_true(absf(mesh - shell_ground[key]) <= 1e-4, "shell at %s" % key)
		assert_true(absf(mesh - tree) <= 1e-4, "trees at %s: %f vs %f" % [key, tree, mesh])
		assert_true(outer.has_point(key))
		checked += 1
	assert_eq(checked, 20, "ring points checked")


## No CPU-planned ring scatter; the ring trees are the GPU forest over the tree band: the band is
## measured from the clamped camera target (inside the hexes), no impostor chunk lies beyond it, and
## every ring forest point beyond it is farther from any clamped target than the shell's fade-in.
func test_ring_trees_are_the_gpu_forest_over_the_tree_band() -> void:
	var forest := _view._vegetation.forest
	var band := forest.fill().area
	var lattice := _view._lattice.rect()
	assert_eq(band, MapBackdrop.forest_band(lattice, _view.quality), "the forest covers the band")
	assert_true(band.size.x < _view._backdrop.outer_rect().size.x - 4.0, "narrower than the ring")
	for chunk: Vector2i in forest._forest_chunks:
		var rect := ForestField._chunk_rect(chunk, ForestField.IMPOSTOR_CHUNK)
		assert_true(band.grow(ForestField.IMPOSTOR_CHUNK).encloses(rect), "chunk %s" % chunk)
	var centers: Array[Vector3] = []
	for c in _grid.coords():
		centers.append(Hex.to_world(c, 1.0))
	var targets := CameraMath.map_bounds(centers, 1.0).grow(-CameraRig.CLAMP_MARGIN)
	var shell := _view._tiles_root.get_node(ForestShell.RING_NODE).get_child(0) as MeshInstance3D
	var fade: Vector2 = (shell.mesh.surface_get_material(0) as ShaderMaterial).get_shader_parameter(
		&"near_fade"
	)
	var reach := ForestField.impostor_reach(LookPreset.vegetation())
	var outer := _view._backdrop.outer_rect()
	for k in 400:
		var p := (
			outer.position + outer.size * Vector2(fmod(k * 0.6180339, 1.0), fmod(k * 0.381966, 1.0))
		)
		if band.has_point(p):
			continue
		var gap := (
			Vector2(
				maxf(maxf(targets.position.x - p.x, p.x - targets.end.x), 0.0),
				maxf(maxf(targets.position.y - p.y, p.y - targets.end.y), 0.0)
			)
			. length()
		)
		assert_true(gap >= reach, "%s beyond the band is %.2f from a target" % [p, gap])
		assert_true(gap >= fade.y, "%s: the shell is fully in there" % p)


## Trees per forest area in the ring next to the border equal the map's next to it (±15 %).
func test_ring_tree_density_matches_the_map() -> void:
	var fill := _view._vegetation.forest.fill()
	var lattice := _view._lattice.rect()
	var inside := 0
	var outside := 0
	var inside_area := 0
	var outside_area := 0
	for strip: Array in [
		[Rect2(lattice.end.x - 2.0, lattice.position.y, 2.0, lattice.size.y), true],
		[Rect2(lattice.end.x, lattice.position.y, 2.0, lattice.size.y), false],
		[Rect2(lattice.position.x, lattice.end.y - 2.0, lattice.size.x, 2.0), true],
		[Rect2(lattice.position.x, lattice.end.y, lattice.size.x, 2.0), false],
	]:
		var rect: Rect2 = strip[0]
		var trees := fill.plan_rect(rect).size()
		var area := 0
		var step := 1.0 / 16.0
		for j in roundi(rect.size.y / step):
			for i in roundi(rect.size.x / step):
				if fill.mask_allows(
					rect.position.x + (i + 0.5) * step, rect.position.y + (j + 0.5) * step
				):
					area += 1
		if strip[1]:
			inside += trees
			inside_area += area
		else:
			outside += trees
			outside_area += area
	assert_true(inside_area > 1000 and outside_area > 1000, "forest on both sides")
	var ratio := (float(outside) / outside_area) / (float(inside) / inside_area)
	assert_true(absf(ratio - 1.0) <= 0.15, "ring / map density %.3f" % ratio)


## Every ring forest cell (a ForestShell.RING_STEP cell with forest at a corner) has its shell
## cell: the shell covers the ring forest beyond the impostors, with no gap at the sector seams.
func test_ring_forest_is_covered_by_the_shell() -> void:
	var vertices := {}
	for piece: MeshInstance3D in _view._tiles_root.get_node(ForestShell.RING_NODE).get_children():
		for v: Vector3 in piece.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			vertices[Vector2(snappedf(v.x, 0.001), snappedf(v.z, 0.001))] = true
	var types := _view._backdrop_types
	var lattice := _view._lattice.rect()
	var outer := _view._backdrop.outer_rect()
	var step := ForestShell.RING_STEP
	var missing := 0
	var forest := 0
	for j in roundi(outer.size.y / step):
		for i in roundi(outer.size.x / step):
			var corner := outer.position + Vector2(i, j) * step
			if lattice.has_point(corner + Vector2.ONE * step * 0.5):
				continue
			var wooded := false
			for k in 4:
				var p := corner + Vector2(k % 2, k / 2) * step
				wooded = wooded or types.forest_at_point(p.x, p.y, lattice) >= 0.5
			if not wooded:
				continue
			forest += 1
			for k in 4:
				var p := corner + Vector2(k % 2, k / 2) * step
				if not vertices.has(Vector2(snappedf(p.x, 0.001), snappedf(p.y, 0.001))):
					missing += 1
					break
	assert_true(forest > 500, "%d ring forest cells" % forest)
	assert_eq(missing, 0, "ring forest cells without shell")


## Every ring forest cell across the tree band's edge is drawn by impostors (inside the band, on
## the stand mask) or the ring shell; beyond the band only by the shell.
func test_ring_forest_is_covered_by_impostors_or_shell() -> void:
	var vertices := {}
	for piece: MeshInstance3D in _view._tiles_root.get_node(ForestShell.RING_NODE).get_children():
		for v: Vector3 in piece.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			vertices[Vector2(snappedf(v.x, 0.001), snappedf(v.z, 0.001))] = true
	var fill := _view._vegetation.forest.fill()
	var band := fill.area
	var lattice := _view._lattice.rect()
	var types := _view._backdrop_types
	var step := ForestShell.RING_STEP
	var checked := 0
	var missing := 0
	var beyond_missing := 0
	for side in 4:
		for k in 120:
			var along := (k + 0.5) / 120.0
			for depth in [-1.25, -0.75, -0.25, 0.25, 0.75, 1.25]:
				var p := _band_edge_point(band, side, along, depth)
				if lattice.has_point(p) or types.forest_at_point(p.x, p.y, lattice) < 0.99:
					continue
				var origin := _view._backdrop.outer_rect().position
				var corner := origin + ((p - origin) / step).floor() * step
				var shell := vertices.has(
					Vector2(snappedf(corner.x, 0.001), snappedf(corner.y, 0.001))
				)
				var impostor := band.has_point(p) and fill.mask_allows(p.x, p.y)
				if not band.has_point(p) and not shell:
					beyond_missing += 1
				if not shell and not impostor:
					missing += 1
				checked += 1
	# The shell samples the cover every RING_STEP (72 m): a forest sliver narrower than that between
	# its vertices has no crown (a handful of points on Suwalki); at most 2 %.
	assert_true(missing <= 0.02 * checked, "%d of %d forest points undrawn" % [missing, checked])
	assert_true(beyond_missing <= 0.02 * checked, "%d beyond the band" % beyond_missing)
	assert_true(checked > 50, "%d forest points at the band edge" % checked)


## A point `depth` units outside (negative: inside) side `side` of `band`, `along` of the way.
static func _band_edge_point(band: Rect2, side: int, along: float, depth: float) -> Vector2:
	match side:
		0:
			return Vector2(band.position.x - depth, lerpf(band.position.y, band.end.y, along))
		1:
			return Vector2(band.end.x + depth, lerpf(band.position.y, band.end.y, along))
		2:
			return Vector2(lerpf(band.position.x, band.end.x, along), band.position.y - depth)
	return Vector2(lerpf(band.position.x, band.end.x, along), band.end.y + depth)


## Every ring shell piece stays inside its sector and outside the map shell's rectangle (no
## doubled crowns, no z-fighting).
func test_ring_shell_stays_in_its_sector() -> void:
	var rects := _view._backdrop.sector_rects()
	var lattice := _view._lattice.rect()
	for piece: MeshInstance3D in _view._tiles_root.get_node(ForestShell.RING_NODE).get_children():
		var k := int(String(piece.name).trim_prefix(ForestShell.RING_NODE))
		var sector := rects[k].grow(1e-3)
		for v: Vector3 in piece.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			assert_true(sector.has_point(Vector2(v.x, v.z)), "%s vertex %s" % [piece.name, v])
			assert_false(
				lattice.grow(-1e-3).has_point(Vector2(v.x, v.z)), "inside the map shell: %s" % v
			)


## The ring ground and the ring shell are split for frustum culling; the ring shell is cheap.
func test_ring_is_split_and_its_shell_cheap() -> void:
	var backdrop := _view._tiles_root.get_node("Backdrop")
	assert_eq(backdrop.get_child_count(), 8, "ring ground sectors")
	var ring := _view._tiles_root.get_node(ForestShell.RING_NODE)
	assert_true(ring.get_child_count() >= 4, "ring shell pieces")
	var ring_tris := 0
	for piece: MeshInstance3D in ring.get_children():
		ring_tris += (piece.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
		assert_eq(piece.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var map_shell := _view._tiles_root.get_node(ForestShell.NODE) as MeshInstance3D
	var map_tris := (
		(map_shell.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
	)
	assert_true(
		ring_tris <= 0.25 * map_tris,
		"ring shell %d vs map shell %d" % [ring_tris / 3, map_tris / 3]
	)
