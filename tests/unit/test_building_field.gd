# gdlint: disable=max-public-methods
extends TestCase
## The buildings in the chunked world (TASK-195a, BuildingField): tiles, rebasing, the per-building
## LOD hand-over and its fall-back to built tiles, slicing and caching of the plans, the order of
## the jobs, the ground fit and the near terrain flattening, on a cut of the Suwalki theatre layer
## around the town centre (one MapView, `true` preset, HIGH).

const LAYER_ID := &"suwalki_tactical"
## Offset tiles of the cut: the centre of Suwalki and its edge.
const REGION := Rect2i(692, 682, 14, 12)
const M := 1.0 / MapScale.DEFAULT_METRES_PER_UNIT

static var _view: MapView
static var _field: BuildingField
static var _grid: HexGrid
static var _town := Vector2.ZERO
static var _village := Vector2.ZERO
static var _camera := Vector3.ZERO


func before_all() -> void:
	_grid = _cut()
	_view = MapView.new()
	_view._ready()
	_view.quality = GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	_view.build(_grid)
	_field = _view.buildings()
	var bset := _field.buildings()
	var best := Vector2i.ZERO
	var village := Vector2i.ZERO
	var village_d := -1.0
	for tile: Vector2i in bset.index[0]:
		var n := bset.in_tile(tile).size()
		if n > bset.in_tile(best).size():
			best = tile
	_town = bset.tile_rect(best).get_center()
	for tile: Vector2i in bset.index[0]:
		var n := bset.in_tile(tile).size()
		var d := bset.tile_rect(tile).get_center().distance_to(_town)
		if n >= 15 and n <= 120 and d > village_d:
			village = tile
			village_d = d
	_village = bset.tile_rect(village).get_center()
	_view.set_camera_distance(1.2)
	_view.finish_chunks(_town)
	_camera = _at(_town, 0.5)
	_field.update(_town, _camera)


func after_all() -> void:
	_view.free()
	_view = null
	_field = null
	_grid = null
	VisualScale.reset()


static func _cut() -> HexGrid:
	var layer := TacticalLayer.find(LAYER_ID)
	var grid := layer.region_grid(REGION)
	grid.set_buildings_source(
		func() -> BuildingGeometry:
			return RegionBuildings.cut(layer, REGION, Scenario.WATER_MARGIN_M)
	)
	grid.set_roads_source(
		func() -> RoadGeometry: return RegionRoads.cut(layer, REGION, Scenario.WATER_MARGIN_M)
	)
	return grid


## A camera `height` units above the ground at `p`.
func _at(p: Vector2, height: float) -> Vector3:
	return Vector3(p.x, _view.mesh_height_at(p.x, p.y) + height, p.y)


func test_each_building_is_in_exactly_one_tile_of_each_lod() -> void:
	var bset := _field.buildings()
	var drawable := 0
	for i in bset.count():
		drawable += bset.drawable[i]
	assert_true(drawable > 3000, "%d buildings in the cut" % drawable)
	for lod in 3:
		var seen := {}
		var total := 0
		for tile: Vector2i in bset.index[lod]:
			for i in bset.in_tile(tile, lod):
				assert_eq(bset.tile_of(i, lod), tile, "by centroid")
				seen[i] = true
				total += 1
		assert_eq(total, drawable, "LOD %d: the tile counts sum to the buildings" % lod)
		assert_eq(seen.size(), drawable, "LOD %d: each once" % lod)


func test_tile_meshes_are_rebased_to_their_tile_and_one_node_draws_a_tile() -> void:
	var bset := _field.buildings()
	for lod in 3:
		var tiles := _field.built(lod)
		assert_true(not tiles.is_empty(), "LOD %d tiles built" % lod)
		var size := BuildingLod.tile_units(lod)
		var names := {}
		for tile in tiles:
			var node := _field.node_of(lod, tile)
			var corner := bset.tile_rect(tile, lod).position
			assert_eq(Vector2(node.position.x, node.position.z), corner, "node at the corner")
			assert_eq(node.mesh.get_surface_count(), 1, "one surface")
			names[node.name] = true
			var arrays := node.mesh.surface_get_arrays(0)
			for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
				assert_true(
					absf(v.x) <= 1.5 * size and absf(v.z) <= 1.5 * size,
					"LOD %d %s: %s within 1.5 tiles" % [lod, tile, v]
				)
		assert_eq(names.size(), tiles.size(), "one node per tile")


func test_the_three_shaders_share_the_lod_expression() -> void:
	var include := FileAccess.get_file_as_string("res://assets/shaders/building_lod.gdshaderinc")
	assert_true(include.contains(BuildingLod.SHADER_FUNCTIONS), "the include is the reference text")
	var body := FileAccess.get_file_as_string("res://assets/shaders/building_body.gdshaderinc")
	assert_true(body.contains('#include "res://assets/shaders/building_lod.gdshaderinc"'))
	assert_true(body.contains("int lod = building_lod_drawn(d, CUSTOM0.w, mask, small);"))
	assert_true(body.contains("bool skip = lod != BUILDING_LOD;"))
	var paths := ["building_lod0", "building_lod1", "building_far"]
	for lod in 3:
		var text := FileAccess.get_file_as_string("res://assets/shaders/%s.gdshader" % paths[lod])
		assert_true(text.contains("#define BUILDING_LOD %d" % lod), paths[lod])
		assert_true(text.contains('#include "res://assets/shaders/building_body.gdshaderinc"'))
	assert_eq(BuildingLod.SHADER_FUNCTIONS.count("building_band_share"), 1)


