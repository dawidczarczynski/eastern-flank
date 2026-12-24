extends TestCase
## Sidewalks, kerbs, street bays, cycle and park paths of the towns (TASK-274b): TownPaving on
## fixture streets, one per zone and class.

const ZONE := TownGroundRules.Zone
const WALK := TownPavingRules.Walk
const LANE := TownPavingLook.Lane
const PAINT := TownPavingLook.Paint
const PARK := 5  # leisure=park

## The road indices of a test (a TownPaving holds none itself).
static var _alive: Array = []


## Town ground made of whole blocks of one zone; with areas and cycle ways of its own.
class Town:
	extends TownGround
	var made_areas: Array[TownArea] = []
	var cycles := {}

	func areas() -> Array[TownArea]:
		return made_areas

	func cycle_ways() -> Dictionary:
		return cycles

	## Every zone cell of the blocks that touch `rect` (metres, whole blocks) in `zone`.
	func fill(rect: Rect2, zone: int, ground := TownGroundRules.Ground.LAWN) -> Town:
		var first := Vector2i((rect.position / TownData.BLOCK_M).floor())
		var last := Vector2i((rect.end / TownData.BLOCK_M).ceil())
		for x in range(first.x, last.x):
			for y in range(first.y, last.y):
				var zones := PackedByteArray()
				zones.resize(TownData.BLOCK_ZONES * TownData.BLOCK_ZONES)
				zones.fill(zone)
				var classes := PackedByteArray()
				classes.resize(TownData.CLASS_BYTES)
				classes.fill(ground)
				_zones[Vector2i(x, y)] = zones
				_classes[Vector2i(x, y)] = classes
		return self

	func add_area(id: int, kind: int, ring: PackedVector2Array) -> void:
		var area := TownArea.new()
		area.id = id
		area.kind = kind
		area.rings = [ring]
		made_areas.append(area)


static func roads_of(runs: Array) -> RoadGeometry:
	var roads := RoadGeometry.new()
	for run: Dictionary in runs:
		roads.run_way_ids.append(run.get("id", roads.run_count() + 1))
		roads.run_starts.append(0)
		var points: PackedVector2Array = run["points"]
		roads.run_sizes.append(points.size())
		roads.run_classes.append(run["class"])
		roads.run_surfaces.append(run.get("surface", 0))
		roads.run_widths.append(0.0)
		roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
		roads.run_flags.append(run.get("flags", 0))
		roads.run_layers.append(0)
		roads.run_points.append_array(points)
	return roads


static func street(class_id: int, z := 128.0, from := 10.0, to := 246.0) -> Dictionary:
	return {"class": class_id, "points": PackedVector2Array([Vector2(from, z), Vector2(to, z)])}


## The prepared paving of `runs` in `town` over the houses `houses` (Rect2, metres): [paving, index,
## grid].
static func paved(
	town: TownGround, runs: Array, houses: Array = [], rules: TownPavingRules = null
) -> Array:
	var grid := HexGrid.new()
	grid.set_roads(roads_of(runs))
	var index := RoadRibbonChunks.new(grid)
	var paving := TownPaving.of(town, BuildingFootprints.new(buildings_of(houses)), rules)
	index.paving = paving
	paving.prepare(index)
	_alive.append(index)
	return [paving, index, grid]


static func buildings_of(houses: Array) -> BuildingGeometry:
	if houses.is_empty():
		return null
	var out := BuildingGeometry.new()
	var points := PackedVector2Array()
	var sizes := PackedInt32Array()
	var counts := PackedInt32Array()
	for house: Rect2 in houses:
		var a := house.position
		var b := house.end
		points.append_array([a, Vector2(a.x, b.y), b, Vector2(b.x, a.y)])
		sizes.append(4)
		counts.append(1)
	fill_buildings(out, points, sizes, counts)
	return out


