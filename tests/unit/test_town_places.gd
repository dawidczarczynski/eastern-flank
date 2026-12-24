extends TestCase
## Graves, allotments, playgrounds, pitches, flower beds and weeds of the towns (TASK-274c).

const Green := preload("res://tests/unit/test_town_green.gd")
const Paving := preload("res://tests/unit/test_town_paving.gd")
const KIND := TownPlaces.Kind
const PROP := TownPlaces.Prop
const GROUND := TownGroundRules.Ground
const SEED := 20240518


func after_each() -> void:
	Paving._alive.clear()


static func area_of(kind: String, ring: PackedVector2Array) -> TownArea:
	var area := TownArea.new()
	area.id = 7
	area.kind = Green.tag(kind)
	area.rings = [ring]
	return area


## The places of one polygon in a town of `zone` and `ground`.
static func places_of(
	kind: String, ring: PackedVector2Array, zone := 4, ground := GROUND.LAWN, houses: Array = []
) -> TownPlaces:
	var town := Paving.Town.new().fill(Rect2(0, 0, 250, 250), zone, ground)
	town.add_area(7, Green.tag(kind), ring)
	var map := Green.green_of(town, [], houses)
	return TownPlaces.plan(map, BuildingFootprints.new(Paving.buildings_of(houses)), SEED)