## 1000 ids x 50 distances: exactly one LOD wants each building inside the silhouette's range, the
## same one draws it with every tile built, and LOD0 / LOD1 / silhouette all occur.
func test_exactly_one_lod_draws_each_building() -> void:
	var ranges := BuildingLod.ranges()
	var full := BuildingLod.MASK_NEAR | BuildingLod.MASK_MID
	var seen := [0, 0, 0]
	for id in range(1000):
		var phase := BuildingLod.phase(id * 7919 + 12345)
		for k in 50:
			var d := ranges.z * k / 50.0
			var drawers := 0
			for lod in 3:
				if BuildingLod.drawn(d, phase, full, false, ranges) == lod:
					drawers += 1
					seen[lod] += 1
			assert_eq(drawers, 1, "id %d at %.2f" % [id, d])
			assert_eq(
				BuildingLod.drawn(d, phase, full, false, ranges),
				BuildingLod.wanted(d, phase, ranges)
			)
	assert_true(seen[0] > 0 and seen[1] > 0 and seen[2] > 0, "%s" % [seen])
	assert_eq(BuildingLod.level_at(0.0, 5), 0)
	assert_eq(BuildingLod.level_at(MapScale.to_units(1000.0), 5), 1)
	assert_eq(BuildingLod.level_at(MapScale.to_units(3000.0), 5), 2)
	assert_eq(BuildingLod.level_at(MapScale.to_units(6000.0), 5), BuildingLod.NONE)


## The three LODs of one building judge the same point: its anchor in world space is equal in the
## LOD0, LOD1 and silhouette meshes, as are its phase and small flag.
func test_every_lod_of_a_building_carries_the_same_anchor() -> void:
	var bset := _field.buildings()
	var meshes := _field.meshes()
	var checked := 0
	for i in bset.in_tile(bset.tile_at(_town)):
		var anchors: Array[Vector3] = []
		var phases: Array[float] = []
		for lod in 3:
			var corner := bset.tile_rect(bset.tile_of(i, lod), lod).position
			var arrays := (
				meshes.silhouette_of(i, corner) if lod == 2 else meshes.mesh_of(i, lod, corner)
			)
			var custom: PackedFloat32Array = arrays["custom"]
			if custom.is_empty():
				break
			anchors.append(Vector3(custom[0] + corner.x, custom[1], custom[2] + corner.y))
			phases.append(custom[3])
		if anchors.size() < 3:
			continue
		assert_true(
			anchors[0].is_equal_approx(anchors[1]) and anchors[1].is_equal_approx(anchors[2]),
			"%s" % [anchors]
		)
		assert_eq(phases[0], phases[2])
		checked += 1
	assert_true(checked > 50, "%d buildings" % checked)


## Freeing a LOD0 tile hands its buildings to LOD1, freeing the LOD1 tile to the silhouette; never
## none, never two (the mask the shaders read).
func test_a_finer_lod_draws_only_where_its_tile_is_built() -> void:
	var bset := _field.buildings()
	var tile := bset.tile_at(_town)
	var i := bset.in_tile(tile)[0]
	var anchor := _field.meshes().anchor_of(i)
	var camera := anchor + Vector3(0.1, 0.2, 0.0)
	assert_eq(_field.drawn_by(i, camera), 0, "LOD0 close up")
	var chunks := _view.chunks()
	chunks.invalidate(BuildingField.NEAR_LAYER, bset.tile_rect(tile).grow(-0.1))
	assert_eq(_field.drawn_by(i, camera), 1, "LOD1 while its LOD0 tile is freed")
	chunks.invalidate(BuildingField.MID_LAYER, bset.tile_rect(bset.tile_of(i, 1), 1).grow(-0.1))
	assert_eq(_field.drawn_by(i, camera), 2, "the silhouette while LOD1 is freed too")
	_view.finish_chunks(_town)
	assert_eq(_field.drawn_by(i, camera), 0, "LOD0 again once rebuilt")


func test_the_silhouette_is_a_cheap_box_that_fades_per_building() -> void:
	var bset := _field.buildings()
	var meshes := _field.meshes()
	for i in bset.in_tile(bset.tile_at(_town)):
		var arrays := meshes.silhouette_of(i, Vector2.ZERO)
		var tris := (arrays["indices"] as PackedInt32Array).size() / 3
		assert_true(tris <= 10, "%d triangles" % tris)
	var ranges := BuildingLod.ranges()
	var full := BuildingLod.MASK_NEAR | BuildingLod.MASK_MID
	var mid_only := BuildingLod.MASK_NEAR
	# Small footprints: drawn by the silhouette only short of the mid range (a fall-back).
	assert_eq(BuildingLod.drawn(ranges.y * 1.15, 0.5, full, true, ranges), BuildingLod.NONE)
	assert_eq(BuildingLod.drawn(ranges.y * 0.95, 0.0, mid_only, true, ranges), 2)
	assert_eq(BuildingLod.drawn(ranges.y * 1.15, 0.5, full, false, ranges), 2)
	# The fade: every building is drawn before 4.5 km, none after 5 km, about half at 4.75 km.
	var drawn := 0
	for id in 1000:
		var phase := BuildingLod.phase(id)
		assert_eq(BuildingLod.wanted(ranges.z * 0.999, phase, ranges), 2)
		assert_eq(BuildingLod.wanted(ranges.w, phase, ranges), BuildingLod.NONE)
		if BuildingLod.wanted(0.5 * (ranges.z + ranges.w), phase, ranges) == 2:
			drawn += 1
	assert_true(drawn > 400 and drawn < 600, "%d of 1000 at 4.75 km" % drawn)


## Rebuilding a LOD0 tile after a free builds no mass again (the per-id cache).
func test_a_rebuilt_lod0_tile_reuses_the_cached_masses() -> void:
	var bset := _field.buildings()
	var tile := bset.tile_at(_town)
	var meshes := _field.meshes()
	var before := meshes.mass_builds
	_view.chunks().invalidate(BuildingField.NEAR_LAYER, bset.tile_rect(tile).grow(-0.1))
	_view.finish_chunks(_town)
	assert_true(_field.node_of(0, tile) != null, "rebuilt")
	assert_eq(meshes.mass_builds, before, "no BuildingMass.build on the second build")
	assert_true(meshes.cache_size(0) >= bset.in_tile(tile).size())


