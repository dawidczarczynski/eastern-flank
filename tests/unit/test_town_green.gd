extends TestCase
## Where the plants of the towns may grow (TASK-274c): TownGreenRules' table, the byte maps of
## TownGreenMap and their GLSL twin.

const Paving := preload("res://tests/unit/test_town_paving.gd")
const ZONE := TownGroundRules.Zone
const GROUND := TownGroundRules.Ground
const HABITAT := TownGreenRules.Habitat
const KEEP := TownGreenRules.Keep
const INCLUDE := "res://assets/shaders/town_green.gdshaderinc"


func after_each() -> void:
	TownGreenMap.active = null
	Paving._alive.clear()


static func tag(name: String) -> int:
	return TownGroundRules.shipped().area_tags.find(name)


static func ring(rect: Rect2) -> PackedVector2Array:
	var a := rect.position
	var b := rect.end
	return PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])


## The green of `town` (metres = `units_m` a world unit) with `runs` (Dictionary as
## test_town_paving.street) and houses (Rect2 metres).
static func green_of(
	town: TownGround,
	runs: Array = [],
	houses: Array = [],
	table: TownGreenRules = null,
	rails: Array = []
) -> TownGreenMap:
	var map := TownGroundMap.of_ground(town, MapScale.metres_per_unit)
	var paving := {}
	if not runs.is_empty():
		var grid := HexGrid.new()
		grid.set_roads(Paving.roads_of(runs))
		paving = {
			"roads": grid.roads(),
			"courses": RoadRibbons.courses(grid),
			"widths": RoadDrawnWidths.of(grid),
		}
	if not rails.is_empty():
		paving["rails"] = rails
	var footprints := BuildingFootprints.new(Paving.buildings_of(houses))
	return TownGreenMap.make(map, footprints, paving, false, true, table)


## Houses of 10 x 10 m every `step` metres over `rect`: garden everywhere between them.
static func hamlet(rect: Rect2, step := 34.0) -> Array:
	var out: Array = []
	for x in floori(rect.size.x / step):
		for y in floori(rect.size.y / step):
			out.append(Rect2(rect.position + Vector2(x + 0.35, y + 0.35) * step, Vector2(10, 10)))
	return out


## Real field parcels (5 m pixels) over `field` (metres).
static func parcels_over(field: Rect2) -> ParcelMap:
	var map := ParcelMap.new()
	map.metres_per_pixel = 5.0
	map.origin_m = Vector2.ZERO
	map.image = Image.create_empty(120, 120, false, Image.FORMAT_RGB8)
	map.image.fill_rect(
		Rect2i((field.position / 5.0).floor(), (field.size / 5.0).ceil()), Color8(1, 0, 255)
	)
	return map


## Distance of `p` from the nearest of `houses`.
static func from_houses(p: Vector2, houses: Array) -> float:
	var nearest := INF
	for house: Rect2 in houses:
		nearest = minf(nearest, p.distance_to(p.clamp(house.position, house.end)))
	return nearest


func test_the_shipped_table_is_complete() -> void:
	assert_eq(TownGreenRules.shipped().problem(), "")


func test_zone_class_and_polygon_make_the_habitat() -> void:
	var rules := TownGreenRules.shipped()
	var none := TownGreenRules.Place.DEFAULT
	assert_eq(rules.habitat(ZONE.values()[3], GROUND.LAWN, none), HABITAT.ESTATE)
	assert_eq(rules.habitat(4, GROUND.LAWN, none), HABITAT.GARDEN)
	assert_eq(rules.habitat(7, GROUND.LAWN, none), HABITAT.GARDEN)
	assert_eq(rules.habitat(6, GROUND.ROUGH_GRASS, none), HABITAT.WASTE)
	for zone in [1, 2]:
		for ground in [GROUND.LAWN, GROUND.ROUGH_GRASS]:
			assert_eq(rules.habitat(zone, ground, none), HABITAT.NONE, "zone %d" % zone)
			assert_eq(rules.habitat(zone, ground, TownGreenRules.Place.PARK), HABITAT.PARK)
			assert_eq(rules.habitat(zone, ground, TownGreenRules.Place.SQUARE), HABITAT.PARK)
	for zone in 9:
		for ground in [1, 2, 3, 4, GROUND.TRODDEN]:
			for place in TownGreenRules.Place.size():
				assert_eq(rules.habitat(zone, ground, place), HABITAT.NONE, "hard or trodden")
	# Off the town ground only a polygon counts.
	assert_eq(rules.habitat(0, 0, none), HABITAT.NONE)
	assert_eq(rules.habitat(0, 0, TownGreenRules.Place.CEMETERY), HABITAT.PARK)


