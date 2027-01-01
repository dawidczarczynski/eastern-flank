extends TestCase
## The rivers of the battle look (TASK-331): the lakes' water, ripples that run downstream, no seam
## at a mouth, reeds and stones by the lakes' rules and off every way. On the real rivers, bridges,
## roads and railways of the contact battle, and on a small stream between two lakes.

const Mouths := preload("res://tests/unit/test_water_mouths.gd")
const REEDS := "res://assets/shaders/scene_reeds.gdshaderinc"
const WATER := "res://assets/shaders/scene_water.gdshaderinc"

static var _water: WaterTerrain
static var _ways: ShoreKeepOff
static var _roads: RoadGeometry
static var _rails: RailGeometry
static var _shore: ShoreField
static var _props: ShoreProps
static var _arrays: Array


func before_all() -> void:
	MapScale.apply_map_id(&"suwalki_tactical")
	var factions: Array[StringName] = [&"poland", &"russia"]
	var grid := Scenario.build("contact_battle", 1, factions).map.grid()
	var mpu := MapScale.metres_per_unit
	_water = WaterTerrain.for_grid(grid, mpu)
	_roads = grid.roads()
	_rails = grid.rails()
	_ways = ShoreKeepOff.make(_roads, _rails, _water.network)
	var clip := MapRing.playable_rect(grid, mpu)
	# The rivers alone (the lakes' depths take seconds and have their own test).
	_shore = ShoreField.new()
	_shore.rect_m = clip
	_shore.size = Vector2i((clip.size / _shore.texel_m).ceil())
	var scene := SceneWater.new()
	_shore.add_rivers(_water.network, _ways, scene.river_clear_of_ways_m, null, mpu)
	_props = ShoreProps.new()
	for reach in _water.network.reaches:
		_props._plan_river_stones(_water, null, _ways, scene, reach, clip)
	_arrays = WaterSurfaces.scene_reach_arrays(
		_water, WaterBankSettings.shipped(), WaterLookSettings.shipped(), scene
	)


func after_all() -> void:
	_water = null
	_ways = null
	_roads = null
	_rails = null
	_shore = null
	_props = null
	_arrays = []
	MapScale.reset()
	VisualScale.reset()


func after_each() -> void:
	SceneGround.apply(null)


# --- water --------------------------------------------------------------------------------------


func test_every_reach_has_the_new_water_and_its_ripples_run_downstream() -> void:
	var points := 0
	for r in _water.network.reaches.size():
		points += _water.network.reaches[r].points.size()
	var vertices: PackedVector3Array = _arrays[Mesh.ARRAY_VERTEX]
	assert_true(vertices.size() >= 2 * points, "streams have a surface too")
	var tangents: PackedFloat32Array = _arrays[Mesh.ARRAY_TANGENT]
	var uvs: PackedVector2Array = _arrays[Mesh.ARRAY_TEX_UV]
	var flows: PackedVector2Array = _arrays[Mesh.ARRAY_TEX_UV2]
	var checked := 0
	for i in range(0, vertices.size() - 2, 2):
		if uvs[i + 2].x <= uvs[i].x:
			continue  # the next reach
		assert_true(vertices[i + 2].y <= vertices[i].y + 1e-6, "the water falls along the strip")
		var here := (vertices[i] + vertices[i + 1]) * 0.5
		var next := (vertices[i + 2] + vertices[i + 3]) * 0.5
		var step := Vector2(next.x - here.x, next.z - here.z).normalized()
		var down := Vector2(tangents[i * 4], tangents[i * 4 + 2])
		# In a hairpin the direction at the point is the mean of its two legs.
		assert_true(down.dot(step) > 0.0, "downstream at %s: %s, %s" % [here, down, step])
		assert_true(flows[i].x > 0.0, "it moves")
		checked += 1
	assert_true(checked > 100, "%d places" % checked)
	# The pattern moves towards +x of the strip: what is at m now was `speed` seconds upstream.
	var text := FileAccess.get_file_as_string(WATER)
	assert_true(text.contains("vec2(m.x - speed * FLOW_CYCLE_S * f, m.y)"))