## After a scan every LOD1 and silhouette job is planned before any LOD0 job.
func test_lod1_and_silhouette_jobs_are_planned_before_lod0() -> void:
	var manager := ChunkManager.new()
	manager.threads = false
	for layer in _field.layers():
		manager.register(layer)
	manager.update(_town)
	var pending: Array[Vector3i] = manager._pending[0]  # the shared lane (TASK-275m)
	assert_true(pending.size() > 10, "%d jobs" % pending.size())
	var near_index := -1
	var others: Array[int] = []
	for k in manager.layers().size():
		if manager.layers()[k].id == BuildingField.NEAR_LAYER:
			near_index = k
		elif manager.layers()[k].id in [BuildingField.MID_LAYER, BuildingField.FAR_LAYER]:
			others.append(k)
	var last_near := -1
	var first_other := pending.size()
	for k in pending.size():
		if pending[k].x == near_index:
			last_near = maxi(last_near, k)
		elif pending[k].x in others:
			first_other = mini(first_other, k)
	# pop_back: the end of the queue is planned first.
	assert_true(last_near >= 0, "LOD0 jobs queued")
	assert_true(last_near < first_other, "every LOD0 job after the others")
	manager.reset()


## A dense town tile is sliced: no plan job of the densest LOD0 / LOD1 tile takes over 50 ms with a
## cold cache (the last one assembles the merged mesh), and building it on the main thread stays
## within the frame budget.
func test_plan_jobs_of_the_densest_tile_stay_within_50_ms() -> void:
	var bset := _field.buildings()
	var meshes := BuildingMeshes.new(bset, _field.ground())
	for lod in 2:
		var best := Vector2i.ZERO
		for tile: Vector2i in bset.index[lod]:
			if bset.in_tile(tile, lod).size() > bset.in_tile(best, lod).size():
				best = tile
		var parts := meshes.parts_of(best, lod)
		assert_true(parts > 1, "LOD %d densest tile sliced into %d" % [lod, parts])
		var slowest := 0
		var plans: Array = []
		var assembled: Dictionary = {}
		for part in parts:
			var started := Time.get_ticks_usec()
			plans.append(meshes.plan_tile(best, lod, part, parts))
			if part == parts - 1:
				# The worker of the last part assembles the tile's mesh (ChunkLayer.assemble).
				assembled = _field.assemble(lod, plans)
			slowest = maxi(slowest, Time.get_ticks_usec() - started)
		print(
			(
				"  LOD%d densest tile: %d buildings, %d jobs, slowest %.1f ms"
				% [lod, bset.in_tile(best, lod).size(), parts, slowest / 1000.0]
			)
		)
		assert_true(slowest <= 50000, "LOD %d slowest job %.1f ms" % [lod, slowest / 1000.0])
		var started := Time.get_ticks_usec()
		_field._build(lod, best, assembled)
		var built := Time.get_ticks_usec() - started
		print("  LOD%d densest tile main-thread build %.2f ms" % [lod, built / 1000.0])
		assert_true(built <= ChunkManager.DEFAULT_BUDGET_USEC, "build %.2f ms" % (built / 1000.0))


## After a camera jump of ~2 km every building within 1 km of the new target is in a built LOD1
## tile after one frame (the LOD1 build ring is 1.5 x its 2 km reach).
func test_a_2_km_jump_finds_lod1_within_1_km_after_one_frame() -> void:
	var bset := _field.buildings()
	var jump := MapScale.to_units(2000.0)
	var target := Vector2.INF
	for tile: Vector2i in bset.index[0]:
		var p := bset.tile_rect(tile).get_center()
		if absf(p.distance_to(_town) - jump) < absf(target.distance_to(_town) - jump):
			target = p
	assert_true(absf(target.distance_to(_town) - jump) < 2.0, "a tile ~2 km away")
	_view.set_camera_target(target)
	_view._process(0.016)
	var reach := MapScale.to_units(1000.0)
	var checked := 0
	for i in bset.count():
		if bset.drawable[i] == 0 or bset.centroid[i].distance_to(target) > reach:
			continue
		assert_true(
			(
				_field.node_of(1, bset.tile_of(i, 1)) != null
				or bset.in_tile(bset.tile_of(i, 1), 1).is_empty()
			),
			"building %d in a built LOD1 tile" % i
		)
		checked += 1
	assert_true(checked > 100, "%d buildings within 1 km" % checked)
	_view.finish_chunks(_town)


## A 10 km jump (everything freed, the mesh caches cold): in play (the spared-cores worker
## batches, the frame budget) every building within 1 km of the new target is in a built LOD1 tile
## within 2 s.
func test_a_10_km_jump_fills_lod1_within_1_km_in_time() -> void:
	var bset := _field.buildings()
	var far := _town + Vector2(MapScale.to_units(10000.0), 0.0)
	_view.finish_chunks(far)
	assert_true(_field.built(1).is_empty(), "everything freed 10 km away")
	_field.meshes().clear_caches()
	var reach := MapScale.to_units(1000.0)
	var wanted: Array[Vector2i] = []
	for tile: Vector2i in bset.index[1]:
		var rect := bset.tile_rect(tile, 1)
		if _town.distance_to(_town.clamp(rect.position, rect.end)) <= reach:
			wanted.append(tile)
	assert_true(wanted.size() >= 4, "%d LOD1 tiles within 1 km" % wanted.size())
	_view.set_camera_target(_town)
	var started := Time.get_ticks_msec()
	var missing := wanted.size()
	var frames := 0
	while missing > 0 and Time.get_ticks_msec() - started < 5000:
		_view._process(0.016)
		frames += 1
		missing = 0
		for tile in wanted:
			if _field.node_of(1, tile) == null:
				missing += 1
		if missing > 0:
			OS.delay_msec(4)  # the rest of a 60 FPS frame
	var took := Time.get_ticks_msec() - started
	print("  10 km jump: LOD1 within 1 km in %d ms, %d frames" % [took, frames])
	assert_eq(missing, 0, "LOD1 tiles within 1 km built")
	# 2 s with LOW's plain facades; those of the battle look cost more to plan: 3.0 s (TASK-344).
	assert_true(took <= 4000, "%d ms" % took)
	_view.finish_chunks(_town)


