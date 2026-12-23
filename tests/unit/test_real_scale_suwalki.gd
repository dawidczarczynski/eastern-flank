extends TestCase
## Real-scale vegetation on the Suwalki map (TASK-135, follow-up of TASK-134 / ADR 0025): the
## grass, the ground cover and the full trees within the near-terrain reach (3 units) stand on the
## drawn near surface (TerrainNear.drawn_height_at), not on the 36 m lattice – mean and max offset
## at most 0.1 m.

const TENTH_M := 0.1 / MapScale.DEFAULT_METRES_PER_UNIT
const NEAR_REACH := 3.0

static var _view: MapView
static var _target := Vector2.ZERO
static var _ring_joined := false


func before_all() -> void:
	var grid := ImportedMap.find(Scenario.SUWALKI_MAP_ID).to_grid()
	_view = MapView.new()
	_view._ready()
	_view.quality = GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	# As the battle does (TASK-303): the ring is made on the water's worker, joined before the layer
	# is read again.
	_view.start_water(grid)
	_view.join_ring()
	_ring_joined = grid.ring_made() and _view._map_ring != null and _view._map_ring == grid.ring()
	_view.join_ring()  # a second join returns at once
	_view.build(grid)
	# The forest tile nearest the map centre with forest all around it.
	var centre := _view.center()
	var best := INF
	for c in grid.coords():
		if grid.get_terrain(c) != Terrain.Type.FOREST:
			continue
		var w := Hex.to_world(c, _view.hex_size)
		var d := Vector2(w.x - centre.x, w.z - centre.z).length()
		if d < best:
			best = d
			_target = Vector2(w.x + 0.4, w.z - 0.3)
	var ground := _view.vegetation_ground_height(_target.x, _target.y)
	_view.set_camera_distance(1.2)
	_view.set_camera_position(
		Vector3(_target.x, ground, _target.y) + CameraMath.camera_offset(0.7, 1.2)
	)
	_view.finish_chunks(_target)


func after_all() -> void:
	_view.free()
	_view = null
	VisualScale.reset()


## Offsets (world units) of base points within the near reach to the drawn near surface.
func _offsets(points: PackedVector3Array, lift: float) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	for p in points:
		if Vector2(p.x, p.z).distance_to(_target) > NEAR_REACH:
			continue
		var drawn := _view.terrain_near().drawn_height_at(p.x, p.z)
		if is_nan(drawn):
			continue
		result.append(absf(p.y + lift - drawn))
	return result


func _assert_on_surface(offsets: PackedFloat32Array, label: String, at_least: int) -> void:
	assert_true(offsets.size() >= at_least, "%s: %d checked" % [label, offsets.size()])
	var total := 0.0
	var worst := 0.0
	for o in offsets:
		total += o
		worst = maxf(worst, o)
	var mean := total / maxi(offsets.size(), 1)
	var scale := MapScale.DEFAULT_METRES_PER_UNIT
	assert_true(
		mean <= TENTH_M and worst <= TENTH_M,
		"%s: mean %.3f m, max %.3f m" % [label, mean * scale, worst * scale]
	)


## A camera 3 m above the ground at `at`: the full trees stand within their range of it.
func _low_camera(at: Vector2) -> Vector3:
	return Vector3(at.x, _view.vegetation_ground_height(at.x, at.y) + MapScale.to_units(3.0), at.y)


func test_the_ring_made_on_the_water_worker_is_joined_before_the_build() -> void:
	assert_true(_ring_joined)
	assert_true(_view.surface() is RingSurface)
	assert_true(_view.surface().water.area.size.x > 0.0)


## TASK-303: the water field is stamped on a worker while the map is built; the finished view has it
## on the ground and on the lakes.
func test_the_built_view_draws_the_water_field() -> void:
	assert_eq(_view._terrain_material().get_shader_parameter(&"water_field_on"), true)
	var lakes := _view.find_child("Lakes", true, false) as MeshInstance3D
	var material := lakes.mesh.surface_get_material(0) as ShaderMaterial
	assert_eq(material.get_shader_parameter(&"clip_to_outline"), true)
	assert_true(material.get_shader_parameter(&"outline_field") is Texture2D)


func test_full_dense_trees_stand_on_the_near_surface() -> void:
	var forest := _view.vegetation().forest
	var points := PackedVector3Array()
	for tree in forest.full_trees_around(_low_camera(_target)):
		points.append(tree["position"])
	var sink := TreeField.sink(&"pine", LookPreset.vegetation())
	_assert_on_surface(_offsets(points, sink), "dense trees", 100)