## `rect` turned by `angle` round its middle.
static func turned(rect: Rect2, angle: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in Green.ring(rect):
		out.append((p - rect.get_center()).rotated(angle) + rect.get_center())
	return out


static func items_of(places: TownPlaces, kind: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for piece in places.piece_count():
		if int(places.pieces[piece].z) != kind:
			continue
		for slot in int(places.pieces[piece].w):
			var item := places.item(piece, slot)
			if not item.is_empty():
				out.append(item)
	return out


func test_a_cemetery_has_parallel_rows_inside_it() -> void:
	for angle: float in [0.0, 0.4]:
		var ring := turned(Rect2(60, 60, 100, 60), angle)
		var places := places_of("landuse=cemetery", ring)
		var axis := Vector2.RIGHT.rotated(angle)
		var rows := {}
		var spots := 0
		for piece in places.piece_count():
			for slot in int(places.pieces[piece].w):
				spots += 0 if places.is_aisle(piece, slot) else 1
		var stones := items_of(places, KIND.STONE)
		for stone in stones:
			var p: Vector2 = stone["position"]
			assert_true(Geometry2D.is_point_in_polygon(p, ring), "%s is outside" % p)
			assert_true(absf(sin(float(stone["yaw"]) + angle)) < 0.01)
			rows[snappedf(axis.cross(p), 0.1)] = true
		var lines := rows.keys()
		lines.sort()
		for k in range(1, lines.size()):
			assert_true(absf(lines[k] - lines[k - 1] - 2.5) < 0.11)
		assert_true(lines.size() >= 22 and lines.size() <= 24, "%d rows" % lines.size())
		var filled := float(stones.size()) / spots
		assert_true(absf(filled - 0.85) < 0.04, "%.2f of the spots" % filled)


func test_no_grave_on_paving() -> void:
	var ring := Green.ring(Rect2(60, 60, 100, 60))
	for ground in [GROUND.ASPHALT, GROUND.TRODDEN]:
		var places := places_of("landuse=cemetery", ring, 4, ground)
		assert_eq(items_of(places, KIND.STONE).size(), 0, "ground %d" % ground)


func test_plots_do_not_overlap_and_have_one_shed_and_two_trees() -> void:
	var ring := turned(Rect2(40, 40, 160, 120), 0.3)
	var places := places_of("landuse=allotments", ring)
	assert_true(places.plots.size() >= 30, "%d plots" % places.plots.size())
	var lines := TreeLines.new(SEED, func(_x: float, _z: float) -> float: return 1.0)
	lines.add_runs(places.orchards, TreeLines.Kind.ORCHARD)
	var trees: Array[Vector2] = []
	for piece in lines.piece_count():
		for tree in lines.piece_trees(piece):
			var at: Vector3 = tree["position"] * MapScale.metres_per_unit
			trees.append(Vector2(at.x, at.z))
	var grown := 0
	for n in places.plots.size():
		var plot := places.plots[n]
		var sheds := 0
		for shed: Array in places.sheds:
			sheds += 1 if Geometry2D.is_point_in_polygon(shed[0], plot) else 0
		assert_true(sheds <= 1, "%d sheds" % sheds)
		for p in trees:
			grown += 1 if Geometry2D.is_point_in_polygon(p, plot) else 0
		for corner in plot:
			assert_true(TownPlaces._inset(area_of("landuse=allotments", ring), corner) > -0.2)
		for other in range(n + 1, places.plots.size()):
			for part in Geometry2D.intersect_polygons(plot, places.plots[other]):
				var box := TownPlaces._box(part)
				assert_true(minf(box.size.x, box.size.y) < 0.05, "plots %d and %d" % [n, other])
	assert_eq(places.sheds.size(), places.plots.size())
	assert_eq(grown, places.plots.size() * 2)


func test_a_playground_has_one_group() -> void:
	var counts := {}
	for size: float in [11.0, 16.0, 40.0]:
		var ring := Green.ring(Rect2(60, 60, size, size))
		var places := places_of("leisure=playground", ring, 3)
		counts[size] = places.props.size()
		assert_true(places.props.size() >= 3 and places.props.size() <= 5, "%s" % counts)
		for prop: Array in places.props:
			assert_true(prop[2] <= PROP.SEESAW)
			assert_true(Geometry2D.is_point_in_polygon(prop[0], ring))
	assert_eq(places_of("leisure=playground", Green.ring(Rect2(60, 60, 9, 9)), 3).props.size(), 0)


func test_a_pitch_has_lines_and_two_goals_inside() -> void:
	for angle: float in [0.0, 0.5]:
		var ring := turned(Rect2(60, 60, 100, 60), angle)
		var area := area_of("leisure=pitch", ring)
		var field := TownPitches.field_of(area, TownGreenRules.shipped())
		assert_eq(TownPitches.lines_of(field).size(), 5)
		for line in TownPitches.lines_of(field):
			for p in line:
				assert_true(Geometry2D.is_point_in_polygon(p, ring), "%s" % p)
		var goals := places_of("leisure=pitch", ring).props
		assert_eq(goals.size(), 2)
		for goal: Array in goals:
			assert_eq(goal[2], PROP.GOAL_BIG)
			assert_true(Geometry2D.is_point_in_polygon(goal[0], ring))
	var small := Green.ring(Rect2(60, 60, 25, 15))
	assert_true(
		TownPitches.field_of(area_of("leisure=pitch", small), TownGreenRules.shipped()).is_empty()
	)
	assert_eq(places_of("leisure=pitch", small).props.size(), 0)


func test_beds_stand_in_parks_and_planters_on_paved_squares() -> void:
	var ring := Green.ring(Rect2(0, 0, 240, 240))
	var park := places_of("leisure=park", ring, 2)
	assert_true(park.beds.size() >= 9 and park.beds.size() <= 26, "%d beds" % park.beds.size())
	for bed: Array in park.beds:
		assert_eq(bed[2], PROP.BED)
	var square := places_of("place=square", ring, 1, GROUND.SETTS)
	assert_true(square.beds.size() >= 9)
	for bed: Array in square.beds:
		assert_eq(bed[2], PROP.PLANTER)
	assert_eq(places_of("leisure=park", ring, 2, GROUND.SETTS).beds.size(), 0)
	var flowers := items_of(park, KIND.FLOWER)
	assert_true(flowers.size() > park.beds.size() * 40, "%d flowers" % flowers.size())


func test_the_plan_is_the_same_every_time() -> void:
	var ring := Green.ring(Rect2(60, 60, 100, 60))
	var a := places_of("landuse=cemetery", ring)
	var b := places_of("landuse=cemetery", ring)
	assert_eq(a.vertices, b.vertices)
	assert_eq(a.pieces, b.pieces)


## The herbs of `side` x `side` metres of `ground` in `zone`.
static func herbs_on(
	ground: int, zone: int, table: TownGreenRules = null, side := 128
) -> Array[Dictionary]:
	var town := Paving.Town.new().fill(Rect2(0, 0, 200, 200), zone, ground)
	var herbs := TownHerbs.new(Green.green_of(town, [], [], table), SEED)
	var out: Array[Dictionary] = []
	for x in side:
		for y in side:
			var herb := herbs.cell_herb(Vector2i(x, y))
			if not herb.is_empty():
				out.append(herb)
	return out


func test_goldenrod_grows_on_rough_ground_only() -> void:
	for ground in range(0, 9):
		var found := herbs_on(ground, 6, null, 64).size()
		assert_eq(found > 0, ground in [6, 7], "%d on ground %d" % [found, ground])


func test_the_density_of_the_weeds_is_a_number_of_the_table() -> void:
	var table: TownGreenRules = TownGreenRules.shipped().duplicate()
	var full := herbs_on(GROUND.SCRUB, 6, table).size()
	assert_true(absf(full / (128.0 * 128.0 * table.herb_per_m2) - 1.0) < 0.35, "%d" % full)
	table.herb_per_m2 *= 0.5
	var half := herbs_on(GROUND.SCRUB, 6, table).size()
	assert_true(absf(float(half) / full - 0.5) < 0.05, "%d of %d" % [half, full])
	table.herb_per_m2 = 0.0
	assert_eq(herbs_on(GROUND.SCRUB, 6, table).size(), 0)
	assert_false(TownHerbs.wanted(table))


func test_the_shader_has_the_same_layout_and_constants() -> void:
	var cells := FileAccess.get_file_as_string(TownPlacesField.SHADER_CELLS)
	assert_true(cells.contains(TownPlacesField.block_layout().glsl("TownPlacesBlock", 3)))
	for list: String in TownPlacesField.List:
		var line := "const int LIST_%s = %d;" % [list, TownPlacesField.List[list]]
		assert_true(cells.contains(line), line)
	var text := FileAccess.get_file_as_string("res://assets/shaders/town_places.gdshaderinc")
	var wanted := {
		"const uint PLACE_ITEM_SALT = %du": TownPlaces.ITEM_SALT,
		"const int PLACE_PART_STANDS = %d;": TownPlaces.PART_STANDS,
		"const int PLACE_PART_MODEL = %d;": TownPlaces.PART_MODEL,
		"const int PLACE_PART_TINT = %d;": TownPlaces.PART_TINT,
		"const int PLACE_PART_COLOUR = %d;": TownPlaces.PART_COLOUR,
		"const int PLACE_PART_WIDE = %d;": TownPlaces.PART_WIDE,
		"const int PLACE_PART_TALL = %d;": TownPlaces.PART_TALL,
		"const int PLACE_PART_ALONG = %d;": TownPlaces.PART_ALONG,
		"const int PLACE_PART_ACROSS = %d;": TownPlaces.PART_ACROSS,
		"const uint HERB_POINT_SALT = %du": TownHerbs.POINT_SALT,
		"const uint HERB_VALUE_SALT = %du": TownHerbs.VALUE_SALT,
		"const uint HERB_PATCH_SALT = %du": TownHerbs.PATCH_SALT,
		"const uint HERB_KIND_SALT = %du": TownHerbs.KIND_SALT,
		"const float HERB_JITTER = %s;": TownHerbs.JITTER,
		"const float HERB_PATCH_FROM = %s;": TownHerbs.PATCH_FROM,
		"const float HERB_PATCH_FULL = %s;": TownHerbs.PATCH_FULL,
		"const float HERB_KIND_WAVES = %s;": TownHerbs.KIND_WAVES,
	}
	for line: String in wanted:
		assert_true(text.contains(line % wanted[line]), line % wanted[line])
	for formula: String in [
		"(start + slot) % (grave_lap.x + grave_lap.y) >= grave_lap.x",
		"veg_unit(h, PLACE_PART_STANDS) >= grave_share || !place_grave_ground(p)",
		"custom.r = veg_unit(h, PLACE_PART_MODEL) < grave_cross_share ? 1.0 : 0.0;",
		"mix(0.85, 1.1, veg_unit(h, PLACE_PART_WIDE)), mix(0.75, 1.2, veg_unit(h, PLACE_PART_TALL))",
		"size = vec3(around.w * metres_per_unit, hedge_size.y, hedge_size.x);",
		"scatter_polyline_at(first, int(head.y), (float(slot) + 0.5) * around.w)",
		"vec2 room = bed_size * 0.86;",
		"room = planter_size.xy * 0.8;",
		"vec2(veg_unit(h, PLACE_PART_ALONG) - 0.5, across - 0.5) * room / metres_per_unit;",
		"p = bed.xy + vec2(at.x * c + at.y * s, -at.x * s + at.y * c);",
		"(int(veg_unit(of_bed, PLACE_PART_MODEL) * 3.0) + int(floor(across * 2.0))) % 3",
		"size = vec3(tall * 1.2, tall, tall * 1.2);",
		"(ground >= TOWN_SOFT_FIRST && ground < 8)) && town_keep(c) < TOWN_KEEP_PLANTS;",
		"chance * smoothstep(HERB_PATCH_FROM, HERB_PATCH_FULL, patch_noise)",
		"herb_patch * HERB_KIND_WAVES, HERB_KIND_SALT) < herb_goldenrod ? 0 : 1;",
		"tall = mix(limits.x, limits.y, veg_unit(h, 1));",
	]:
		assert_true(text.contains(formula), formula)
	for kind: String in TownPlaces.Kind:
		assert_true(text.contains("const int PLACE_%s = %d;" % [kind, TownPlaces.Kind[kind]]), kind)


func test_no_model_has_more_than_300_triangles() -> void:
	var rules := TownGreenRules.shipped()
	for list in TownPlacesField.List.size():
		var arrays := TownPlaceMeshes.mesh_of(list, rules).surface_get_arrays(0)
		var count := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		if list != TownPlacesField.List.PROP:
			assert_true(count <= 60, "%s: %d" % [TownPlacesField.NAMES[list], count])
			continue
		var tags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		for prop in PROP.COUNT:
			var own := 0
			for t in tags:
				own += 1 if int(t.x) == prop else 0
			assert_true(own > 0 and own / 3 <= 300, "prop %d: %d" % [prop, own / 3])


func test_no_list_can_overflow_and_none_is_needed_without_weeds() -> void:
	var made := places_of("landuse=cemetery", Green.ring(Rect2(60, 60, 100, 60)))
	var caps := TownPlacesField.capacities(made)
	var stones := 0
	for piece in made.piece_count():
		stones += int(made.pieces[piece].w)
	assert_true(caps[TownPlacesField.List.STONE_LITE] >= stones)
	assert_true(caps[TownPlacesField.List.HERB] > 0)
	for number: StringName in [&"herb_per_m2", &"herb_range_m"]:
		made.rules = TownGreenRules.shipped().duplicate()
		made.rules.set(number, 0.0)
		assert_false(TownHerbs.wanted(made.rules), number)
		assert_eq(TownPlacesField.capacities(made)[TownPlacesField.List.HERB], 0, number)


func test_no_flower_grows_without_a_density_or_a_range() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 250, 250), 2)
	town.add_area(7, Green.tag("leisure=park"), Green.ring(Rect2(0, 0, 240, 240)))
	for number: StringName in [&"flower_per_m2", &"flower_range_m"]:
		var table: TownGreenRules = TownGreenRules.shipped().duplicate()
		table.set(number, 0.0)
		var places := TownPlaces.plan(Green.green_of(town, [], [], table), null, SEED)
		assert_true(places.beds.size() > 5, "the beds stay")
		assert_eq(items_of(places, KIND.FLOWER).size(), 0, number)
		assert_eq(TownPlacesField.capacities(places)[TownPlacesField.List.FLOWER], 0, number)