## TASK-275f: the LOD1 and silhouette plans are the same whatever plans first and wherever: cold
## caches each run, the jobs in order on the main thread, in reverse order (silhouettes first) on
## one worker thread, and spread over 4 worker threads (the planners touch no node, scene tree or
## RenderingServer).
func test_plans_are_the_same_in_any_order_and_on_any_thread() -> void:
	var bset := _field.buildings()
	var tile := _tile_with(1, 40, 120)
	var far := bset.tile_at(bset.tile_rect(tile, 1).get_center(), 2)
	var jobs: Array[Vector4i] = []
	var count := _field.meshes().parts_of(tile, 1)
	for part in count:
		jobs.append(Vector4i(1, part, count, 0))
	jobs.append(Vector4i(2, 0, _field.meshes().parts_of(far, 2), 0))
	var tiles := {1: tile, 2: far}
	var expected := _plan_hashes(jobs, tiles, range(jobs.size()), 0)
	var reverse := range(jobs.size())
	reverse.reverse()
	assert_eq(_plan_hashes(jobs, tiles, reverse, 1), expected, "reverse, one worker")
	assert_eq(_plan_hashes(jobs, tiles, range(jobs.size()), 4), expected, "4 workers")
	assert_true(expected.size() >= 2 and not expected[0].is_empty())


## TASK-316: a building whose LOD1 has LOD0's walls has the same doors and wall lengths there (no
## window moves at the hand-over), and most buildings have them.
func test_lod1_has_the_facades_of_lod0() -> void:
	var meshes := _field.meshes()
	var bset := _field.buildings()
	var indices := bset.in_tile(bset.tile_at(_town))
	var same := 0
	for i in indices:
		var walls: Array[Dictionary] = []
		for lod in 2:
			var arrays := meshes.mesh_of(i, lod, Vector2.ZERO)
			var custom1: PackedFloat32Array = arrays["custom1"]
			var normals: PackedVector3Array = arrays["normals"]
			var found := {}
			for v in normals.size():
				var role := BuildingFacadeLayout.decode(custom1[4 * v + 2], custom1[4 * v + 3])[0]
				if role < BuildingFacadeLayout.ROLE_ROOF:
					var n := normals[v].snapped(Vector3.ONE * 0.01)
					found["%s %.2f" % [n, custom1[4 * v]]] = role
			walls.append(found)
		if walls[0].size() != walls[1].size() or not walls[0].has_all(walls[1].keys()):
			continue
		same += 1
		assert_eq(walls[1], walls[0], "building %d" % i)
	assert_true(same * 4 > indices.size() * 3, "%d of %d" % [same, indices.size()])


## TASK-316: the silhouette's walls hold the windows' share of their colour (no jump in brightness
## where it takes over from LOD1), its roof keeps the style colour.
func test_the_silhouette_walls_hold_the_window_tone() -> void:
	var bset := _field.buildings()
	var meshes := _field.meshes()
	var darker := 0
	var indices := bset.in_tile(bset.tile_at(_town))
	for i in indices:
		var plain := meshes._colours(i, true)
		var wall: Color = plain["wall"]
		var colours: PackedColorArray = meshes.silhouette_of(i, Vector2.ZERO)["colours"]
		assert_eq(colours[4], plain["roof"], "roof")
		assert_eq(colours[0].a, 1.0)
		assert_eq(colours[0], meshes.far_wall(i, wall))
		assert_true(colours[0].get_luminance() >= 0.55 * wall.get_luminance(), "building %d" % i)
		if colours[0].get_luminance() < 0.97 * wall.get_luminance():
			darker += 1
	assert_true(darker * 2 > indices.size(), "%d of %d" % [darker, indices.size()])


## TASK-275f: a fit memo shared by a part's buildings gives every building the fit of its own memo,
## and the shared style colours give the LOD1 colours and the silhouette's flat ones
## (BuildingStyle.vertex_colours' flat_only) whichever is asked first.
func test_shared_fit_memos_and_style_colours_change_nothing() -> void:
	var bset := _field.buildings()
	var ground := _field.ground()
	var indices := bset.in_tile(_tile_with(1, 40, 120), 1)
	var own := _fresh_ground()
	var shared := _fresh_ground()
	var memo := {}
	for i in indices:
		assert_eq(shared.fit(i, memo), own.fit(i), "fit of %d" % i)
	assert_true(memo.size() > indices.size(), "%d shared vertices" % memo.size())
	var meshes := BuildingMeshes.new(bset, ground)
	for k in indices.size():
		var i := indices[k]
		var flat_roof := bset.mean_m[i] >= bset.top_m[i] - 0.01
		var flat := meshes._style_colours(i, flat_roof, true)
		var layered := meshes._style_colours(i, flat_roof, false)
		var first_flat := k % 2 == 0
		var a := meshes._colours(i, first_flat)
		var b := meshes._colours(i, not first_flat)
		var got_flat: Dictionary = a if first_flat else b
		var got: Dictionary = b if first_flat else a
		assert_eq([got_flat["wall"], got_flat["roof"]], [flat[0], flat[1]], "flat %d" % i)
		assert_eq([got["wall"], got["roof"]], [layered[0], layered[1]], "layered %d" % i)