## TASK-221: the full trees read the shared near-height window (the drawn near mesh): their base
## is the window's height, within the sink tolerance of both the drawn mesh and the surface the CPU
## trees used to stand on (TerrainSurface through vegetation_ground_height).
func test_full_trees_read_the_shared_near_height_window() -> void:
	var forest := _view.vegetation().forest
	var cache := _view.vegetation().shrubs.near_heights()
	assert_true(cache != null, "a near-height window")
	cache.update(_target)
	assert_true(
		forest.full_trees_field().uses_near_heights(), "the full trees stand on the near mesh"
	)
	var checked := 0
	var worst := 0.0
	for tree in forest.full_trees_around(_low_camera(_target)):
		var p: Vector3 = tree["position"]
		if Vector2(p.x, p.z).distance_to(_target) > NEAR_REACH:
			continue
		var cached := cache.height_at(p.x, p.z)
		if is_nan(cached):
			continue
		var surface := _view.vegetation_ground_height(p.x, p.z)
		worst = maxf(worst, absf(cached - surface))
		checked += 1
	assert_true(checked > 100, "%d trees checked" % checked)
	var sink_m := float(LookPreset.vegetation()["tree_sink_m"])
	assert_true(
		worst * MapScale.metres_per_unit < maxf(sink_m, 0.1),
		"worst %.3f m" % (worst * MapScale.metres_per_unit)
	)


func test_planned_trees_and_ground_cover_stand_on_the_near_surface() -> void:
	var trees := _view.trees()
	var values := LookPreset.vegetation()
	var offsets := PackedFloat32Array()
	for node in trees.lod0_nodes():
		if node.get_meta(&"backdrop", false):
			continue
		var points := PackedVector3Array()
		for t in trees.instance_transforms(node):
			points.append(node.position + t.origin)
		offsets.append_array(_offsets(points, TreeField.sink(node.get_meta(&"species"), values)))
	_assert_on_surface(offsets, "planned trees and ground cover", 30)


func test_the_gpu_grass_reads_the_drawn_near_heights() -> void:
	var grass := _view.vegetation().grass
	assert_true(grass.is_built(), "the grass layer exists (its chunks wait for a low camera)")
	var cache := _view.vegetation().shrubs.near_heights()
	assert_true(cache != null, "the near height window exists")
	for m in grass.materials():
		assert_true(m.get_shader_parameter(&"use_near"), "the grass stands on the drawn near mesh")


static func _gap(rect: Rect2, point: Vector2) -> float:
	return point.distance_to(point.clamp(rect.position, rect.end))


## TASK-217b: after a ~2 km camera jump every GPU grass chunk within the ring exists after the
## first frame (instant layer: no worker plan), and none is built beyond the ring.
func test_a_camera_jump_shows_the_grass_within_the_ring_in_the_first_frame() -> void:
	var grass := _view.vegetation().grass
	var grid := ImportedMap.find(Scenario.SUWALKI_MAP_ID).to_grid()
	var jump := MapScale.to_units(2000.0)
	var target := Vector2.INF
	for c in grid.coords():
		if grid.get_terrain(c) != Terrain.Type.PLAINS:
			continue
		var w := Hex.to_world(c, _view.hex_size)
		var p := Vector2(w.x + 0.1, w.z - 0.1)
		if absf(p.distance_to(_target) - jump) < absf(target.distance_to(_target) - jump):
			target = p
	assert_true(absf(target.distance_to(_target) - jump) < 1.0, "open land ~2 km away")
	var ground := _view.vegetation_ground_height(target.x, target.y)
	_view.set_camera_target(target)
	_view.set_camera_position(Vector3(target.x, ground + 0.003, target.y))
	_view._process(0.016)
	var ring := grass.ring()
	var layer := grass.layer()
	var built := {}
	for node in grass.nodes():
		built[node.get_meta(&"chunk")] = true
	var expected := 0
	var size := GpuGrassField.CHUNK
	for x in range(floori((target.x - ring) / size) - 1, floori((target.x + ring) / size) + 2):
		for z in range(floori((target.y - ring) / size) - 1, floori((target.y + ring) / size) + 2):
			var chunk := Vector2i(x, z)
			var inside := layer.chunk_rect(chunk).intersects(layer.area)
			if _gap(layer.chunk_rect(chunk), target) <= ring and inside:
				expected += 1
				assert_true(built.has(chunk), "grass chunk %s after one frame" % chunk)
	assert_true(expected >= 4, "%d grass chunks within the ring" % expected)
	var build_ring := _view.vegetation().chunks.build_radius(GpuGrassField.LAYER)
	for chunk: Vector2i in built:
		assert_true(
			_gap(layer.chunk_rect(chunk), target) <= build_ring + size,
			"no chunk beyond the build ring + a chunk: %s" % chunk
		)