static func fill_buildings(
	out: BuildingGeometry,
	points: PackedVector2Array,
	sizes: PackedInt32Array,
	counts: PackedInt32Array
) -> void:
	out.points = points
	out.ring_sizes = sizes
	out.ring_counts = counts
	for i in counts.size():
		out.ids.append(i + 1)
		for column: StringName in [
			&"types",
			&"flags",
			&"levels",
			&"materials",
			&"roof_shapes",
			&"roof_materials",
			&"heights_dm",
			&"roof_colours"
		]:
			out.get(column).append(0)


## The four lane numbers in the middle of the run.
static func middle(look: TownPavingLook, side: int) -> PackedFloat32Array:
	var at := look.along[look.along.size() - 1] * 0.5
	return look.side_at(look.interval_at(at), at, side)


func _close(actual: float, expected: float, within: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= within, "%.3f, not %.3f. %s" % [actual, expected, message]
	)


func after_each() -> void:
	_alive.clear()
	MapScale.reset()
	VisualScale.reset()


func test_the_shipped_table_is_complete() -> void:
	assert_eq(TownPavingRules.shipped().problem(), "")


func test_every_zone_and_class_gets_the_widths_sides_and_surfaces_of_the_table() -> void:
	# zone: [class 2, 3, 4 widths, sides, surface, strip of classes 2-3]
	var table := {
		ZONE.OLD_TOWN: [3.0, 2.5, 2.0, 2, WALK.SETTS, 0.0],
		ZONE.INNER_CITY: [3.0, 2.5, 2.0, 2, WALK.SLABS, 0.0],
		ZONE.BLOCK_ESTATE: [3.0, 2.5, 2.0, 2, WALK.SLABS, 2.0],
		ZONE.DETACHED_HOUSES: [2.5, 2.0, 1.5, 2, WALK.PAVERS, 2.0],
		ZONE.OUTSKIRTS: [1.5, 1.5, 0.0, 2, WALK.ASPHALT, 2.0],
		ZONE.WASTELAND: [0.0, 0.0, 0.0, 0, 0, 0.0],
		ZONE.VILLAGE: [0.0, 0.0, 0.0, 0, 0, 0.0],
		ZONE.LARGE_VILLAGE: [1.5, 1.5, 0.0, 1, WALK.PAVERS, 0.0],
	}
	var no_bays := TownPavingRules.shipped().duplicate() as TownPavingRules
	no_bays.bay_share = 0.0
	for zone: int in table:
		var row: Array = table[zone]
		for class_id in range(1, 6):
			var town := Town.new().fill(Rect2(0, 0, 256, 256), zone)
			var paving: TownPaving = paved(town, [street(class_id)], [], no_bays)[0]
			var look := paving.look(0)
			var name := "zone %d class %d" % [zone, class_id]
			var width: float = row[class_id - 2] if class_id in [2, 3, 4] else 0.0
			var sides := 0
			if look != null:
				for side in 2:
					var lane := middle(look, side)
					if lane[LANE.OUTER] <= 0.0:
						continue
					sides += 1
					var strip: float = row[5] if class_id < 4 else 0.0
					_close(lane[LANE.INNER], strip, 0.001, name + " strip")
					_close(lane[LANE.OUTER], strip + width, 0.001, name + " width")
					assert_eq((look.ext[2] >> TownPavingLook.SURFACE_SHIFT) & 3, row[4], name)
			assert_eq(sides, row[3] if width > 0.0 else 0, name + " sides")


func test_a_changed_table_changes_the_street() -> void:
	var rules := TownPavingRules.shipped().duplicate() as TownPavingRules
	rules.walk_class_3 = PackedFloat32Array([0, 4, 4, 4, 4, 4, 0, 0, 0])
	var town := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.INNER_CITY)
	var look: TownPavingLook = paved(town, [street(3)], [], rules)[0].look(0)
	_close(middle(look, 0)[LANE.OUTER], 4.0, 0.001)