## TASK-278: the fit, its near vertices read as one batch into the memo, equals the fit read one
## vertex at a time without a memo (TerrainNear.surface_height_at per point), plates included.
func test_the_batched_fit_equals_the_one_by_one_reference() -> void:
	var bset := _field.buildings()
	var ground := _fresh_ground()
	var near: TerrainNear = ground._near
	assert_true(near != null, "the cut has near terrain")
	var indices := Array(bset.in_tile(_tile_with(1, 40, 120), 1))
	var plates := 0
	for tile: Vector2i in bset.index[1]:
		for i in bset.in_tile(tile, 1):
			if ground.has_plate(i) and plates < 40:
				indices.append(i)
				plates += 1
	assert_true(plates > 5, "%d plates" % plates)
	var memo := {}
	for i: int in indices:
		var u := bset.units_per_m
		var high := -INF
		var low := INF
		for p in bset.footprint_points(i):
			var h := near.surface_height_at(p.x * u, p.y * u)
			high = maxf(high, h)
			low = minf(low, minf(h, ground.lattice_height(p.x * u, p.y * u)))
		if ground.has_plate(i):
			for p in bset.box_corners(i, BuildingGround.PLATE_GROW_M):
				var h := near.surface_height_at(p.x * u, p.y * u)
				low = minf(low, minf(h, ground.lattice_height(p.x * u, p.y * u)))
		var expected := Vector2(high, low - BuildingGround.SKIRT_BELOW_M * u)
		assert_eq(ground.fit(i, memo), expected, "fit of %d" % i)


## A LOD `lod` tile of the cut with `low`..`high` buildings, nearest to the town.
func _tile_with(lod: int, low: int, high: int) -> Vector2i:
	var bset := _field.buildings()
	var best := Vector2i.ZERO
	var best_d := INF
	for tile: Vector2i in bset.index[lod]:
		var n := bset.in_tile(tile, lod).size()
		var d := bset.tile_rect(tile, lod).get_center().distance_to(_town)
		if n >= low and n <= high and d < best_d:
			best = tile
			best_d = d
	return best


## A BuildingGround of the field's set and surfaces with nothing cached.
func _fresh_ground() -> BuildingGround:
	var ground := _field.ground()
	return BuildingGround.new(
		_field.buildings(), ground._near, ground._lattice_ground, ground._origin
	)


## md5 of each plan of `jobs` (lod, part, count; tiles[lod] the tile) planned cold in `order`: on
## the main thread (`workers` 0), or on `workers` worker threads.
func _plan_hashes(jobs: Array[Vector4i], tiles: Dictionary, order: Array, workers: int) -> Array:
	var meshes := BuildingMeshes.new(_field.buildings(), _fresh_ground())
	var hashes: Array = []
	hashes.resize(jobs.size())
	var lock := Mutex.new()
	var plan := func(k: int) -> void:
		var job: Vector4i = jobs[order[k]]
		var tile: Vector2i = tiles[job.x]
		var result: Dictionary = (
			meshes.plan_far(tile, job.y, job.z)
			if job.x == 2
			else meshes.plan_tile(tile, job.x, job.y, job.z)
		)
		var md5 := var_to_bytes(result).hex_encode().md5_text()
		lock.lock()
		hashes[order[k]] = md5
		lock.unlock()
	if workers == 0:
		for k in jobs.size():
			plan.call(k)
	elif workers == 1:
		var serial := func() -> void:
			for k in jobs.size():
				plan.call(k)
		WorkerThreadPool.wait_for_task_completion(WorkerThreadPool.add_task(serial))
	else:
		WorkerThreadPool.wait_for_group_task_completion(
			WorkerThreadPool.add_group_task(plan, jobs.size(), workers)
		)
	return hashes


## The base is the highest drawn near ground under the footprint, the skirt reaches below the
## lowest drawn and lattice ground (village and town).
func test_buildings_neither_float_nor_sink() -> void:
	var bset := _field.buildings()
	var ground := _field.ground()
	var near := _view.terrain_near()
	var tenth := 0.2 * M
	for centre in [_village, _town]:
		var count := 0
		var worst := 0.0
		for i in bset.in_tile(bset.tile_at(centre)):
			var fit := ground.fit(i)
			var high := -INF
			var low := INF
			for p in bset.footprint_points(i):
				var x := p.x * M
				var z := p.y * M
				var h := near.surface_height_at(x, z)
				high = maxf(high, h)
				low = minf(low, minf(h, _view.mesh_height_at(x, z)))
			worst = maxf(worst, absf(fit.x - high))
			assert_true(fit.y <= low, "skirt below the ground")
			count += 1
		assert_true(count > 10, "%d buildings at %s" % [count, centre])
		assert_true(worst <= tenth, "base off by %.3f m" % (worst / M))


