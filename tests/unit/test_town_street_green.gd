extends TestCase
## The street trees on the green strips and the clipped hedges of the towns (TASK-274c).

const Green := preload("res://tests/unit/test_town_green.gd")
const Paving := preload("res://tests/unit/test_town_paving.gd")
const LANE := TownPavingLook.Lane
const SEED := 20240518


func after_each() -> void:
	Paving._alive.clear()


## [TownStreetGreen, TownPaving] of `runs` in `zone`.
static func planned(zone: int, runs: Array, houses: Array = [], area := {}) -> Array:
	var town := Paving.Town.new().fill(Rect2(0, 0, 500, 250), zone)
	if not area.is_empty():
		town.add_area(1, area["kind"], Green.ring(area["rect"]))
	var paving: TownPaving = Paving.paved(town, runs, houses)[0]
	var map := Green.green_of(town, runs, houses)
	return [TownStreetGreen.plan(paving, map, SEED), paving]


static func crossing(class_id: int, x: float) -> Dictionary:
	return {"class": class_id, "points": PackedVector2Array([Vector2(x, 20), Vector2(x, 230)])}


func test_trees_stand_only_on_the_strips_of_the_wide_streets_of_three_zones() -> void:
	for zone in range(1, 9):
		for class_id in [2, 3, 4]:
			var made := planned(zone, [Paving.street(class_id, 128.0, 10.0, 490.0)])
			var lines: Array[PackedVector2Array] = made[0].trees
			var wanted: bool = zone in [3, 4, 5] and class_id < 4
			assert_eq(not lines.is_empty(), wanted, "zone %d class %d" % [zone, class_id])
			if not wanted:
				continue
			var look: TownPavingLook = made[1].look(0)
			for line in lines:
				for p in line:
					var from := absf(p.y - 128.0) - look.half[0]
					assert_true(from > 0.15 and from < 2.0, "%.2f m from the kerb" % from)


func test_street_trees_are_ten_metres_apart_and_keep_off_junctions() -> void:
	var made := planned(3, [Paving.street(3, 128.0, 10.0, 490.0), crossing(4, 250.0)])
	var lines := TreeLines.new(SEED, func(_x: float, _z: float) -> float: return 1.0)
	var green: TownStreetGreen = made[0]
	assert_eq(green.trees.size(), 4, "both sides of the street, before and after the junction")
	lines.add_runs(green.trees, TreeLines.Kind.STREET)
	var mpu := MapScale.metres_per_unit
	var paving: TownPaving = made[1]
	var side_street := paving.half_width(1) + paving.rules.reach_m(3, 4)
	var total := 0
	for piece in lines.piece_count():
		var before := Vector2.INF
		for tree in lines.piece_trees(piece):
			var at: Vector3 = tree["position"] * mpu
			var p := Vector2(at.x, at.z)
			assert_true(absf(p.x - 250.0) >= side_street + 5.99, "%s is on the junction" % p)
			if before != Vector2.INF:
				assert_true(
					absf(p.distance_to(before) - 10.0) <= 0.5, "%.2f m" % p.distance_to(before)
				)
			before = p
			total += 1
	assert_true(total > 60, "%d trees" % total)


func test_the_trees_keep_their_distance_where_a_street_is_split_into_runs() -> void:
	var mpu := MapScale.metres_per_unit
	for turned: Array in [[false, false], [false, true], [true, false], [true, true]]:
		var ends := [[10.0, 153.0], [153.0, 317.0], [317.0, 490.0]]
		var runs: Array = []
		for k in 3:
			var back: bool = k < 2 and turned[k]
			runs.append(
				Paving.street(3, 128.0, ends[k][1 if back else 0], ends[k][0 if back else 1])
			)
		var green: TownStreetGreen = planned(3, runs)[0]
		assert_eq(green.trees.size(), 2, "%s: one row a side" % [turned])
		var lines := TreeLines.new(SEED, func(_x: float, _z: float) -> float: return 1.0)
		lines.add_runs(green.trees, TreeLines.Kind.STREET)
		var rows := [PackedFloat32Array(), PackedFloat32Array()]
		for piece in lines.piece_count():
			for tree in lines.piece_trees(piece):
				var at: Vector3 = tree["position"] * mpu
				rows[0 if at.z < 128.0 else 1].append(at.x)
		for row: PackedFloat32Array in rows:
			row.sort()
			assert_true(row.size() > 40, "%d trees" % row.size())
			for k in range(1, row.size()):
				var gap := row[k] - row[k - 1]
				assert_true(absf(gap - 10.0) <= 0.6, "%s: %.2f m at %.0f" % [turned, gap, row[k]])