func test_no_earth_verge_in_a_town_and_the_old_one_outside() -> void:
	var town := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.OUTSKIRTS)
	for class_id in range(2, 6):
		# From the town into the open country: cut at the edge of the zone cell, x = 256.
		var look: TownPavingLook = paved(town, [street(class_id, 128.0, 100.0, 400.0)])[0].look(0)
		_close(look.points[look.points.size() - 1].x, 400.0, 0.01)
		for i in look.intervals():
			var inside := look.points[i + 1].x < 256.01
			assert_true(inside or look.points[i].x > 255.99, "cut at the border")
			for side in 2:
				assert_eq(look.is_raw(i, side), not inside, "class %d" % class_id)
			if not inside:
				assert_eq(look.ext[i], 0, "outside as before")
	var away := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.OUTSKIRTS)
	assert_true(paved(away, [street(3, 900.0)])[0].look(0) == null, "a road off the town")


func test_the_sidewalk_narrows_before_a_house_and_stops_where_it_does_not_fit() -> void:
	var town := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.INNER_CITY)
	var half := 2.5
	# Right (south) of a class 3 street: 1.6 m left at x 60-70, 0.9 m at x 150-160.
	var houses := [Rect2(60, 128 + half + 1.6, 10, 8), Rect2(150, 128 + half + 0.9, 10, 8)]
	var look: TownPavingLook = paved(town, [street(3)], houses)[0].look(0)
	var narrow := look.side_at(look.interval_at(55.0), 55.0, 1)
	_close(narrow[LANE.OUTER], 1.6, 0.001, "narrowed")
	for i in look.intervals():
		var outer := look.lanes[TownPavingLook.lane(i, 1, 0) + LANE.OUTER]
		if look.points[i].x < 160.0 and look.points[i + 1].x > 150.0:
			assert_eq(outer, 0.0, "stops")
		assert_true(outer == 0.0 or outer >= 1.2, "never narrower than 1.2 m: %.2f" % outer)
		_close(look.lanes[TownPavingLook.lane(i, 0, 0) + LANE.OUTER], 2.5, 0.001)
	# A change runs over some metres.
	_close(look.side_at(look.interval_at(80.0), 80.0, 1)[LANE.OUTER], 2.5, 0.001)


func test_the_green_strip_needs_room() -> void:
	var town := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.BLOCK_ESTATE)
	var look: TownPavingLook = (
		paved(town, [street(3)], [Rect2(120, 128 + 2.5 + 7.0, 10, 8)])[0].look(0)
	)
	assert_eq(middle(look, 1)[LANE.INNER], 0.0, "a house 7 m from the carriageway")
	_close(middle(look, 1)[LANE.OUTER], 2.5, 0.001)
	_close(middle(look, 0)[LANE.INNER], 2.0, 0.001, "the free side keeps it")


func test_bridges_have_no_sidewalk() -> void:
	var town := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.INNER_CITY)
	var bridge := street(3)
	bridge["flags"] = RoadGeometry.FLAG_BRIDGE
	assert_true(paved(town, [bridge])[0].look(0) == null)


func test_a_raised_road_has_no_sidewalk() -> void:
	var town := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.INNER_CITY)
	var made := paved(town, [street(3)])
	var index: RoadRibbonChunks = made[1]
	var profile := RoadElevation.Profile.new()
	profile.run = 0
	profile.along = PackedFloat32Array([0, 99, 100, 236])
	profile.height = PackedFloat32Array([RoadElevation.NONE, RoadElevation.NONE, 5, 5])
	var profiles: Array[RoadElevation.Profile] = [profile]
	var paving := TownPaving.of(town, null)
	paving.prepare_for(
		index.roads(),
		index.courses(),
		index.half_widths(),
		index.runs_in,
		RoadElevation.of_profiles(profiles)
	)
	var look := paving.look(0)
	for i in look.intervals():
		var ramp := look.along[i] >= 100.0
		if ramp or look.along[i + 1] <= 99.0:
			for side in 2:
				assert_eq(look.has_walk(i, side), not ramp, "%.1f m along" % look.along[i])