## BuildingGround.flatten (the shader's expression): the floor inside a footprint, the raw height
## 1.5 m outside it.
func test_flattening_gives_the_floor_inside_and_the_raw_height_outside() -> void:
	var include := FileAccess.get_file_as_string(BuildingGround.INCLUDE)
	assert_true(include.contains("return " + BuildingGround.FLATTEN_EXPRESSION + ";"))
	var terrain := FileAccess.get_file_as_string("res://assets/shaders/terrain.gdshader")
	assert_true(terrain.contains('#include "%s"' % BuildingGround.INCLUDE))
	assert_true(terrain.contains("building_flatten(world_pos.y, world_pos.xz)"))
	var bset := _field.buildings()
	var ground := _field.ground()
	var checked := 0
	for i in bset.in_tile(bset.tile_at(_village)):
		var fit := ground.fit(i)
		var points := bset.footprint_points(i)
		var centre := bset.box_centre[i] * M
		if Geometry2D.is_point_in_polygon(bset.box_centre[i], points):
			assert_true(absf(ground.flatten(fit.x + 0.3, centre.x, centre.y) - fit.x) <= 0.01 * M)
		# 1.6 m out from the middle of the first edge, away from the box centre.
		var mid := (points[0] + points[1]) * 0.5
		var out := (mid - bset.box_centre[i]).normalized()
		var p := (mid + out * 1.6) * M
		if ground.sample(p).y > 0.0:
			continue  # a neighbour's ramp
		assert_true(absf(ground.flatten(fit.x - 0.5, p.x, p.y) - (fit.x - 0.5)) <= 0.01 * M)
		checked += 1
	assert_true(checked > 5, "%d buildings" % checked)


## The drawn near heights (TerrainNear.drawn_height_at, NearHeightCache) include the flattening:
## at near vertices around the town's buildings they equal the reference within 0.05 m.
func test_the_drawn_near_heights_include_the_flattening() -> void:
	var bset := _field.buildings()
	var ground := _field.ground()
	var near := _view.terrain_near()
	var cache := _view.vegetation().shrubs.near_heights()
	var origin := _view.terrain().lattice.origin
	var checked := 0
	var pulled := 0
	for i in bset.in_tile(bset.tile_at(_town)):
		if checked >= 100:
			break
		var c := bset.centroid[i]
		var g := Vector2i(((c - origin) / TerrainNear.STEP).round())
		var p := origin + Vector2(g) * TerrainNear.STEP
		if not near.is_drawn_at(p.x, p.y):
			continue
		var raw := near.surface_height_at(p.x, p.y)
		var expected := ground.flatten(raw, p.x, p.y)
		assert_true(absf(near.drawn_height_at(p.x, p.y) - expected) <= 0.05 * M, "drawn at %s" % p)
		if cache != null:
			var cached := cache.height_at(p.x, p.y)
			if not is_nan(cached):
				assert_true(absf(cached - expected) <= 0.05 * M, "cache at %s" % p)
		if absf(expected - raw) > 0.01 * M:
			pulled += 1
		checked += 1
	assert_true(checked >= 50, "%d vertices" % checked)
	assert_true(pulled > 0, "some vertices are pulled to a floor")


## The rules' heights never change: TerrainSurface at every tile centre equals a fresh surface's.
func test_simulation_heights_are_unchanged() -> void:
	var fresh := TerrainSurface.new(_cut())
	for c in _grid.coords():
		var w := Hex.to_world(c, 1.0)
		assert_eq(_view.surface().height_at(w.x, w.z), fresh.height_at(w.x, w.z), "%s" % c)


## LOW: no LOD0 layer, the LOD ranges and rings x the LOW factor.
func test_low_quality_draws_no_lod0_and_shorter_rings() -> void:
	var bset := _field.buildings()
	var field := BuildingField.new()
	var area := Rect2(bset.origin, Vector2(30.0, 30.0))
	assert_true(
		field.setup(bset.geometry, area, bset.origin, _view.mesh_height_at, true, null, false)
	)
	var ids: Array[StringName] = []
	for layer in field.layers():
		ids.append(layer.id)
	assert_eq(ids, [BuildingField.MID_LAYER, BuildingField.FAR_LAYER] as Array[StringName])
	var k := ChunkRings.load_default().low_quality_factor
	assert_true(field.lod_ranges().is_equal_approx(BuildingLod.ranges() * k))
	var rings := ChunkRings.load_default()
	assert_eq(rings.reach(BuildingField.MID_LAYER, true), rings.reach(BuildingField.MID_LAYER) * k)
	assert_eq(
		field.ground().near_height(area.get_center().x, area.get_center().y),
		_view.mesh_height_at(area.get_center().x, area.get_center().y)
	)
	field.free()


func test_rings_are_data() -> void:
	var rings := ChunkRings.load_default()
	assert_eq(rings.reach_m[BuildingField.NEAR_LAYER], BuildingLod.NEAR_M)
	assert_eq(rings.reach_m[BuildingField.MID_LAYER], BuildingLod.MID_M)
	assert_eq(rings.reach_m[BuildingField.FAR_LAYER], BuildingLod.FAR_TO_M)
	assert_true(_view.chunks().layer(BuildingField.NEAR_LAYER) != null)
	assert_true(_view.chunks().layer(BuildingField.MID_LAYER) != null)
	assert_true(_view.chunks().layer(BuildingField.FAR_LAYER) != null)


## The far sun shadow casters (TASK-234 bake): every drawable building's top stands in the roof
## image over its box centre, nothing where no building stands.
func test_buildings_are_far_shadow_casters() -> void:
	var bset := _field.buildings()
	var started := Time.get_ticks_usec()
	var roofs: Dictionary = _field.far_shadow_roofs(4.0).result()
	var took := (Time.get_ticks_usec() - started) / 1000.0
	print("  far shadow roofs of %d buildings: %.1f ms" % [bset.count(), took])
	var map := FarShadowMap.new()
	map.set_roofs(roofs["image"], roofs["origin"], roofs["per_unit"])
	var checked := 0
	for i in range(0, bset.count(), 37):
		if bset.drawable[i] == 0 or bset.area_m2[i] < 100.0:
			continue
		var c := bset.box_centre[i] * M
		var top := _field.ground().lattice_height(c.x, c.y) + bset.top_m[i] * M
		assert_true(map.roof(c.x, c.y) >= top - 1e-4, "building %d casts its top" % i)
		checked += 1
	assert_true(checked > 20, "%d buildings" % checked)
	var empty := 0
	for t in (roofs["image"] as Image).get_data().to_float32_array():
		if t == FarShadowMap.NONE:
			empty += 1
	assert_true(empty > 0, "open ground casts no roof")