func test_polygons_are_filled_by_cell_centre_and_the_small_one_wins() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 200, 200), 4)
	town.add_area(1, tag("leisure=playground"), ring(Rect2(40, 40, 20, 20)))
	town.add_area(2, tag("leisure=park"), ring(Rect2(20, 20, 100, 80)))
	var map := green_of(town)
	var count := {}
	for at in map.size.x * map.size.y:
		count[map.place(at)] = int(count.get(map.place(at), 0)) + 1
	assert_eq(count.get(TownGreenRules.Place.PLAIN, 0), 25, "20 x 20 m")
	assert_eq(count.get(TownGreenRules.Place.PARK, 0), 25 * 20 - 25, "100 x 80 m without it")
	var mpu := MapScale.metres_per_unit
	assert_eq(map.habitat(map.cell_of(Vector2(50, 50) / mpu)), HABITAT.NONE)
	assert_eq(map.habitat(map.cell_of(Vector2(30, 30) / mpu)), HABITAT.PARK)
	assert_eq(map.habitat(map.cell_of(Vector2(150, 150) / mpu)), HABITAT.NONE, "no house near")
	assert_eq(map.cell_of(Vector2(-1, 3) / mpu), -1)


func test_the_levels_keep_their_distance_from_houses_and_paving() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 250, 250), 3)
	var house := Rect2(150, 40, 20, 30)
	var map := green_of(town, [Paving.street(3)], [house])
	var mpu := MapScale.metres_per_unit
	var rules := TownPavingRules.shipped()
	var half := 128.0
	var free := 0
	for k in 4000:
		var p := Vector2(fposmod(k * 37.17, 250.0), fposmod(k * 11.93, 250.0))
		var level := map.keep(map.cell_of(p / mpu))
		var from_house := p.distance_to(p.clamp(house.position, house.end))
		var from_axis := p.distance_to(Vector2(clampf(p.x, 10, 246), 128))
		if house.has_point(p):
			continue  # BuildingMask
		if level < KEEP.ESTATE:
			assert_true(from_house >= 6.0, "%s is %.1f m from the house" % [p, from_house])
			free += 1
		if level < KEEP.TREES:
			assert_true(from_house >= 4.0, "%s: %.1f m" % [p, from_house])
			assert_true(from_axis >= rules.reach_m(3, 3) + 3.0, "%s: %.1f m" % [p, from_axis])
			half = minf(half, from_axis)
	assert_true(free > 2000, "%d free points" % free)
	assert_true(half < 20.0, "trees may stand %.1f m from the street's axis" % half)


func test_a_garden_lies_round_a_house() -> void:
	var house := Rect2(100, 100, 12, 12)
	var town := Paving.Town.new().fill(Rect2(0, 0, 250, 250), 7)
	var map := green_of(town, [], [house])
	var mpu := MapScale.metres_per_unit
	var gardens := 0
	for k in 4000:
		var p := Vector2(fposmod(k * 37.17, 250.0), fposmod(k * 11.93, 250.0))
		var at := map.cell_of(p / mpu)
		var off := from_houses(p, [house])
		if map.habitat(at) == HABITAT.GARDEN:
			gardens += 1
			assert_true(off <= 25.0 + 3.0, "a garden %.1f m from the house" % off)
		if map.house(at) == TownGreenMap.BY_HOUSE:
			assert_true(off <= 14.0 + 3.0, "by the house at %.1f m" % off)
	assert_true(gardens > 100, "%d points in the garden" % gardens)


## What paved() really tells: the drawn sidewalk, not the room a street of its class may take.
func test_only_what_is_drawn_as_paving_is_paved() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 250, 250), 3)
	town.fill(Rect2(256, 0, 250, 250), 3, GROUND.ASPHALT)
	town.fill(Rect2(0, 256, 250, 250), 8)
	var runs := [Paving.street(3), Paving.street(3, 380.0)]
	var map := green_of(town, runs)
	var made: Array = Paving.paved(town, runs)
	var paving: TownPaving = made[0]
	var mpu := MapScale.metres_per_unit
	var paved := func(x: float, y: float) -> bool: return TownGreenMap.paved(x / mpu, y / mpu)
	TownGreenMap.active = map
	assert_false(paved.call(100.0, 135.0), "no paving is drawn")
	map.use_paving(paving, made[1])
	for run in 2:
		var look := paving.look(run)
		var axis: float = [128.0, 380.0][run]
		var i := look.interval_at(90.0)
		var walks := 0
		for side in 2:
			var lanes := look.side_at(i, 90.0, side)
			var beside := 1.0 if side == 1 else -1.0
			var inner := look.half[i] + lanes[TownPavingLook.Lane.INNER]
			var outer := look.half[i] + lanes[TownPavingLook.Lane.OUTER]
			var there := lanes[TownPavingLook.Lane.OUTER] > 0.0
			walks += 1 if there else 0
			if there:
				assert_true(paved.call(100.0, axis + beside * (inner + outer) * 0.5), "sidewalk")
				assert_false(paved.call(100.0, axis + beside * (outer + 0.5)), "behind it")
				if inner - look.half[i] > 1.5 and lanes[TownPavingLook.Lane.BAY] <= 0.0:
					assert_false(paved.call(100.0, axis + beside * (inner - 0.6)), "green strip")
			else:
				for off: float in [0.5, 2.0, 4.0]:
					assert_false(
						paved.call(100.0, axis + beside * (look.half[i] + off)),
						"the verge of the side without a sidewalk"
					)
		assert_eq(walks, 2 if run == 0 else 1, "run %d" % run)
	assert_false(paved.call(300.0, 60.0), "hard ground alone is no paving of ours")
	assert_false(paved.call(-900.0, 0.0), "off the map")