func test_two_carriageways_have_no_sidewalk_between_them() -> void:
	var town := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.INNER_CITY)
	var north := street(2, 120.0)
	var south := street(2, 134.0)
	north["flags"] = RoadGeometry.FLAG_ONEWAY
	south["flags"] = RoadGeometry.FLAG_ONEWAY
	var paving: TownPaving = paved(town, [north, south])[0]
	assert_eq(middle(paving.look(0), 1)[LANE.OUTER], 0.0)
	assert_eq(middle(paving.look(1), 0)[LANE.OUTER], 0.0)
	_close(middle(paving.look(0), 0)[LANE.OUTER], 3.0, 0.001)


func test_water_and_railways_stop_a_sidewalk() -> void:
	var town := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.INNER_CITY)
	var made := paved(town, [])
	var paving := TownPaving.of(town, null)
	paving.water = func(p: Vector2) -> bool: return p.x > 60.0 and p.x < 90.0 and p.y > 129.0
	paving.add_rail(PackedVector2Array([Vector2(180, 0), Vector2(180, 256)]), 2.5)
	var grid: HexGrid = made[2]
	grid.set_roads(roads_of([street(3)]))
	var index := RoadRibbonChunks.new(grid)
	paving.prepare(index)
	var look := paving.look(0)
	for i in look.intervals():
		var x := (look.points[i].x + look.points[i + 1].x) * 0.5
		if absf(x - 180.0) < 2.5:
			assert_true(not look.has_walk(i, 0) and not look.has_walk(i, 1), "railway bed")
		if x > 60.0 and x < 90.0:
			assert_true(look.has_walk(i, 0) and not look.has_walk(i, 1), "water on the right")


func test_a_foot_way_is_cut_at_the_town_and_a_cycle_path_runs_through() -> void:
	var town := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.DETACHED_HOUSES)
	town.cycles = {77: true}
	var foot := street(6, 100.0, 100.0, 400.0)
	var cycle := street(6, 140.0, 100.0, 400.0)
	cycle["id"] = 77
	var inside := street(6, 180.0)
	var made := paved(town, [foot, cycle, inside, street(6, 900.0)])
	var paving: TownPaving = made[0]
	var look := paving.look(0)
	for i in look.intervals():
		var in_town := look.points[i + 1].x < 256.01
		assert_true(in_town or look.points[i].x > 255.99)
		assert_eq(look.drawn[i], 0 if in_town else 1)
		if not in_town:
			assert_eq(look.ext[i], 0, "outside as before")
	var ride := paving.look(1)
	assert_eq(ride.drawn.count(0), 0, "a cycle path runs through")
	assert_eq((ride.ext[0] >> TownPavingLook.PAINT_SHIFT) & 7, PAINT.CYCLE_ASPHALT)
	var last := ride.ext[ride.intervals() - 1]
	assert_eq((last >> TownPavingLook.PAINT_SHIFT) & 7, PAINT.CYCLE_PAVERS)
	_close(ride.half[0], 1.0, 0.001)
	assert_eq(Array(paving.skip), [0, 0, 1, 0], "only the foot way wholly in the town")
	assert_true(paving.look(3) == null, "a forest path")


func test_a_park_keeps_its_paths() -> void:
	var town := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.INNER_CITY)
	town.add_area(
		1,
		PARK,
		PackedVector2Array([Vector2(60, 60), Vector2(60, 200), Vector2(180, 200), Vector2(180, 60)])
	)
	var asphalt := street(6, 120.0)
	asphalt["surface"] = 1
	var dirt := street(6, 140.0)
	dirt["surface"] = 3
	var paving: TownPaving = paved(town, [street(6, 100.0), asphalt, dirt])[0]
	for run in 2:
		var look := paving.look(run)
		var drawn := 0.0
		for i in look.intervals():
			var x := (look.points[i].x + look.points[i + 1].x) * 0.5
			assert_eq(look.drawn[i], 1 if x > 60.0 and x < 180.0 else 0, "x %.1f" % x)
			if look.drawn[i] != 0:
				drawn += look.along[i + 1] - look.along[i]
				var paint := (look.ext[i] >> TownPavingLook.PAINT_SHIFT) & 7
				assert_eq(paint, PAINT.PARK_PAVERS if run == 0 else PAINT.ASPHALT)
		_close(drawn, 120.0, 0.01, "cut at the park's edge")
	assert_eq(paving.skip[2], 1, "an unpaved one is the trodden ground")