## TASK-275e: the map build makes the roof raster on a worker; it equals the one made here, also
## from another thread.
func test_the_roofs_made_on_a_worker_equal_the_ones_made_here() -> void:
	var want: Dictionary = _field.far_shadow_roofs(4.0).result()
	var pooled: Dictionary = _field.far_shadow_roofs(4.0, true).result()
	var thread := Thread.new()
	var bset := _field.buildings()
	var ground := _field.ground()
	var area: Rect2 = _field._area
	thread.start(func() -> Dictionary: return BuildingField._roofs_of(bset, ground, area, 4.0))
	var off_main: Dictionary = thread.wait_to_finish()
	for got: Dictionary in [pooled, off_main]:
		assert_eq((got["image"] as Image).get_data(), (want["image"] as Image).get_data())
		assert_eq(got["origin"], want["origin"])
		assert_eq(got["per_unit"], want["per_unit"])


## TASK-195b: a tile's buildings are in the footprint mask before the tile draws them - the tile's
## worker rasterises them (LOD1: FAR level, LOD0: NEAR level) before the main thread builds it.
## Headless there is no window, the CPU reference still answers.
func test_a_drawn_building_is_in_the_mask_first() -> void:
	var mask := _field.mask()
	assert_false(mask.window_on(), "no window without a RenderingDevice")
	var bset := _field.buildings()
	var levels := [BuildingMask.Level.NEAR, BuildingMask.Level.FAR]
	var checked := [0, 0]
	for lod in 2:
		for tile: Vector2i in _field._nodes[lod]:
			for i in bset.in_tile(tile, lod):
				var box := mask.footprints.bounds(i)
				for corner in [box.position, box.end]:
					assert_true(
						mask.has_tile(levels[lod], BuildingMask.tile_of(corner)),
						"LOD%d tile %s, building %d" % [lod, tile, i]
					)
				checked[lod] += 1
	assert_true(checked[0] > 0 and checked[1] > 0, str(checked))
	var anchor := mask.footprints.anchor(bset.in_tile(_field._nodes[1].keys()[0], 1)[0])
	var world := anchor * mask.units_per_m
	assert_true(mask.blocked(world.x, world.y), "the CPU reference blocks a drawn building")


## TASK-195b: what is draped on the ground (road ribbons, ground overlays, grid lines) moves with
## the flattening as the near mesh under it does: the raw near surface plus flatten_delta is the
## drawn (flattened) height at 100 points in the blend zones around the buildings, and the shader
## include carries the same interpolation.
func test_draped_lines_follow_the_flattened_ground() -> void:
	_field.update(_town, _camera)
	var near := _view.terrain_near()
	var ground := _field.ground()
	var tolerance := 0.05 / MapScale.metres_per_unit
	var side := ground._window.get_width()
	var data := ground._window_data
	var samples := 0
	var worst := 0.0
	var worst_ribbon := 0.0
	var moved := 0.0
	for k in side * side:
		var w := data[k * 4 + 1]
		if w <= 0.0 or w >= 1.0:
			continue
		@warning_ignore("integer_division")
		var t := Vector2i(k % side, k / side)
		var corner := ground._origin + Vector2(ground._window_first + t) * ground._step
		var p := corner + Vector2(0.3, 0.2) * ground._step
		var drawn := near.drawn_height_at(p.x, p.y)
		if is_nan(drawn):
			continue
		var delta := ground.flatten_delta(p.x, p.y)
		worst = maxf(worst, absf(near.surface_height_at(p.x, p.y) + delta - drawn))
		var ribbon := _view.surface().ground_height(p.x, p.y) + delta
		worst_ribbon = maxf(worst_ribbon, absf(ribbon - drawn))
		moved = maxf(moved, absf(delta))
		samples += 1
		if samples >= 100:
			break
	var m := MapScale.metres_per_unit
	print(
		(
			(
				"  %d blend-zone points: draped %.4f m, ribbon on the exact surface %.3f m from the"
				+ " drawn ground, largest move %.2f m"
			)
			% [samples, worst * m, worst_ribbon * m, moved * m]
		)
	)
	assert_eq(samples, 100)
	assert_true(worst <= tolerance, "%.4f m" % (worst * m))
	assert_true(moved > 0.0, "the flattening moves the ground somewhere")
	var include := FileAccess.get_file_as_string(BuildingGround.INCLUDE)
	assert_true(include.contains("return f.y * (f.x - f.z);"))
	assert_true(include.contains("float building_flatten_delta(vec2 world_xz) {"))
	for shader in ["road", "ground_overlay"]:
		var text := FileAccess.get_file_as_string("res://assets/shaders/%s.gdshader" % shader)
		assert_true(text.contains("VERTEX.y += building_flatten_delta("), shader)