func test_cycle_paths_in_towns_are_kept_free_as_wide_as_painted() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 250, 250), 3)
	town.cycles = {1: true}
	var way := Paving.street(TownPaving.FOOT_CLASS)
	way["id"] = 1
	var map := green_of(town, [way])
	var mpu := MapScale.metres_per_unit
	for k in 200:
		var p := Vector2(12.0 + k, 128.0 + fposmod(k * 0.37, 2.0) - 1.0)
		assert_true(map.keep(map.cell_of(p / mpu)) >= KEEP.PLANTS, "%s" % p)


func test_the_paved_strips_of_a_village_reach_the_level_of_every_plant() -> void:
	var map := green_of(Paving.Town.new().fill(Rect2(0, 0, 250, 250), 8))
	var mpu := MapScale.metres_per_unit
	map.pave([[Vector2(20, 101), Vector2(200, 101), 1.0]])
	assert_eq(map.keep(map.cell_of(Vector2(100, 101) / mpu)), KEEP.PAVED)
	assert_eq(map.keep(map.cell_of(Vector2(100, 109) / mpu)), KEEP.FREE)


## (The byte maps' own level of the streets.)
func test_the_room_of_a_street_is_kept_free() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 250, 250), 3)
	town.fill(Rect2(256, 0, 250, 250), 3, GROUND.ASPHALT)
	town.fill(Rect2(0, 256, 250, 250), 7)
	var village := Paving.street(4, 380.0)
	var map := green_of(town, [Paving.street(3), village])
	var mpu := MapScale.metres_per_unit
	var level := func(x: float, y: float) -> int: return map.keep(map.cell_of(Vector2(x, y) / mpu))
	assert_eq(level.call(100.0, 128.0), KEEP.PLANTS)
	assert_eq(level.call(100.0, 135.0), KEEP.PLANTS, "its sidewalk")
	assert_eq(level.call(100.0, 160.0), KEEP.FREE)
	assert_eq(level.call(100.0, 392.0), KEEP.FREE, "a village street has none")


## start .. take_streets of MapView's build on worker threads: [the pipeline, its lines].
func _piped(runs: Array, stop_after := "", open: TreeLines = null) -> Array:
	var town := Paving.Town.new().fill(Rect2(0, 0, 500, 250), 3)
	var paving: TownPaving = null
	var index: RoadRibbonChunks = null
	if not runs.is_empty():
		var grid := HexGrid.new()
		grid.set_roads(Paving.roads_of(runs))
		index = RoadRibbonChunks.new(grid)
		paving = TownPaving.of(town, null)
		index.paving = paving
		Paving._alive.append(index)
	var ground := TownGroundMap.of_ground(town, MapScale.metres_per_unit)
	var green := TownGreen.start(ground, BuildingFootprints.new(null), paving, index, true)
	var lines := open
	if lines == null:
		lines = TreeLines.new(1, func(_x: float, _z: float) -> float: return 1.0)
	for step: Array in [
		[&"map", green.map_ready, green.take_map],
		[&"start", func() -> bool: return true, green.start_streets.bind(1)],
		[&"capacity", green.capacity_ready, green.take_capacity.bind(lines)],
		[&"streets", green.streets_ready, green.take_streets.bind(lines)],
	]:
		if stop_after == "before %s" % step[0]:
			break
		var tries := 0
		while not (step[1] as Callable).call() and tries < 5000:
			OS.delay_msec(1)
			tries += 1
		assert_true(tries < 5000, "%s never became ready" % step[0])
		(step[2] as Callable).call()
	return [green, lines]


func test_the_jobs_of_the_build_end_with_and_without_streets() -> void:
	var foot := {"class": 6, "points": PackedVector2Array([Vector2(60, 40), Vector2(60, 220)])}
	for runs: Array in [
		[], [foot], [Paving.street(3, 128.0, 10.0, 490.0)], [Paving.street(3), foot]
	]:
		var made := _piped(runs)
		var green: TownGreen = made[0]
		assert_true(green.places != null, "places are planned")
		assert_eq(green.streets != null, not runs.is_empty(), "%d runs" % runs.size())
		var wide: bool = not runs.is_empty() and runs[0]["class"] == 3
		assert_eq((made[1] as TreeLines).piece_count() > 0, wide, "%d runs" % runs.size())
		green.discard()
		assert_true(TownGreenMap.active == null, "nothing stays behind")


