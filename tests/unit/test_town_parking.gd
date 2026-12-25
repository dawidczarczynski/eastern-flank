extends TestCase
## Bays and kerb lines of car parks and squares, and the road chunks of a town as a whole
## (TASK-274b): TownParking, TownPavingMesh, RoadRibbonChunks.

const Paving := preload("res://tests/unit/test_town_paving.gd")
const ZONE := TownGroundRules.Zone
const PAINT := TownPavingLook.Paint
const CAR_PARK := 1  # amenity=parking


static func ring_of(rect: Rect2, turn := 0.0) -> PackedVector2Array:
	var a := rect.position
	var b := rect.end
	var out := PackedVector2Array([a, Vector2(a.x, b.y), b, Vector2(b.x, a.y)])
	for k in out.size():
		out[k] = (out[k] - rect.get_center()).rotated(turn) + rect.get_center()
	return out


static func car_park(
	ring: PackedVector2Array, runs: Array = [], houses: Array = [], kind := CAR_PARK
) -> TownParking:
	var town := Paving.Town.new().fill(Rect2(0, 0, 256, 256), ZONE.BLOCK_ESTATE)
	town.add_area(1, kind, ring)
	return (Paving.paved(town, runs, houses)[0] as TownPaving).parking


func after_each() -> void:
	Paving._alive.clear()
	MapScale.reset()
	VisualScale.reset()


## The four corners of a row's strip.
static func corners(row: TownParking.Row) -> PackedVector2Array:
	var length := row.along * row.bays * 2.5
	var side := row.heads * 2.5
	return PackedVector2Array(
		[
			row.start - side,
			row.start + length - side,
			row.start + length + side,
			row.start + side,
		]
	)


func test_a_car_park_gets_rows_of_bays_inside_its_outline() -> void:
	assert_eq(TownGroundRules.shipped().area_tags[CAR_PARK], "amenity=parking")
	for turn: float in [0.0, 0.5]:
		var ring := ring_of(Rect2(80, 100, 60, 40), turn)
		var rows := car_park(ring).rows(0)
		assert_eq(rows.size(), 4, "two lanes with a row on both sides")
		var grown := Geometry2D.offset_polygon(ring, 0.01)[0]
		for row in rows:
			assert_eq(row.bays, 24, "24 bays of 2.5 m on 60 m")
			assert_true(absf(row.along.dot(Vector2.from_angle(turn))) > 0.999, "the long axis")
			for p in corners(row):
				assert_true(Geometry2D.is_point_in_polygon(p, grown), "%s outside" % p)
		# Between two rows that face each other lies a lane of at least 6 m.
		for a in rows:
			var gap := INF
			for b in rows:
				var across := (b.start - a.start).dot(-a.heads)
				if across > 0.1:
					gap = minf(gap, across - 5.0)
			assert_true(gap >= 5.99 or gap == INF, "lane of %.2f m" % gap)


func test_a_small_car_park_and_a_square_have_no_bays() -> void:
	assert_true(
		car_park(ring_of(Rect2(80, 100, 20, 14))).areas_in(Rect2(0, 0, 256, 256)).is_empty()
	)
	var square := TownGroundRules.shipped().area_tags.find("place=square")
	var made := car_park(ring_of(Rect2(80, 100, 60, 40)), [], [], square)
	assert_eq(made.areas_in(Rect2(0, 0, 256, 256)).size(), 1, "a kerb line")
	assert_eq(made.rows(0).size(), 0)


func test_bays_keep_off_houses_and_roads() -> void:
	var house := Rect2(95, 100, 12, 9)
	var lane := Paving.street(5, 128.0)
	var rows := car_park(ring_of(Rect2(80, 100, 60, 60)), [lane], [house]).rows(0)
	assert_true(rows.size() >= 3, "rows are left")
	for row in rows:
		var shape := corners(row)
		assert_true(Geometry2D.intersect_polygons(shape, ring_of(house)).is_empty(), "house")
		for p in shape:
			assert_true(absf(p.y - 128.0) >= 1.5, "on the lane at %s" % p)