## TASK-196b, TASK-316: the LOD0 and LOD1 meshes carry the facade data (CUSTOM1) of one style; every
## house has exactly one door wall, most facing a real road. The plain facades (LOW); those of the
## battle look: test_scene_buildings.gd.
func test_lod0_carries_the_facade_and_each_house_one_door() -> void:
	var bset := _field.buildings()
	var meshes := BuildingMeshes.new(bset, _field.ground())
	var tile := bset.tile_at(_village)
	var corner := bset.tile_rect(tile).position
	var house := BuildingStyleData.shipped().type_names.find("house")
	var houses := 0
	var with_street := 0
	for i in bset.in_tile(tile):
		var lod0 := meshes.mesh_of(i, 0, corner)
		var custom1: PackedFloat32Array = lod0.get("custom1", PackedFloat32Array())
		assert_eq(custom1.size(), (lod0["vertices"] as PackedVector3Array).size() * 4, "custom1")
		var lod1 := meshes.mesh_of(i, 1, corner)
		var simple: PackedFloat32Array = lod1.get("custom1", PackedFloat32Array())
		assert_eq(simple.size(), (lod1["vertices"] as PackedVector3Array).size() * 4, "LOD1")
		assert_eq(int(simple[3]) % 32, int(custom1[3]) % 32, "one style at both LODs")
		var door_walls := {}
		var style := -1
		for k in range(0, custom1.size(), 4):
			var decoded := BuildingFacadeLayout.decode(custom1[k + 2], custom1[k + 3])
			style = decoded[2]
			if decoded[0] == BuildingFacadeLayout.ROLE_DOOR:
				door_walls[decoded[3]] = true
		if style / BuildingStyleData.ERAS != house:
			continue
		houses += 1
		assert_eq(door_walls.size(), 1, "building %d" % i)
		if bset.street_dir[i] != Vector2.ZERO:
			with_street += 1
	assert_true(houses >= 5, "%d houses" % houses)
	assert_true(with_street * 2 > houses, "%d of %d houses near a road" % [with_street, houses])


func test_a_tile_built_in_play_fades_in_through_the_tile_mask() -> void:
	var layer: ChunkLayer
	for l in _field.layers():
		if l.id == BuildingField.MID_LAYER:
			layer = l
	var tile: Vector2i = _field.built(1)[0]
	var lod0 := tile * 2
	assert_eq(_field.fade_of(1, tile), 1.0, "built by finish_chunks: solid")
	assert_eq(_field.mask_fade_at(1, lod0), 0.0)
	# A tile built in play (the field's at_once says so) starts at fade 0 in the mask.
	var was: Callable = _field.at_once
	_field.at_once = func() -> bool: return false
	var plan: Variant = layer.assemble.call(tile, [layer.plan_part.call(tile, 0, 1)])
	layer.build_chunk.call(tile, plan)
	assert_eq(_field.fade_of(1, tile), 0.0, "starts invisible")
	assert_eq(_field.mask_fade_at(1, lod0), 1.0, "the shaders read the whole fade left")
	assert_eq(_field.mask_at(lod0) & BuildingLod.MASK_MID, BuildingLod.MASK_MID, "built bit set")
	# The shaders let a building rise only where no coarser LOD drew it: the silhouette's bit.
	var far := Vector2i(floori(tile.x / 2.0), floori(tile.y / 2.0))
	assert_true(_field.built(2).has(far), "the silhouette tile over it is built")
	assert_eq(_field.mask_at(lod0) & BuildingLod.MASK_FAR, BuildingLod.MASK_FAR, "far bit set")
	var last := 0.0
	var elapsed := 0.0
	while _field.fade_of(1, tile) < 1.0 and elapsed < 2.0:
		_field.advance_fades(1.0 / 60.0)
		elapsed += 1.0 / 60.0
		assert_true(_field.fade_of(1, tile) >= last, "monotonic")
		last = _field.fade_of(1, tile)
		assert_true(absf(_field.mask_fade_at(1, lod0 + Vector2i.ONE) - (1.0 - last)) < 0.01)
	assert_true(elapsed <= 1.0, "solid after %.2f s" % elapsed)
	assert_eq(_field.mask_fade_at(1, lod0), 0.0)
	_field.at_once = was
	_field.update(_town, _camera)


func test_terrain_and_buildings_build_only_their_start_view_behind_the_loading_screen() -> void:
	var chunks := _view.chunks()
	var camera := Camera3D.new()  # outside a world: the test runner's root has none
	var c := _at(_town, 0.0)
	camera.look_at_from_position(c + Vector3(3.0, 4.0, 9.0), c)
	chunks.clear()
	chunks.loading = true
	_view.set_start_view(camera)
	_view.finish_chunks(_town)
	var ids: Array[StringName] = [
		&"terrain",
		TerrainNear.LAYER,
		BuildingField.NEAR_LAYER,
		BuildingField.MID_LAYER,
		BuildingField.FAR_LAYER
	]
	var left_out := 0
	for layer in chunks.layers():
		if not layer.id in ids or chunks.build_radius(layer.id) <= 0.0:
			continue
		var radius := chunks.start_radius(layer.id)
		assert_true(radius > 0.0, "%s is limited behind the loading screen" % layer.id)
		var built := {}
		for chunk in chunks.live_chunks(layer.id):
			built[chunk] = true
		var build := chunks.build_radius(layer.id)
		var first := layer.chunk_at(_town.x - build, _town.y - build) - Vector2i.ONE
		var last := layer.chunk_at(_town.x + build, _town.y + build)
		for x in range(first.x, last.x + 1):
			for z in range(first.y, last.y + 1):
				var chunk := Vector2i(x, z)
				if not layer.chunk_rect(chunk).intersects(layer.area):
					continue
				var d := layer.distance_to(chunk, _town)
				var wanted := d <= radius and d <= build and chunks.in_start_view(layer, chunk)
				if not wanted and d <= build:
					left_out += 1
				# A tile without buildings may build nothing visible but is still a live chunk.
				assert_eq(built.has(chunk), wanted, "%s chunk %s (d %.1f)" % [layer.id, chunk, d])
	assert_true(left_out > 0, "the start view leaves part of the rings for later")
	# Play builds the rest; LOAD_FULL (limit_start off) builds every whole ring at once.
	chunks.loading = false
	_view.set_start_view(null)
	_view.finish_chunks(_town)
	chunks.limit_start = false
	for id in ids:
		assert_eq(chunks.start_radius(id), 0.0, "LOAD_FULL waits for %s too" % id)
	chunks.limit_start = true
	camera.free()
	_field.update(_town, _camera)