## TASK-217d: after a ~2 km camera jump onto fields every crop chunk within the range exists after
## the first frame (instant layer: no worker plan) and holds standing segments by the reference.
func test_a_camera_jump_shows_the_crops_within_the_range_in_the_first_frame() -> void:
	var crops := _view.vegetation().crops
	assert_true(crops.is_built(), "the crop layer exists on HIGH")
	var grid := ImportedMap.find(Scenario.SUWALKI_MAP_ID).to_grid()
	var jump := MapScale.to_units(2000.0)
	var target := Vector2.INF
	for c in grid.coords():
		if grid.get_terrain(c) != Terrain.Type.FIELDS:
			continue
		# In the middle of farmland: most neighbours are fields too.
		var around := 0
		for n in Hex.neighbors(c):
			if grid.has_tile(n) and grid.get_terrain(n) == Terrain.Type.FIELDS:
				around += 1
		if around < 3:
			continue
		var w := Hex.to_world(c, _view.hex_size)
		var p := Vector2(w.x + 0.1, w.z - 0.1)
		if absf(p.distance_to(_target) - jump) < absf(target.distance_to(_target) - jump):
			target = p
	assert_true(absf(target.distance_to(_target) - jump) < 8.0, "fields ~2 km away")
	var ground := _view.vegetation_ground_height(target.x, target.y)
	_view.set_camera_target(target)
	_view.set_camera_position(Vector3(target.x, ground + 0.003, target.y))
	_view._process(0.016)
	var ring := crops.ring()
	var layer := crops.layer()
	var built := {}
	for node in crops.nodes():
		built[node.get_meta(&"chunk")] = true
	var expected := 0
	var segments := 0
	var size := CropPlantField.CHUNK
	for x in range(floori((target.x - ring) / size) - 1, floori((target.x + ring) / size) + 2):
		for z in range(floori((target.y - ring) / size) - 1, floori((target.y + ring) / size) + 2):
			var chunk := Vector2i(x, z)
			var inside := layer.chunk_rect(chunk).intersects(layer.area)
			if _gap(layer.chunk_rect(chunk), target) <= ring and inside:
				expected += 1
				assert_true(built.has(chunk), "crop chunk %s after one frame" % chunk)
				segments += crops.chunk_segments(chunk).size()
	assert_true(expected >= 4, "%d crop chunks within the range" % expected)
	assert_true(segments > 0, "%d standing segments in the ring" % segments)


## TASK-189 (ADR 0027): after a ~2 km camera jump every impostor chunk within 1 km exists after
## the first frame (the GPU-placed layer builds in the scan), and so does every full tree chunk.
func test_a_camera_jump_shows_the_impostors_within_1_km_in_the_first_frame() -> void:
	var forest := _view.vegetation().forest
	var grid := ImportedMap.find(Scenario.SUWALKI_MAP_ID).to_grid()
	var jump := MapScale.to_units(2000.0)
	var target := Vector2.INF
	for c in grid.coords():
		if grid.get_terrain(c) != Terrain.Type.FOREST:
			continue
		var w := Hex.to_world(c, _view.hex_size)
		var p := Vector2(w.x + 0.4, w.z - 0.3)
		if absf(p.distance_to(_target) - jump) < absf(target.distance_to(_target) - jump):
			target = p
	assert_true(absf(target.distance_to(_target) - jump) < 1.0, "a forest ~2 km away")
	var ground := _view.vegetation_ground_height(target.x, target.y)
	var started := Time.get_ticks_usec()
	_view.set_camera_target(target)
	var scan_ms := (Time.get_ticks_usec() - started) / 1000.0
	_view.set_camera_position(
		Vector3(target.x, ground, target.y) + CameraMath.camera_offset(0.7, 1.2)
	)
	_view._process(0.016)
	var first_ms := (Time.get_ticks_usec() - started) / 1000.0
	var reach := MapScale.to_units(1000.0)
	var expected := 0
	var layer := forest.impostor_layer()
	var built := {}
	for node in forest.impostor_nodes():
		built[node.get_meta(&"chunk")] = true
	for x in range(floori((target.x - reach) / 2.0), floori((target.x + reach) / 2.0) + 1):
		for z in range(floori((target.y - reach) / 2.0), floori((target.y + reach) / 2.0) + 1):
			var chunk := Vector2i(x, z)
			if layer.distance_to(chunk, target) > reach:
				continue
			var rect := layer.chunk_rect(chunk)
			var forested := forest.fill().mask_any(rect.grow(forest.fill().spacing))
			if not rect.intersects(layer.area) or not forested:
				continue
			expected += 1
			assert_true(built.has(chunk), "impostor chunk %s after one frame" % chunk)
	assert_true(expected > 10, "%d forest chunks within 1 km" % expected)
	# The full trees around the camera are derived from the cells every frame (TASK-221): nothing is
	# planned and nothing is built, so the trees around the new camera are there at once.
	assert_true(
		forest.full_trees_around(_low_camera(target)).size() > 10,
		"full trees around the camera after a jump"
	)
	print("Forest jump: target update %.1f ms, first frame %.1f ms" % [scan_ms, first_ms])
	# Back to the shared view of the other tests.
	_view.set_camera_target(_target)
	var back := _view.vegetation_ground_height(_target.x, _target.y)
	_view.set_camera_position(
		Vector3(_target.x, back, _target.y) + CameraMath.camera_offset(0.7, 1.2)
	)
	_view.finish_chunks(_target)