## Every triangle of the cells, as text of its corners and their numbers, sorted.
static func triangles(index: RoadRibbonChunks, size: float, cells: int) -> PackedStringArray:
	var out := PackedStringArray()
	for x in cells:
		for y in cells:
			var plan := index.plan(Vector2.ZERO, size, Vector2i(x, y))
			var points: PackedVector2Array = plan["points"]
			var custom: PackedFloat32Array = plan["custom1"]
			var first: PackedFloat32Array = plan["custom0"]
			var indices: PackedInt32Array = plan["indices"]
			for k in range(0, indices.size(), 3):
				var parts := PackedStringArray()
				for n in 3:
					var i := indices[k + n]
					var at := points[i] * MapScale.metres_per_unit
					var numbers := [at.x + 0.0001, at.y + 0.0001, custom[4 * i + 2]]
					for c in 4:
						numbers.append(first[4 * i + c])
					numbers.append(custom[4 * i + 1])
					numbers.append(custom[4 * i + 3])
					parts.append("%.2f %.2f %d %.3f %.3f %.3f %.3f %.3f %.3f" % numbers)
				parts.sort()
				out.append(" ".join(parts))
	out.sort()
	return out


static func small_town() -> Array:
	var town := Paving.Town.new().fill(Rect2(0, 0, 512, 512), ZONE.BLOCK_ESTATE)
	town.add_area(1, CAR_PARK, ring_of(Rect2(150, 160, 60, 40), 0.3))
	var runs := [
		Paving.street(3, 128.0, 10.0, 250.0),
		Paving.street(3, 128.0, 250.0, 500.0),
		{"class": 4, "points": PackedVector2Array([Vector2(250, 128), Vector2(260, 480)])},
		{"class": 6, "points": PackedVector2Array([Vector2(100, 128), Vector2(110, 480)])},
	]
	return Paving.paved(town, runs, [Rect2(300, 140, 20, 12)])


## A large village: its road bends, with a side street and a foot way.
static func village() -> Array:
	var town := Paving.Town.new().fill(Rect2(0, 0, 512, 512), ZONE.LARGE_VILLAGE)
	var bend := PackedVector2Array([Vector2(10, 100), Vector2(240, 130), Vector2(500, 90)])
	var runs := [
		{"class": 3, "points": bend},
		{"class": 4, "points": PackedVector2Array([Vector2(240, 130), Vector2(260, 480)])},
		{"class": 6, "points": PackedVector2Array([Vector2(20, 300), Vector2(480, 310)])},
	]
	return Paving.paved(town, runs, [Rect2(300, 140, 20, 12), Rect2(60, 60, 12, 12)])


func test_the_chunks_of_a_town_add_up_to_the_whole_plan() -> void:
	var units := 512.0 / MapScale.metres_per_unit
	for made: Callable in [small_town, village]:
		var whole := triangles(made.call()[1], units, 1)
		assert_true(whole.size() > 300, "%d triangles" % whole.size())
		var parts := triangles(made.call()[1], units / 4.0, 4)
		assert_true(parts == whole, "%s: 4 x 4 cells" % made.get_method())
		var again := triangles(made.call()[1], units, 1)
		assert_true(again == whole, "%s: a second run" % made.get_method())


func test_roads_away_from_a_town_have_the_arrays_of_a_map_without_town_data() -> void:
	var runs := [
		Paving.street(3, 128.0, 10.0, 250.0),
		Paving.street(5, 200.0, 10.0, 250.0),
		{"class": 4, "points": PackedVector2Array([Vector2(250, 128), Vector2(260, 480)])},
		{"class": 6, "points": PackedVector2Array([Vector2(100, 128), Vector2(110, 480)])},
	]
	var town := Paving.Town.new().fill(Rect2(4096, 4096, 256, 256), ZONE.INNER_CITY)
	var made := Paving.paved(town, runs)
	var plain := RoadRibbonChunks.new(made[2])
	assert_true(TownPaving.of(Paving.Town.new(), null) == null, "no town data: no paving")
	var units := 512.0 / MapScale.metres_per_unit
	var expected := plain.plan(Vector2.ZERO, units, Vector2i.ZERO)
	var actual: Dictionary = made[1].plan(Vector2.ZERO, units, Vector2i.ZERO)
	assert_true((expected["points"] as PackedVector2Array).size() > 500)
	for key: String in expected:
		assert_true(actual[key] == expected[key], key)