func test_the_houses_may_be_added_later() -> void:
	var town := TownGroundMap.of_ground(
		Paving.Town.new().fill(Rect2(0, 0, 250, 250), 4), MapScale.metres_per_unit
	)
	var prints := BuildingFootprints.new(Paving.buildings_of([Rect2(100, 100, 12, 10)]))
	var whole := TownGreenMap.make(town, prints, {}, false, true)
	var later := TownGreenMap.make(town, prints, {}, false, true, null, false)
	var at := whole.cell_of(Vector2(106, 105) / MapScale.metres_per_unit)
	assert_eq(whole.house(at), TownGreenMap.BY_HOUSE)
	assert_eq(later.house(at), 0)
	later.use_houses(later.make_houses(prints, false, true))
	for cell in whole.size.x * whole.size.y:
		if whole.house(cell) != later.house(cell):
			assert_eq(later.house(cell), whole.house(cell), "cell %d" % cell)
			return


func test_only_the_old_trees_on_the_sidewalk_go() -> void:
	var across: Array[PackedVector2Array] = []
	for x in 12:
		across.append(PackedVector2Array([Vector2(30 + x * 30, 60), Vector2(30 + x * 30, 200)]))
	var open := TreeLines.new(1, func(_x: float, _z: float) -> float: return 1.0)
	open.add_runs(across, TreeLines.Kind.ROAD)
	var before: Array[Dictionary] = []
	for piece in open.piece_count():
		before.append_array(open.piece_trees(piece))
	var made := _piped([Paving.street(3, 128.0, 10.0, 490.0)], "", open)
	var on := (made[0] as TownGreen).map.on_paving
	var kept := before.filter(
		func(tree: Dictionary) -> bool: return not on.call(tree["position"].x, tree["position"].z)
	)
	var after: Array[Dictionary] = []
	for piece in open.piece_count():
		for tree in open.piece_trees(piece):
			if tree["kind"] == TreeLines.Kind.ROAD:
				after.append(tree)
	assert_true(kept.size() < before.size(), "%d of %d stay" % [kept.size(), before.size()])
	assert_eq(after, kept)
	(made[0] as TownGreen).discard()


func test_a_build_may_be_dropped_at_any_step() -> void:
	for step: String in ["before map", "before start", "before capacity", "before streets"]:
		var green: TownGreen = _piped([Paving.street(3, 128.0, 10.0, 490.0)], step)[0]
		green.discard()
		assert_true(green.map_ready() and green.streets_ready(), step)
		assert_true(TownGreenMap.active == null, step)


func test_the_shader_has_the_same_constants() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	var expected := {
		"TOWN_SOFT_FIRST": TownGreenRules.SOFT_FIRST,
		"TOWN_SOFT_COUNT": TownGreenRules.SOFT_COUNT,
		"TOWN_CELLS_PER_ZONE": TownData.BLOCK_CELLS / TownData.BLOCK_ZONES,
		"TOWN_NONE": HABITAT.NONE,
		"TOWN_ESTATE": HABITAT.ESTATE,
		"TOWN_PARK": HABITAT.PARK,
		"TOWN_GARDEN": HABITAT.GARDEN,
		"TOWN_WASTE": HABITAT.WASTE,
		"TOWN_ROUGH": HABITAT.ROUGH,
		"TOWN_KEEP_ESTATE": KEEP.ESTATE,
		"TOWN_KEEP_TREES": KEEP.TREES,
		"TOWN_KEEP_PLANTS": KEEP.PLANTS,
		"TOWN_KEEP_PAVED": KEEP.PAVED,
		"TOWN_NEAR_HOUSE": TownGreenMap.NEAR_HOUSE,
		"TOWN_BY_HOUSE": TownGreenMap.BY_HOUSE,
	}
	for name: String in expected:
		assert_true(text.contains("const int %s = %d;" % [name, expected[name]]), name)
	assert_eq(text.count("\nconst "), expected.size(), "every constant is checked")
	assert_true(text.contains("floor((p - town_origin) * town_per_unit)"))
	assert_true(text.contains("town_habitat_by_zone[town_zone(c) * TOWN_SOFT_COUNT + soft]"))
	assert_true(text.contains("found == TOWN_GARDEN && town_house(c) == 0 ? TOWN_NONE : found"))
	assert_true(text.contains("cell_class != 0 && town_open_by_zone[town_zone(c)] == 0"))