## TASK-217a (ADR 0033): after a ~2 km camera jump every shrub chunk (near meshes and impostors)
## within 600 m of the camera exists after the first frame: the GPU-placed layers build in the
## scan and in process(), nothing is planned.
func test_a_camera_jump_shows_the_shrubs_within_600_m_in_the_first_frame() -> void:
	var jump := MapScale.to_units(2000.0)
	var target := _target + Vector2(jump, 0.0)
	var rect := _view.vegetation().shrubs.masks.area
	if not rect.has_point(target):
		target = _target - Vector2(jump, 0.0)
	var ground := _view.vegetation_ground_height(target.x, target.y)
	var started := Time.get_ticks_usec()
	_view.set_camera_target(target)
	_view.set_camera_position(
		Vector3(target.x, ground, target.y) + CameraMath.camera_offset(0.7, 1.2)
	)
	_view._process(0.016)
	var first_ms := (Time.get_ticks_usec() - started) / 1000.0
	var camera_chunks := _view.vegetation().chunks
	var position := _view.vegetation().camera_position
	var centre := Vector2(position.x, position.z)
	var reach := MapScale.to_units(600.0)
	var expected := 0
	for id: StringName in [ShrubField.NEAR_LAYER, ShrubField.IMPOSTOR_LAYER]:
		var layer := camera_chunks.layer(id)
		var wanted := minf(reach, camera_chunks.build_radius(id))
		var first := layer.chunk_at(centre.x - wanted, centre.y - wanted)
		var last := layer.chunk_at(centre.x + wanted, centre.y + wanted)
		for x in range(first.x, last.x + 1):
			for z in range(first.y, last.y + 1):
				var chunk := Vector2i(x, z)
				if layer.distance_to(chunk, centre) > wanted:
					continue
				if not layer.chunk_rect(chunk).intersects(layer.area):
					continue
				expected += 1
				assert_true(
					camera_chunks.is_live(id, chunk), "%s chunk %s after one frame" % [id, chunk]
				)
	print("Shrub jump: first frame %.1f ms, %d chunks within 600 m" % [first_ms, expected])
	assert_true(expected > 20, "%d shrub chunks within 600 m" % expected)
	_view.set_camera_target(_target)
	var back := _view.vegetation_ground_height(_target.x, _target.y)
	_view.set_camera_position(
		Vector3(_target.x, back, _target.y) + CameraMath.camera_offset(0.7, 1.2)
	)
	_view.finish_chunks(_target)


## TASK-217a: on a map with rivers the riparian planner still plans shrubs, but the scatter chunks
## take none of them (the GPU shrubs stand on the banks instead); its alders stay.
func test_riparian_shrubs_are_left_to_the_gpu_layer() -> void:
	var foliage := _view.foliage()
	var grid := ImportedMap.find(Scenario.SUWALKI_MAP_ID).to_grid()
	var checked := 0
	for line in FeatureRibbonPlanner.lines(grid, FeatureRibbonPlanner.Kind.RIVER):
		var p := line[line.size() / 2]
		var chunk := Vector2i((p / TreeField.CHUNK_SIZE).floor())
		var rect := Rect2(Vector2(chunk) * TreeField.CHUNK_SIZE, Vector2.ONE * TreeField.CHUNK_SIZE)
		var riparian := RiparianPlanner.plan(grid, _view.surface(), null, rect)
		if (riparian["edge_shrubs"] as Array).is_empty():
			continue
		var plan := foliage._plan_source(chunk)
		assert_eq((plan["edge_shrubs"] as Array).size(), 0, "chunk %s" % chunk)
		assert_eq((plan["bushes"] as Array).size(), 0, "chunk %s" % chunk)
		checked += 1
		if checked >= 2:
			break
	assert_true(checked > 0, "a chunk with riparian shrubs")