func test_rivers_and_lakes_share_shader_and_colours() -> void:
	SceneGround.apply(SceneLook.shipped())
	var look := WaterLookSettings.shipped()
	var banks := WaterBankSettings.shipped()
	var lake := WaterSurfaces.material(_water, banks, true, true, look)
	var river := WaterSurfaces.material(_water, banks, false, true, look)
	assert_true(lake.shader != river.shader)
	for shader: Shader in [lake.shader, river.shader]:
		assert_true(shader.code.contains('#include "%s"' % WATER))
	var same := 0
	for uniform: Dictionary in lake.shader.get_shader_uniform_list():
		var key: StringName = uniform["name"]
		assert_eq(river.get_shader_parameter(key), lake.get_shader_parameter(key), key)
		same += 1
	assert_true(same > 30, "%d uniforms" % same)
	assert_eq(river.get_shader_parameter(&"flow_scale"), 1.0)


## Far painted water mirrors the mood's own sky, not a fixed colour.
func test_painted_water_takes_the_sky_of_the_mood() -> void:
	var scene := SceneWater.new()
	var mood := BattleMood.new()
	var sky := WaterSurfaces.mean_sky(mood, scene)
	assert_true(sky.get_luminance() > mood.cloud_dark.get_luminance())
	assert_true(sky.get_luminance() < mood.cloud_light.get_luminance())
	mood.sky_energy = 0.5
	assert_true(WaterSurfaces.mean_sky(mood, scene).get_luminance() < sky.get_luminance())