func test_only_ends_that_touch_are_joined_and_nothing_is_lost() -> void:
	var a := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var b := PackedVector2Array([Vector2(20, 0), Vector2(11, 0)])
	var far := PackedVector2Array([Vector2(24, 0), Vector2(30, 0)])
	var given: Array[PackedVector2Array] = [far, b, a]
	var out := TownStreetGreen.joined(given)
	assert_eq(out.size(), 2)
	assert_eq(out[0], far)
	assert_eq(out[1], PackedVector2Array([b[0], b[1], a[1], a[0]]), "one line, end to end")
	var ring: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2.ZERO, Vector2(9, 0), Vector2(9, 9)]),
		PackedVector2Array([Vector2(9, 9), Vector2(0, 9), Vector2.ZERO]),
	]
	assert_eq(TownStreetGreen.joined(ring).size(), 1, "a ring of two ends")


func test_the_room_reserved_in_the_lists_holds_every_street_tree() -> void:
	var flat := func(_x: float, _z: float) -> float: return 1.0
	for runs: Array in [
		[Paving.street(3, 128.0, 10.0, 490.0), crossing(3, 250.0), crossing(4, 100.0)],
		[Paving.street(2, 60.0, 10.0, 490.0), Paving.street(3, 190.0, 10.0, 490.0)],
	]:
		var green: TownStreetGreen = planned(3, runs)[0]
		var town := Paving.Town.new().fill(Rect2(0, 0, 500, 250), 3)
		var paving: TownPaving = Paving.paved(town, runs)[0]
		var before := TownStreetGreen.of(paving, Green.green_of(town, runs), SEED)
		var most := TreeLines.new(SEED, flat)
		most.add_runs(before.most_trees(), TreeLines.Kind.STREET)
		var real := TreeLines.new(SEED, flat)
		real.add_runs(green.trees, TreeLines.Kind.STREET)
		var held := TreeLineField.capacities(most)
		var needed := TreeLineField.capacities(real)
		for n in held.size():
			assert_true(held[n] >= needed[n], "list %d: %d of %d" % [n, held[n], needed[n]])


func test_the_drawn_sidewalks_of_a_large_village_are_listed() -> void:
	var made := planned(8, [Paving.street(3, 128.0, 10.0, 490.0)])
	var paving: TownPaving = made[1]
	assert_true(made[0].walks.size() > 0)
	for strip: Array in made[0].walks:
		assert_true(paving.paved_at((strip[0] + strip[1]) * 0.5), "%s" % [strip])
	assert_eq(
		planned(3, [Paving.street(3)])[0].walks.size(), 0, "none where the town's plants grow"
	)


func test_a_fifth_of_the_stretches_on_estates_has_a_hedge_behind_the_sidewalk() -> void:
	var runs: Array = []
	for k in 8:
		runs.append(Paving.street(4, 16.0 + k * 30.0, 4.0, 508.0))
	var made := planned(3, runs)
	var green: TownStreetGreen = made[0]
	var stretches := 8 * 2 * 21
	assert_true(
		absf(float(green.hedges.size()) / stretches / 0.2 - 1.0) <= 0.3,
		"%d of %d" % [green.hedges.size(), stretches]
	)
	for line in green.hedges:
		for p in line:
			var street := 16.0 + roundf((p.y - 16.0) / 30.0) * 30.0
			var paving: TownPaving = made[1]
			var edge := paving.half_width(0) + paving.rules.reach_m(3, 4)
			assert_true(absf(p.y - street) > paving.half_width(0) + 2.0, "behind the sidewalk")
			assert_true(absf(p.y - street) <= edge + 1.0, "beside it")
	assert_eq(planned(4, runs)[0].hedges.size(), 0, "none in a detached zone")
	var park := {"kind": Green.tag("leisure=park"), "rect": Rect2(0, 0, 500, 250)}
	assert_true(planned(4, runs, [], park)[0].hedges.size() > 20, "but round its parks")


func test_any_order_of_the_streets_gives_the_same_lines() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 500, 250), 3)
	var runs := [Paving.street(3, 60.0, 10.0, 490.0), Paving.street(4, 180.0, 10.0, 490.0)]
	var paving: TownPaving = Paving.paved(town, runs)[0]
	var map := Green.green_of(town, runs)
	var one := TownStreetGreen.plan(paving, map, SEED)
	var two := TownStreetGreen.of(paving, map, SEED)
	for n in range(two.count() - 1, -1, -1):
		two.work(n)
	two.collect()
	assert_eq(one.trees, two.trees)
	assert_eq(one.hedges, two.hedges)