func test_a_large_village_has_one_side_that_changes_only_at_junctions() -> void:
	var town := Town.new().fill(Rect2(0, 0, 1024, 256), ZONE.LARGE_VILLAGE)
	# Two runs of one road, the second against the first; a side street at x = 700.
	var first := street(3, 128.0, 10.0, 300.0)
	var second := {"class": 3, "points": PackedVector2Array([Vector2(700, 128), Vector2(300, 128)])}
	var third := street(3, 128.0, 700.0, 1000.0)
	var side := {"class": 4, "points": PackedVector2Array([Vector2(700, 128), Vector2(700, 240)])}
	var houses := [
		Rect2(40, 105, 10, 10),
		Rect2(100, 105, 10, 10),
		Rect2(450, 105, 10, 10),
		Rect2(200, 140, 10, 10),
		Rect2(500, 140, 10, 10),
		Rect2(800, 142, 10, 10)
	]
	var paving: TownPaving = paved(town, [first, second, third, side], houses)[0]
	var walks: Array = []
	for run in 3:
		var look := paving.look(run)
		var sides := {}
		for i in look.intervals():
			assert_true(look.has_walk(i, 0) != look.has_walk(i, 1), "one side")
			sides[1 if look.has_walk(i, 1) else 0] = true
			assert_true(look.is_raw(i, 0 if look.has_walk(i, 1) else 1), "a verge opposite")
		assert_eq(sides.size(), 1, "never changes")
		walks.append(sides.keys()[0])
	assert_eq(walks[0], 0, "three houses north, two south")
	assert_eq(walks[1], 1, "the same side of the road, seen from the other end")
	assert_eq(walks[2], 1, "past the junction the south")
	# Without a house on either side: the right one.
	assert_eq(middle(paved(town, [street(3)])[0].look(0), 1)[LANE.OUTER], 1.5)


func test_a_foot_way_beside_the_village_sidewalk_is_dropped() -> void:
	var town := Town.new().fill(Rect2(0, 0, 256, 256), ZONE.LARGE_VILLAGE)
	var paving: TownPaving = paved(
		town, [street(3), street(6, 136.0), street(6, 120.0), street(6, 160.0)]
	)[0]
	assert_eq(paving.look(1).drawn.count(1), 0, "8 m right of the road")
	assert_true(paving.look(2) == null, "on the other side")
	assert_true(paving.look(3) == null, "farther away")


func test_bays_take_their_share_of_the_streets_and_keep_away_from_junctions() -> void:
	var town := Town.new().fill(Rect2(0, 0, 2048, 2048), ZONE.BLOCK_ESTATE)
	var runs := []
	for k in 40:
		runs.append(street(4, 20.0 + 50.0 * k, 10.0 + k, 400.0 + k))
	var paving: TownPaving = paved(town, runs)[0]
	var with_bays := 0
	for run in 40:
		var look := paving.look(run)
		var found := false
		for i in look.intervals():
			for side in 2:
				var lane := look.side_at(i, look.along[i], side)
				if lane[LANE.BAY] > 0.0:
					found = true
					assert_true(lane[LANE.BAY] <= 2.5 and lane[LANE.OUTER] - lane[LANE.BAY] >= 1.2)
		with_bays += 1 if found else 0
	assert_true(with_bays >= 9 and with_bays <= 23, "%d of 40 streets" % with_bays)