func test_high_keeps_its_rivers() -> void:
	var banks := WaterBankSettings.shipped()
	var river := WaterSurfaces.material(_water, banks, false, true)
	assert_eq(river.shader, WaterSurfaces.SHADER)
	var high := WaterSurfaces.reach_arrays(_water, banks)
	assert_eq(WaterSurfaces._reaches_of(_water, banks, null, null), high)
	assert_true(high[Mesh.ARRAY_COLOR] == null)
	assert_true(
		(
			(high[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			< (_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		)
	)
	var field := ShoreField.new()
	field.size = Vector2i(2, 2)
	field.data.resize(8)
	assert_eq(field.image().get_format(), Image.FORMAT_RG8, "no river channels on LOW")


## From the tip of a lake's bay on a river has the lake's ripples (both shaders then compute the
## same), and its strip runs on under the lake; far from it it has its own.
func test_a_river_becomes_the_lake_before_it_meets_it() -> void:
	for outflow: bool in [false, true]:
		var mouths := Mouths.new()
		var net: WaterNetwork = mouths._stream_into_lake(outflow)
		var water := WaterTerrain.new()
		water.network = net
		water.metres_per_unit = 1.0
		var scene := SceneWater.new()
		var arrays := WaterSurfaces.scene_reach_arrays(
			water, WaterBankSettings.shipped(), WaterLookSettings.shipped(), scene
		)
		var tip := Mouths.SHORE_X - net.mouths[0].length_m
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var flows: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var custom: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
		var farthest := 0.0
		for i in vertices.size():
			farthest = maxf(farthest, vertices[i].x)
			if vertices[i].x > tip:
				assert_true(
					flows[i].y > 0.999, "lake ripples at %s: %f" % [vertices[i], flows[i].y]
				)
				assert_eq(custom[i * 4 + 3], 1.0, "whole at the mouth")
			elif vertices[i].x < tip - scene.river_mouth_m:
				assert_eq(flows[i].y, 0.0, "its own ripples at %s" % vertices[i])
		assert_true(farthest > Mouths.SHORE_X + 5.0, "under the lake: %f" % farthest)


## Where a river of the data is a polygon wider than the reach, the strip covers all of it: no bare
## bed beside it (the Czarna Hancza in Suwalki, two places).
func test_the_strip_covers_the_river_areas() -> void:
	var vertices: PackedVector3Array = _arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = _arrays[Mesh.ARRAY_INDEX]
	var mpu := MapScale.metres_per_unit
	var checked := 0
	var beside := 0
	for body in _water.network.bodies:
		if body.kind != WaterGeometry.PolygonKind.RIVER:
			continue
		var near: Array[PackedVector2Array] = []
		for t in range(0, indices.size(), 3):
			var corners := PackedVector2Array()
			for k in 3:
				var v := vertices[indices[t + k]] * mpu
				corners.append(Vector2(v.x, v.z))
			var box := Rect2(corners[0], Vector2.ZERO).expand(corners[1]).expand(corners[2])
			if box.intersects(body.box):
				near.append(corners)
		for x in range(int(body.box.position.x), int(body.box.end.x), 4):
			for y in range(int(body.box.position.y), int(body.box.end.y), 4):
				var p := Vector2(x, y)
				if not WaterGeom.inside(p, body.rings):
					continue
				checked += 1
				var reach := _water.network.nearest_reach(p, 60.0)
				beside += int(float(reach["distance"]) > float(reach["width"]) * 0.5)
				assert_true(_covered(near, p), "no water at %s" % p)
	assert_true(checked > 500 and beside > 50, "%d places, %d beside" % [checked, beside])


static func _covered(triangles: Array[PackedVector2Array], p: Vector2) -> bool:
	for c in triangles:
		if Geometry2D.point_is_inside_triangle(p, c[0], c[1], c[2]):
			return true
	return false


func test_nothing_stands_in_the_open_water_of_a_river_area() -> void:
	var checked := 0
	for body in _water.network.bodies:
		if body.kind != WaterGeometry.PolygonKind.RIVER:
			continue
		for x in range(int(body.box.position.x), int(body.box.end.x), 2):
			for y in range(int(body.box.position.y), int(body.box.end.y), 2):
				var p := Vector2(x, y)
				if not WaterGeom.inside(p, body.rings) or _to_bank(p, body) < 4.5:
					continue
				var shore := _shore.river_at(p)
				if not is_inf(shore.x):
					checked += 1
					assert_true(shore.x < -2.5, "%f m from the edge at %s" % [shore.x, p])
		for s in _props.stones:
			var p := Vector2(s.x, s.y)
			if WaterGeom.inside(p, body.rings):
				assert_true(_to_bank(p, body) < 2.5, "a stone in open water at %s" % p)
	assert_true(checked > 100, "%d places" % checked)


static func _to_bank(p: Vector2, body: WaterNetwork.Body) -> float:
	var least := INF
	for ring in body.rings:
		for i in ring.size():
			var near := Geometry2D.get_closest_point_to_segment(
				p, ring[i], ring[(i + 1) % ring.size()]
			)
			least = minf(least, near.distance_to(p))
	return least


## A reach that goes on where another ends carries its ripples on.
func test_ripples_run_on_from_reach_to_reach() -> void:
	var net := _water.network
	var starts := WaterSurfaces._flow_starts(net)
	var followed := 0
	for j in net.junctions:
		if j.kind != WaterNetwork.JunctionKind.CONFLUENCE or j.at_start:
			continue
		if j.position.distance_to(net.reaches[j.other].points[0]) <= WaterSurfaces.JOIN_M:
			followed += 1
			assert_true(starts[j.other] > 0.0)
	assert_eq(starts.size(), net.reaches.size())
	assert_eq(Array(starts).filter(func(v: float) -> bool: return v > 0.0).size() > 0, followed > 0)


func test_narrow_streams_are_calmer() -> void:
	SceneGround.apply(SceneLook.shipped())
	var river := WaterSurfaces.material(
		_water, WaterBankSettings.shipped(), false, true, WaterLookSettings.shipped()
	)
	assert_true(float(river.get_shader_parameter(&"calm_share")) < 1.0)
	assert_eq(river.get_shader_parameter(&"calm_width_m"), 6.0)
	var text := FileAccess.get_file_as_string(WATER)
	assert_true(
		text.contains(
			"mix(calm_share, 1.0, smoothstep(0.5 * calm_width_m, calm_width_m, 2.0 * reach.z))"
		)
	)


# --- reeds and stones ---------------------------------------------------------------------------


## Smallest distance of `p` to the edge of a road, a railway or a crossing, asked plainly.
static func _to_ways(p: Vector2) -> float:
	var least := INF
	var styles := RoadStyles.load_default()
	var first := 0
	for run in _roads.run_sizes.size():
		for k in range(first + 1, first + _roads.run_sizes[run]):
			var a := _roads.run_points[k - 1]
			var b := _roads.run_points[k]
			if Rect2(a, Vector2.ZERO).expand(b).grow(30.0).has_point(p):
				var near := Geometry2D.get_closest_point_to_segment(p, a, b)
				least = minf(least, near.distance_to(p) - _roads.run_width_m(run, styles) * 0.5)
		first += _roads.run_sizes[run]
	first = 0
	for size in _rails.run_sizes:
		for k in range(first + 1, first + size):
			var near := Geometry2D.get_closest_point_to_segment(
				p, _rails.run_points[k - 1], _rails.run_points[k]
			)
			least = minf(least, near.distance_to(p) - ShoreKeepOff.RAIL_HALF_M)
		first += size
	for crossing in _water.network.crossings:
		least = minf(least, crossing.position.distance_to(p) - crossing.length_m * 0.5)
	return least


func test_reeds_and_stones_keep_off_real_ways_and_bridges() -> void:
	var clip := _shore.rect_m
	var on_ways := 0
	# Where the ways cross the rivers: every road and railway leg that does.
	for crossing in _crossings():
		for k in 24:
			var p := crossing + Vector2.from_angle(k * 2.4) * (k * 0.25)
			if _to_ways(p) <= 0.0:
				on_ways += 1
				assert_true(is_inf(_shore.river_at(p).x), "reeds on a way at %s" % p)
	assert_true(on_ways > 100, "%d places on ways over rivers" % on_ways)
	assert_true(_props.stones.size() > 100, "%d stones" % _props.stones.size())
	for s in _props.stones:
		var p := Vector2(s.x, s.y)
		assert_true(clip.grow(5.0).has_point(p))
		assert_true(_to_ways(p) >= SceneWater.new().river_clear_of_ways_m - 0.01, "stone at %s" % p)


## Every place inside the clip where a road or a railway crosses a river.
static func _crossings() -> PackedVector2Array:
	var out := PackedVector2Array()
	for geometry: Array in [
		[_roads.run_points, _roads.run_sizes], [_rails.run_points, _rails.run_sizes]
	]:
		var points: PackedVector2Array = geometry[0]
		var first := 0
		for size: int in geometry[1]:
			for k in range(first + 1, first + size):
				var box := Rect2(points[k - 1], Vector2.ZERO).expand(points[k])
				var near := _water.network.segments_in(box.grow(1.0))
				for n in range(0, near.size(), 2):
					var reach := _water.network.reaches[near[n]]
					var hit: Variant = Geometry2D.segment_intersects_segment(
						points[k - 1],
						points[k],
						reach.points[near[n + 1]],
						reach.points[near[n + 1] + 1]
					)
					if hit != null and _shore.rect_m.has_point(hit):
						out.append(hit)
			first += size
	return out


## A ford is a crossing like a bridge.
func test_nothing_stands_in_a_ford() -> void:
	var net := WaterNetwork.new()
	var ford := WaterNetwork.Crossing.new()
	ford.kind = WaterNetwork.CrossingKind.FORD
	ford.position = Vector2(50.0, 20.0)
	ford.length_m = 14.0
	net.crossings.append(ford)
	var ways := ShoreKeepOff.make(null, null, net)
	assert_true(ways.blocked(Vector2(50.0, 26.5), 0.0))
	assert_true(ways.blocked(Vector2(50.0, 29.5), 3.0), "and beside it")
	assert_false(ways.blocked(Vector2(50.0, 31.0), 3.0))


func test_the_shore_follows_the_river() -> void:
	var found := 0
	for r in _water.network.reaches.size():
		var reach := _water.network.reaches[r]
		for i in range(1, reach.points.size() - 1):
			var shore := _shore.river_at(reach.points[i])
			if is_inf(shore.x):
				continue
			found += 1
			var half := reach.width[i] * 0.5
			assert_true(shore.x < 0.0, "in the water at %s" % reach.points[i])
			# Beside another river the field holds the nearer edge.
			if not _water.network.nearest_reach(reach.points[i], 20.0, r).is_empty():
				continue
			assert_true(absf(shore.y - half) < 1.0, "half width %f, %f" % [shore.y, half])
	assert_true(found > 100, "%d places" % found)


func test_reeds_are_thinner_on_narrow_water() -> void:
	var scene := SceneWater.new()
	var belt := WaterSurfaces.river_reeds(scene)
	assert_eq(scene.problem(), "")
	var last := 0.0
	for half: float in [1.0, 3.0, 6.0, 9.0]:
		var wide := 0.0
		for k in 100:
			var d := -k * 0.1
			if ShoreField.scene_river_reed_share(d, half, belt, 1.0, 1.0, 0.0) > 0.1:
				wide = k * 0.1
		assert_true(wide >= last and wide < half * 0.6, "%f m of %f" % [wide, half])
		last = wide
	assert_true(last > 1.5, "a belt on a wide river: %f" % last)
	assert_eq(ShoreField.scene_river_reed_share(0.7, 5.0, belt, 1.0, 1.0, 1.0), 0.0, "dry land")
	assert_eq(ShoreField.scene_river_reed_share(-0.2, 5.0, belt, -0.3, 1.0, 1.0), 0.0, "a bay")
	assert_true(ShoreField.scene_river_reed_share(0.2, 5.0, belt, 1.0, 1.0, 1.0) > 0.0, "the bank")


func test_the_twins_of_the_river_reeds_have_the_same_numbers() -> void:
	var shader := FileAccess.get_file_as_string(REEDS)
	var script := FileAccess.get_file_as_string("res://src/presentation/shore_field.gd")
	var number := RegEx.create_from_string("(?<![A-Za-z_])-?[0-9]+\\.[0-9]+")
	var found: Array[PackedStringArray] = []
	for body: String in [
		shader.get_slice("float scene_river_reed_share(", 1).get_slice("\n}", 0),
		script.get_slice("func scene_river_reed_share(", 1).get_slice("\n\n\n", 0)
	]:
		var numbers := PackedStringArray()
		for hit in number.search_all(body):
			numbers.append(hit.get_string())
		found.append(numbers)
	assert_true(found[0].size() > 15)
	assert_eq(found[0], found[1])
	assert_true(shader.contains("SCENE_RIVER_RANGE_M = %.1f;" % ShoreField.RIVER_RANGE_M))
	assert_true(shader.contains("SCENE_RIVER_HALF_STEP_M = %.1f;" % ShoreField.RIVER_HALF_STEP_M))
	assert_true(shader.contains("SCENE_RIVER_REED_LAND_M = %.1f;" % ShoreField.RIVER_REED_LAND_M))


func test_the_image_carries_the_rivers_beside_the_lakes() -> void:
	var field := ShoreField.new()
	field.size = Vector2i(2, 1)
	field.data = PackedByteArray([7, 9, 0, 0])
	field.rivers[1] = Vector2i(100, 35)
	var image := field.image()
	assert_eq(image.get_format(), Image.FORMAT_RGBA8)
	assert_eq(Array(image.get_data()).slice(0, 3), [7, 9, 0])
	assert_eq(Array(image.get_data()).slice(4), [0, 0, 100, 35])