func test_fruit_trees_keep_off_streets_houses_and_hard_ground() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 250, 250), 4)
	town.fill(Rect2(256, 0, 250, 250), 4, GROUND.ASPHALT)
	town.add_area(7, Green.tag("landuse=allotments"), Green.ring(Rect2(20, 20, 400, 210)))
	var across := {"class": 5, "points": PackedVector2Array([Vector2(96, 2), Vector2(96, 248)])}
	var house := Rect2(120, 60, 10, 40)
	var map := Green.green_of(town, [across], [house])
	var places := TownPlaces.plan(map, BuildingFootprints.new(Paving.buildings_of([house])), SEED)
	var lines := TreeLines.new(SEED, func(_x: float, _z: float) -> float: return 1.0)
	lines.add_runs(places.orchards, TreeLines.Kind.ORCHARD)
	var sides := {}
	var total := 0
	for piece in lines.piece_count():
		for tree in lines.piece_trees(piece):
			var at: Vector3 = tree["position"] * MapScale.metres_per_unit
			var p := Vector2(at.x, at.z)
			assert_true(absf(p.x - 96.0) > 4.0, "%s is on the road" % p)
			assert_true(p.distance_to(p.clamp(house.position, house.end)) > 3.0, "%s: house" % p)
			assert_true(p.x < 256.0, "%s is on asphalt" % p)
			sides[floori(p.x / 80.0)] = true
			total += 1
	assert_true(total > 40 and sides.size() == 4, "%d trees, %s" % [total, sides])


func test_the_layer_sleeps_away_from_the_towns() -> void:
	var made := places_of("landuse=cemetery", Green.ring(Rect2(60, 60, 100, 60)))
	var mpu := MapScale.metres_per_unit
	assert_true(made.near(Vector2(110, 90) / mpu))
	assert_true(made.near(Vector2(110, 90 + 250) / mpu), "within its range")
	assert_false(made.near(Vector2(110, 1200) / mpu))