## Area (m2) of the sidewalks of cell `a` under the carriageways that cell `b` draws.
static func covered(index: RoadRibbonChunks, size: float, a: Vector2i, b: Vector2i) -> float:
	var total := 0.0
	var roads := shapes_of(index.plan(Vector2.ZERO, size, b), false)
	for walk in shapes_of(index.plan(Vector2.ZERO, size, a), true):
		for road in roads:
			for part in Geometry2D.intersect_polygons(walk, road):
				for k in part.size():
					var next := part[(k + 1) % part.size()] - part[0]
					total += absf((part[k] - part[0]).cross(next)) * 0.5
	return total


func test_no_sidewalk_lies_under_a_road_of_another_chunk() -> void:
	# A cycle path runs beside a street and slants across its sidewalk at the border x = 256.
	var town := Paving.Town.new().fill(Rect2(0, 0, 512, 512), ZONE.INNER_CITY)
	town.cycles = {77: true}
	var path := PackedVector2Array([Vector2(200, 134), Vector2(330, 130)])
	var runs := [Paving.street(3, 128.0, 10.0, 500.0), {"class": 6, "id": 77, "points": path}]
	var index: RoadRibbonChunks = Paving.paved(town, runs)[1]
	var size := 256.0 / MapScale.metres_per_unit
	# Only the 0.15 m under the edges are left.
	for pair: Array in [[Vector2i(0, 0), Vector2i(1, 0)], [Vector2i(1, 0), Vector2i(0, 0)]]:
		assert_true(covered(index, size, pair[0], pair[1]) < 0.5, str(pair))


func test_the_kerb_is_lowered_where_a_service_road_joins() -> void:
	for class_id: int in [4, 5]:
		var made := junction_plan(class_id)
		var points: PackedVector2Array = made["points"]
		var first: PackedFloat32Array = made["custom0"]
		var custom: PackedFloat32Array = made["custom1"]
		var lowered := 0
		for i in points.size():
			var at := points[i] * MapScale.metres_per_unit
			var band := custom[4 * i + 3] == 1.0 and custom[4 * i] > 0.0
			if band and at.distance_to(Vector2(250, 128)) < 15.0 and first[4 * i + 3] > 1.5:
				lowered += 1
		assert_eq(lowered > 0, class_id == 5, "class %d: %d corners" % [class_id, lowered])


## The plan of a junction at (250, 128): a class 3 street with a branch of `class_id` to the south.
static func junction_plan(class_id: int) -> Dictionary:
	var town := Paving.Town.new().fill(Rect2(0, 0, 512, 512), ZONE.INNER_CITY)
	var runs := [
		Paving.street(3, 128.0, 10.0, 250.0),
		Paving.street(3, 128.0, 250.0, 500.0),
		{"class": class_id, "points": PackedVector2Array([Vector2(250, 128), Vector2(260, 480)])},
	]
	var index: RoadRibbonChunks = Paving.paved(town, runs)[1]
	return index.plan(Vector2.ZERO, 512.0 / MapScale.metres_per_unit, Vector2i.ZERO)


## The triangles (metres) of `plan` that show a sidewalk (`walks`) or a carriageway.
static func shapes_of(plan: Dictionary, walks: bool) -> Array[PackedVector2Array]:
	var points: PackedVector2Array = plan["points"]
	var custom: PackedFloat32Array = plan["custom1"]
	var indices: PackedInt32Array = plan["indices"]
	var uv: PackedVector2Array = plan["uv"]
	var out: Array[PackedVector2Array] = []
	for k in range(0, indices.size(), 3):
		var shape := PackedVector2Array()
		var beside := 0.0
		var ext := 0
		for n in 3:
			var i := indices[k + n]
			ext = int(custom[4 * i + 2]) / TownPavingLook.EXT_UNIT
			beside = maxf(beside, absf(uv[i].y) - custom[4 * i])
			shape.append(points[i] * MapScale.metres_per_unit)
		var walk := ext & TownPavingLook.WALK != 0 and beside > TownPavingLook.EDGE_M
		if walk if walks else beside < 0.01:
			out.append(shape)
	return out