## TASK-217a: the shrub masks of the whole map are built once at load, cheaply (no per-shrub work).
func test_the_shrub_masks_build_once_and_fast() -> void:
	var shrubs := _view.vegetation().shrubs
	var started := Time.get_ticks_usec()
	var masks := VegetationMasks.from_map(
		_view._grid,
		shrubs.masks.area,
		_view.vegetation().forest.fill(),
		_view.land_cover,
		_view._parcels,
		shrubs.lattice().water().network,
		null,
		_view.vegetation().line_hedges()
	)
	var ms := (Time.get_ticks_usec() - started) / 1000.0
	print("Shrub masks: %d x %d texels in %.0f ms" % [masks.size.x, masks.size.y, ms])
	assert_eq(masks.habitat_image().get_data(), shrubs.masks.habitat_image().get_data())
	assert_true(ms < 3000.0, "masks built in %.0f ms" % ms)


## TASK-223g: the real water has a riparian belt in the masks, and no field stands in it (the
## parcels of the drawn map were erased under it at load).
func test_the_riparian_belt_lies_along_the_water_and_fields_stop_at_it() -> void:
	var masks := _view.vegetation().shrubs.masks
	var counts := {}
	var belt_with_field := 0
	var belt_on_fields := 0
	var bytes := masks.habitat_image().get_data()
	var parcels := _view._parcels
	var stride := masks.size.x
	for pz in range(0, masks.size.y, 2):
		for px in range(0, stride, 2):
			var value := bytes[pz * stride + px]
			var code := VegetationMasks.code_of(value)
			counts[code] = int(counts.get(code, 0)) + 1
			if (
				code >= VegetationMasks.Habitat.RIPARIAN_OUTER
				and code <= VegetationMasks.Habitat.RIPARIAN_NEAR
				and parcels != null
			):
				var at := (
					masks.area.position + (Vector2(px, pz) + Vector2(0.5, 0.5)) / masks.per_unit
				)
				belt_on_fields += 1
				if (
					parcels.kind_at_metres(
						at.x * MapScale.metres_per_unit, at.y * MapScale.metres_per_unit
					)
					!= 0
				):
					belt_with_field += 1
	print(
		(
			"Suwalki habitat codes (every 2nd texel): %s, belt with a field %d of %d"
			% [counts, belt_with_field, belt_on_fields]
		)
	)
	for code in [
		VegetationMasks.Habitat.RIPARIAN_OUTER,
		VegetationMasks.Habitat.RIPARIAN_MID,
		VegetationMasks.Habitat.RIPARIAN_NEAR
	]:
		assert_true(int(counts.get(code, 0)) > 1000, "belt zone %d on the map" % code)
	# A real parcel's exact edge line reads the label 1.5 pixels beyond it (ParcelMap.label_at_metres),
	# which can lie in the next texel: the belt's outer rim keeps a sliver.
	assert_true(
		belt_with_field < belt_on_fields * 0.03, "fields end at the belt: %d" % belt_with_field
	)


## TASK-217a: the shrubs near the camera target stand on the drawn near terrain (the near-height
## window the shaders read), not on the lattice: the window's height equals the drawn near mesh.
func test_shrubs_stand_on_the_drawn_near_terrain() -> void:
	var shrubs := _view.vegetation().shrubs
	var cache := shrubs.near_heights()
	assert_true(cache != null, "a near-height window")
	cache.update(_target)
	var rules := shrubs.rules
	var rect := Rect2(_target - Vector2.ONE * NEAR_REACH, Vector2.ONE * 2.0 * NEAR_REACH)
	var checked := 0
	var worst := 0.0
	for shrub in rules.plan_rect(rect.grow(-NEAR_REACH * 0.5)):
		var p: Vector3 = shrub["position"]
		var drawn := _view.terrain_near().drawn_height_at(p.x, p.z)
		var cached := cache.height_at(p.x, p.z)
		if is_nan(drawn) or is_nan(cached):
			continue
		worst = maxf(worst, absf(drawn - cached))
		checked += 1
	assert_true(checked > 50, "%d shrubs checked" % checked)
	assert_true(
		worst * MapScale.metres_per_unit < 0.1, "worst %.3f m" % (worst * MapScale.metres_per_unit)
	)