func test_sidewalks_meet_round_a_corner() -> void:
	var node := Vector2(250, 128)
	var shapes := shapes_of(junction_plan(4), true)
	var side_street := (Vector2(260, 480) - node).angle()
	# Every ray from the node into the block between two arms, 0.1 m apart at 10 m, meets paving
	# beside the carriageways (class 3 is 5 m, class 4 at least 4 m wide).
	for sector: Vector2 in [
		Vector2(0.15, side_street - 0.15), Vector2(side_street + 0.15, PI - 0.15)
	]:
		var rays := ceili((sector.y - sector.x) / 0.01)
		var missed := 0
		for k in rays + 1:
			var end := node + Vector2.from_angle(lerpf(sector.x, sector.y, float(k) / rays)) * 40.0
			var hit := false
			for shape in shapes:
				if not Geometry2D.intersect_polyline_with_polygon([node, end], shape).is_empty():
					hit = true
					break
			missed += 0 if hit else 1
		assert_eq(missed, 0, "rays without a sidewalk of %d" % rays)


func test_a_sidewalk_ends_square_beside_an_arm_without_one() -> void:
	var node := Vector2(250, 128)
	for shape in shapes_of(junction_plan(5), true):
		for p in shape:
			assert_true(absf(p.y - node.y) <= 2.5 + 2.5 + 0.05, "bends into the lane at %s" % p)


## A piece of the real town: no sidewalk, bay or widened carriageway reaches into a building.
func test_a_chunk_of_suwalki_keeps_its_paving_off_the_buildings() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	var region := Rect2i(694, 684, 6, 6)
	MapScale.apply_map_id(&"suwalki_tactical")
	var grid := HexGrid.new()
	grid.set_roads(RegionRoads.cut(layer, region, 0.0))
	# In the frame of the cut, as the roads and the town ground (`buildings_in` is in the layer's).
	grid.set_buildings(RegionBuildings.cut(layer, region, 0.0))
	var footprints := BuildingFootprints.new(grid.buildings())
	var near := footprints.in_rect(Rect2(0, 0, 1400, 1200), 0.0).size()
	assert_true(near > 200, "%d buildings beside the streets" % near)
	var index := RoadRibbonChunks.new(grid)
	var paving := TownPaving.of(TownGround.cut(layer, region, 0.0), footprints)
	index.paving = paving
	paving.prepare(index)
	var walked := 0
	var inside := 0
	for run in index.runs_in(Rect2(0, 0, 1400, 1200)):
		var look := paving.look(run)
		if look == null:
			continue
		for i in look.intervals():
			var t := (look.points[i + 1] - look.points[i]).normalized()
			var at := (look.along[i] + look.along[i + 1]) * 0.5
			var middle := look.points[i].lerp(look.points[i + 1], 0.5)
			for side in 2:
				var outer := look.side_at(i, at, side)[TownPavingLook.Lane.OUTER]
				if outer <= 0.0:
					continue
				walked += 1
				var normal := Vector2(-t.y, t.x) * (1.0 if side == 1 else -1.0)
				var half := look.half_at(i, at)
				if footprints.contains(middle + normal * (half + outer - 0.05), 0.0):
					inside += 1
	assert_true(walked > 1000, "%d pieces of sidewalk" % walked)
	assert_eq(inside, 0, "pieces in a building")
	var bays := 0
	for n in paving.parking.areas_in(Rect2(0, 0, 1400, 1200)):
		for row in paving.parking.rows(n):
			bays += row.bays
			for k in row.bays:
				var at := row.start + row.along * (k + 0.5) * 2.5
				assert_true(not footprints.contains(at, 0.0), "a bay in a building at %s" % at)
	assert_true(bays > 100, "%d bays" % bays)
