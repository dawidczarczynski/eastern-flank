# gdlint: disable=max-public-methods
extends TestCase
## The town street furniture (TASK-274d): TownFurniture / TownFurniturePlanner on fixture streets,
## one per row of the rule table.

const Paving := preload("res://tests/unit/test_town_paving.gd")
const ZONE := TownGroundRules.Zone
const ITEM := TownFurniture.Item
const KIND := RoadFurnitureRules.Kind
const LANE := TownPavingLook.Lane
const SEED := 7
## The street of most tests: west to east along z = 256, metres.
const Z := 256.0

var _rules: TownFurnitureRules


class Villages:
	extends Paving.Town
	var centres := PackedVector2Array()

	func settlements() -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		for centre in centres:
			out.append({"kind": TownData.Settlement.VILLAGE, "centre": centre, "hectares": 12.0})
		return out


func before_each() -> void:
	_rules = TownFurnitureRules.load_default()


func after_each() -> void:
	Paving._alive.clear()
	MapScale.reset()
	VisualScale.reset()


func _near(actual: float, expected: float, message := "") -> void:
	assert_true(absf(actual - expected) <= 0.05, "%.3f, not %.3f %s" % [actual, expected, message])


func _town(zone: int, ground := TownGroundRules.Ground.LAWN, width := 1600.0) -> Paving.Town:
	return Paving.Town.new().fill(Rect2(0, 0, width, 512), zone, ground)


func _street(class_id := 2, length := 1500.0, z := Z) -> Dictionary:
	return Paving.street(class_id, z, 10.0, 10.0 + length)


## {town: TownFurniture, planner, paving}.
func _made(town: TownGround, runs: Array, houses: Array = []) -> Dictionary:
	var paved := Paving.paved(town, runs, houses)
	var paving: TownPaving = paved[0]
	var furniture := TownFurniture.make(paving, paved[1], Paving.buildings_of(houses), _rules)
	var world := {"built_up": func(_p: Vector2) -> bool: return true}
	var planner := RoadFurniturePlanner.new(
		RoadFurnitureRules.load_default(), RoadFurnitureRuns.runs_of(paved[2]), world, SEED
	)
	return {"town": furniture, "planner": planner, "paving": paving}


func _items(made: Dictionary, rect := Rect2(-50, -50, 1700, 620), kind := -1) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item in (made["town"] as TownFurniture).items_in(made["planner"], rect):
		if kind < 0 or item["item"] == kind:
			out.append(item)
	return out


## The lamps of `slices` as positions.
func _lamps(made: Dictionary, slices: Array[Dictionary]) -> PackedVector2Array:
	var out := PackedVector2Array()
	var planner: RoadFurniturePlanner = made["planner"]
	for slice in slices:
		if slice["kind"] != KIND.LIGHT and slice["kind"] != KIND.LANTERN:
			continue
		var salt := RoadFurnitureItems.salt_of(planner.rules(), slice["kind"])
		for k in int(slice["count"]):
			var item := RoadFurnitureItems.item(slice, slice["verts"], k, SEED, salt)
			out.append(item["position"])
	return out


## Metres from the street's carriageway edge.
func _off(made: Dictionary, p: Vector2) -> float:
	return absf(p.y - Z) - (made["paving"] as TownPaving).half_width(0)


func _walk(made: Dictionary) -> float:
	var look := (made["paving"] as TownPaving).look(0)
	return look.side_at(look.interval_at(100.0), 100.0, 1)[LANE.OUTER]


func test_lamps_move_behind_the_kerb_and_their_number_stays() -> void:
	var made := _made(_town(ZONE.DETACHED_HOUSES), [_street(3)])
	var planner: RoadFurniturePlanner = made["planner"]
	var rect := Rect2(-50, -50, 1700, 620)
	var plain := planner.plan_rect(rect)
	var before := _lamps(made, plain)
	var after := _lamps(made, (made["town"] as TownFurniture).apply(planner, rect))
	assert_true(before.size() > 20, "%d" % before.size())
	assert_eq(after.size(), before.size())
	var right := 0
	for p in after:
		if absf(_off(made, p) - 0.5) < 0.05:
			right += 1
	assert_eq(right, after.size(), "0.5 m behind the kerb")
	for p in before:
		_near(_off(made, p), 2.0)


func test_the_old_town_has_lanterns_and_other_zones_modern_poles() -> void:
	for zone: int in [ZONE.OLD_TOWN, ZONE.INNER_CITY]:
		var made := _made(_town(zone), [_street(3)])
		var lanterns := _items(made, Rect2(-50, -50, 1700, 620), ITEM.LANTERN).size()
		var modern := _items(made, Rect2(-50, -50, 1700, 620), ITEM.LAMP).size()
		assert_true((lanterns > 20) == (zone == ZONE.OLD_TOWN), "%d: %d" % [zone, lanterns])
		assert_true((modern > 20) != (zone == ZONE.OLD_TOWN), "%d: %d" % [zone, modern])
		Paving._alive.clear()


func test_without_a_sidewalk_or_a_town_the_furniture_is_as_before() -> void:
	for zone: int in [ZONE.NONE, ZONE.VILLAGE]:
		var made := _made(_town(zone), [_street(4)])
		var planner: RoadFurniturePlanner = made["planner"]
		var rect := Rect2(-50, -50, 1700, 620)
		var plain := planner.plan_rect(rect)
		var after := (made["town"] as TownFurniture).apply(planner, rect)
		assert_eq(_lamps(made, after), _lamps(made, plain), "zone %d" % zone)
		assert_eq(
			RoadFurniturePlanner.counts(after), RoadFurniturePlanner.counts(plain), "zone %d" % zone
		)
		Paving._alive.clear()


func test_benches_stand_every_60_m_at_the_outer_edge_of_wide_sidewalks() -> void:
	var made := _made(_town(ZONE.INNER_CITY), [_street(2)])
	var benches := _items(made, Rect2(-50, -50, 1700, 620), ITEM.BENCH)
	# 1500 m, both sides, one per 60 m less the few a lamp keeps off.
	assert_true(benches.size() >= 40 and benches.size() <= 50, "%d" % benches.size())
	for bench in benches:
		_near(_off(made, bench["position"]), _walk(made) - 0.35)
	_rules.bench_every_m = 120.0
	var fewer := _items(made, Rect2(-50, -50, 1700, 620), ITEM.BENCH).size()
	assert_true(fewer * 2 <= benches.size() + 3, "%d -> %d" % [benches.size(), fewer])


func test_narrow_sidewalks_and_other_zones_get_no_bench() -> void:
	var made := _made(_town(ZONE.OUTSKIRTS), [_street(2)])
	assert_eq(_items(made, Rect2(-50, -50, 1700, 620), ITEM.BENCH).size(), 0, "zone 5")


func test_bins_stand_every_80_m_away_from_benches() -> void:
	var made := _made(_town(ZONE.OLD_TOWN), [_street(2)])
	var bins := _items(made, Rect2(-50, -50, 1700, 620), ITEM.BIN)
	var benches := _items(made, Rect2(-50, -50, 1700, 620), ITEM.BENCH)
	assert_true(bins.size() >= 20 and bins.size() <= 38, "%d" % bins.size())
	for bin in bins:
		for bench in benches:
			assert_true(bin["position"].distance_to(bench["position"]) >= 10.0)


func test_bus_shelters_every_500_m_on_both_sides_away_from_junctions() -> void:
	var side := {"class": 4, "points": PackedVector2Array([Vector2(700, Z), Vector2(700, 450)])}
	var main := {
		"class": 2,
		"points": PackedVector2Array([Vector2(10, Z), Vector2(700, Z), Vector2(1510, Z)])
	}
	var made := _made(_town(ZONE.DETACHED_HOUSES), [main, side])
	var shelters := _items(made, Rect2(-50, -50, 1700, 620), ITEM.SHELTER)
	assert_true(shelters.size() >= 5 and shelters.size() <= 8, "%d" % shelters.size())
	var north := 0
	for shelter in shelters:
		var p: Vector2 = shelter["position"]
		north += 1 if p.y < Z else 0
		assert_true(p.distance_to(Vector2(700, Z)) >= 25.0, "%s by the junction" % p)
		# The open front faces the road: the mesh's +Z (right of dir) points away.
		var dir: Vector2 = shelter["dir"]
		assert_true(Vector2(-dir.y, dir.x).y * (p.y - Z) > 0.0)
	assert_true(north >= 2 and shelters.size() - north >= 2, "both sides")
	var old := _made(_town(ZONE.OLD_TOWN), [_street(2)])
	assert_eq(_items(old, Rect2(-50, -50, 1700, 620), ITEM.SHELTER).size(), 0, "zone 1")


func test_each_village_has_one_shelter_near_its_centre() -> void:
	var town := Villages.new()
	town.fill(Rect2(0, 0, 1600, 512), ZONE.VILLAGE)
	town.centres = [Vector2(300, Z + 40), Vector2(1200, Z - 60), Vector2(800, 2000)]
	var made := _made(town, [_street(3)])
	var shelters := _items(made, Rect2(-50, -50, 1700, 620), ITEM.SHELTER)
	assert_eq(shelters.size(), 2)
	for shelter in shelters:
		var p: Vector2 = shelter["position"]
		var centre := town.centres[0] if p.x < 700.0 else town.centres[1]
		assert_true(absf(p.x - centre.x) <= 1.0, "%s nearest the centre" % p)


func test_the_chunking_does_not_change_the_items() -> void:
	var town := Villages.new()
	town.fill(Rect2(0, 0, 1600, 512), ZONE.OLD_TOWN)
	town.centres = [Vector2(300, Z + 40)]
	var made := _made(town, [_street(2), _street(3, 900.0, Z + 60)])
	var whole := _keys(_items(made, Rect2(0, 0, 1280, 512)))
	var tiles: Array[String] = []
	for x in [1024, 0, 768, 256, 512]:
		for y in [256, 0]:
			tiles.append_array(_keys(_items(made, Rect2(x, y, 256, 256))))
	tiles.sort()
	assert_true(whole.size() > 50, "%d" % whole.size())
	assert_eq(tiles, whole)
	assert_eq(_keys(_items(made, Rect2(0, 0, 1280, 512))), whole, "two runs are the same")


func _keys(items: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for item in items:
		var p: Vector2 = item["position"]
		out.append("%d %.2f %.2f" % [item["item"], p.x, p.y])
	out.sort()
	return out


func test_nothing_stands_in_the_way() -> void:
	var houses := [Rect2(100, Z + 9, 40, 12), Rect2(300, Z - 22, 60, 14)]
	var made := _made(_town(ZONE.OLD_TOWN), [_street(2), _street(4, 400.0, Z + 40)], houses)
	var town: TownFurniture = made["town"]
	var trees := PackedVector2Array()
	for n in 140:
		trees.append(Vector2(20 + n * 10.0, Z + (made["paving"] as TownPaving).half_width(0) + 0.9))
	town.avoid(trees, PackedVector2Array())
	var items := _items(made)
	assert_true(items.size() > 100, "%d" % items.size())
	var paving: TownPaving = made["paving"]
	for i in items.size():
		var item := items[i]
		var p: Vector2 = item["position"]
		var depth: float = item["half"].y
		assert_true(_off(made, p) >= depth, "on the carriageway %s" % p)
		assert_true(paving.footprints.signed_distance(p, 5.0) >= depth, "in a house %s" % p)
		for tree in trees:
			assert_true(TownFurniture.distance_to(item, tree) >= 0.99, "tree %s" % p)
		for j in range(i + 1, items.size()):
			var other: Vector2 = items[j]["position"]
			var gap := TownFurniture.distance_to(item, other) - float(items[j]["half"].y)
			assert_true(gap >= 0.99, "%s and %s: %.2f" % [p, other, gap])
		if absf(p.y - Z) < 8.0 and item["item"] != ITEM.LAMP and item["item"] != ITEM.LANTERN:
			var across := _off(made, p)
			var free := maxf(across - depth - 0.15, _walk(made) - across - depth)
			assert_true(free >= 1.19, "%d leaves %.2f m at %s" % [item["item"], free, p])


func test_bollards_stand_in_the_old_town_on_a_share_of_the_stretches() -> void:
	var made := _made(_town(ZONE.OLD_TOWN), [_street(2)])
	var bollards := _items(made, Rect2(-50, -50, 1700, 620), ITEM.BOLLARD)
	# 30 % of 2 x 750 slots.
	assert_true(bollards.size() > 250 and bollards.size() < 650, "%d" % bollards.size())
	_rules.bollard_share = 0.0
	assert_eq(_items(made, Rect2(-50, -50, 1700, 620), ITEM.BOLLARD).size(), 0)
	_rules.bollard_share = 0.3
	Paving._alive.clear()
	var other := _made(_town(ZONE.INNER_CITY), [_street(2)])
	assert_eq(_items(other, Rect2(-50, -50, 1700, 620), ITEM.BOLLARD).size(), 0)


func test_columns_and_racks_follow_their_shares() -> void:
	var runs := [_street(2)]
	for n in 6:
		var x := 200.0 + n * 220.0
		runs.append({"class": 4, "points": PackedVector2Array([Vector2(x, Z), Vector2(x, 450)])})
	var main := PackedVector2Array([Vector2(10, Z)])
	for n in 6:
		main.append(Vector2(200.0 + n * 220.0, Z))
	main.append(Vector2(1510, Z))
	runs[0] = {"class": 2, "points": main}
	_rules.column_share = 1.0
	_rules.rack_share = 1.0
	var made := _made(_town(ZONE.INNER_CITY), runs)
	assert_eq(_items(made, Rect2(-50, -50, 1700, 620), ITEM.COLUMN).size(), 6, "one a junction")
	var shelters := _items(made, Rect2(-50, -50, 1700, 620), ITEM.SHELTER)
	var racks := _items(made, Rect2(-50, -50, 1700, 620), ITEM.RACK)
	assert_true(shelters.size() > 0 and racks.size() == shelters.size(), "%d" % racks.size())
	_rules.column_share = 0.0
	assert_eq(_items(made, Rect2(-50, -50, 1700, 620), ITEM.COLUMN).size(), 0)


func _blocks() -> Array:
	var out := []
	for n in 6:
		out.append(Rect2(60 + n * 70.0, Z + 25, 45, 12))
	return out


func test_a_carpet_frame_stands_on_grass_behind_every_block() -> void:
	var houses := _blocks()
	var made := _made(_town(ZONE.BLOCK_ESTATE), [_street(3, 500.0)], houses)
	var frames := _items(made, Rect2(-50, -50, 700, 620), ITEM.FRAME)
	assert_eq(frames.size(), houses.size())
	for n in houses.size():
		var mine := 0
		for frame in frames:
			var p: Vector2 = frame["position"]
			var house: Rect2 = houses[n]
			if absf(p.x - house.get_center().x) < 35.0:
				mine += 1
				# Behind: farther from the street than the block.
				assert_true(p.y > house.end.y + 9.9 and p.y < house.end.y + 20.1, "%s" % p)
		assert_eq(mine, 1, "one a block")
	Paving._alive.clear()
	var setts := _town(ZONE.BLOCK_ESTATE, TownGroundRules.Ground.SETTS)
	var none := _made(setts, [_street(3, 500.0)], houses)
	assert_eq(_items(none, Rect2(-50, -50, 700, 620), ITEM.FRAME).size(), 0, "no lawn")


func test_one_bin_shelter_for_every_three_blocks_by_the_street() -> void:
	var houses := _blocks()
	var made := _made(_town(ZONE.BLOCK_ESTATE), [_street(3, 500.0)], houses)
	_rules.bin_shelter_cell_m = 512.0
	var shelters := _items(made, Rect2(-50, -50, 700, 620), ITEM.BIN_SHELTER)
	assert_eq(shelters.size(), 2, "six blocks")
	for shelter in shelters:
		var p: Vector2 = shelter["position"]
		var nearest := INF
		for house: Rect2 in houses:
			nearest = minf(nearest, p.distance_to(p.clamp(house.position, house.end)))
		assert_true(nearest <= 40.0 and absf(p.y - Z) < 20.0, "%s" % p)
	Paving._alive.clear()
	var detached := _made(_town(ZONE.DETACHED_HOUSES), [_street(3, 500.0)], houses)
	assert_eq(_items(detached, Rect2(-50, -50, 700, 620), ITEM.BIN_SHELTER).size(), 0)


func test_a_stretch_of_one_item_is_drawn_where_the_item_stands() -> void:
	var made := _made(_town(ZONE.OLD_TOWN), [_street(2)])
	var items := _items(made)
	assert_true(items.size() > 10)
	for n in range(0, items.size(), 7):
		var item := items[n]
		var slice := TownFurniture.slice_of(item)
		var at := RoadFurnitureItems.item(slice, slice["verts"], 0, SEED, 1)
		assert_true(at["position"].distance_to(item["position"]) < 0.01)
		assert_eq(at["u"], item["dir"])
		assert_eq([slice["kind"], slice["param"]], TownFurniture.DRAWN[item["item"]])


func test_stands_at_answers_for_a_point() -> void:
	var made := _made(_town(ZONE.OLD_TOWN), [_street(2)])
	var town: TownFurniture = made["town"]
	var bench := _items(made, Rect2(-50, -50, 1700, 620), ITEM.BENCH)[0]
	assert_true(town.stands_at(made["planner"], bench["position"], 0.5))
	assert_false(town.stands_at(made["planner"], Vector2(500, 50), 3.0))


## The railings of one hand-made zebra crossing at 700 m along a street of `class_id`.
func _railings_of(class_id: int) -> Array[Dictionary]:
	var made := _made(_town(ZONE.DETACHED_HOUSES), [_street(class_id)])
	var work := TownFurniturePlanner.new(made["town"], made["planner"], Rect2(0, 0, 1600, 512))
	var found_by := (made["planner"] as RoadFurniturePlanner).plan_rect(work.area())
	var items: Array[Dictionary] = work.plan(found_by)["items"]
	var zebra := {"kind": KIND.ZEBRA, "class": class_id, "run": 0, "s_first": 700.0}
	var found: Array[Dictionary] = [zebra]
	work._railings(found)
	return items.filter(func(item: Dictionary) -> bool: return item["item"] == ITEM.RAILING)


func test_railings_stand_both_sides_of_a_class_2_zebra_only() -> void:
	var railings := _railings_of(2)
	assert_eq(railings.size(), 4, "before and after, on both sides")
	for item in railings:
		var away := absf((item["position"] as Vector2).x - 710.0)
		assert_true(away > 3.0 and away < 8.0, "%.1f m from the zebra" % away)
	assert_eq(_railings_of(3).size(), 0)


func test_only_lamps_and_shelters_stay_without_the_small_things() -> void:
	for item in TownFurniture.DRAWN.size():
		var small: bool = TownFurniture.DRAWN[item][0] in TownFurniture.SMALL_KINDS
		var kept := item in [ITEM.LAMP, ITEM.LANTERN, ITEM.SHELTER, ITEM.BIN_SHELTER]
		assert_eq(small, not kept, "item %d" % item)


func test_the_rules_table_is_complete_for_every_new_kind() -> void:
	assert_eq(_rules.problem(), "")
	var road := RoadFurnitureRules.load_default()
	for item in TownFurniture.DRAWN.size():
		assert_true(road.visibility_for(TownFurniture.DRAWN[item][0]) > 0.0, "item %d" % item)
	_rules.bin_size_m = Vector2.ZERO
	assert_true(_rules.problem() != "")


func test_the_chunk_plan_leaves_the_small_things_out_on_low() -> void:
	var made := _made(_town(ZONE.OLD_TOWN), [_street(2)])
	var field := RoadFurnitureField.new()
	field.rules = RoadFurnitureRules.load_default()
	field._planner = made["planner"]
	field._mpu = 128.0
	field._ground = func(_p: Vector2) -> float: return 0.0
	field.set_town(made["town"])
	for small: bool in [true, false]:
		field.small_things = small
		var counts: PackedInt32Array = field.plan_chunk(Vector2i(1, 1))["counts"]
		assert_eq(counts[KIND.STREET_SET] > 0, small, "street set")
		assert_true(counts[KIND.LANTERN] > 0, "lamps stay")
	field.free()


func test_benches_need_the_sidewalk_the_rules_ask_for() -> void:
	var made := _made(_town(ZONE.INNER_CITY), [_street(2)])
	_rules.bench_walk_m = _walk(made) + 1.0
	assert_eq(_items(made, Rect2(-50, -50, 1700, 620), ITEM.BENCH).size(), 0)
	_rules.bench_walk_m = 1.0
	assert_true(_items(made, Rect2(-50, -50, 1700, 620), ITEM.BENCH).size() > 0)


## A space over `runs` as a plan has it, with a bin at `p` asked.
func _takes(space: TownFurnitureSpace, p: Vector2) -> bool:
	return space.clear(TownFurniturePlanner._item(ITEM.BIN, p, Vector2.UP, Vector2(0.5, 0.5), 0.0))


func _space_of(made: Dictionary) -> TownFurnitureSpace:
	var space := TownFurnitureSpace.new(made["town"])
	(made["paving"] as TownPaving).prepare_base((made["town"] as TownFurniture).index)
	space.index_area(Rect2(-50, -50, 1700, 620))
	return space


func test_nothing_stands_in_water_or_on_a_railway_bed() -> void:
	var made := _made(_town(ZONE.OLD_TOWN), [_street(2)])
	var paving: TownPaving = made["paving"]
	paving.water = func(p: Vector2) -> bool: return p.x > 500.0 and p.x < 600.0
	paving.rails.append(
		[PackedVector2Array([Vector2(700, 0), Vector2(700, 400)]), 3.0, Rect2(697, 0, 6, 400)]
	)
	var space := _space_of(made)
	assert_true(_takes(space, Vector2(450, Z + 40)))
	assert_false(_takes(space, Vector2(550, Z + 40)), "water")
	assert_false(_takes(space, Vector2(703, Z + 40)), "railway bed")


func test_nothing_stands_on_a_cycle_path() -> void:
	var town := _town(ZONE.DETACHED_HOUSES)
	town.cycles = {77: true}
	var cycle := _street(6, 400.0, Z + 60)
	cycle["id"] = 77
	var made := _made(town, [_street(2), cycle])
	var space := _space_of(made)
	assert_true(_takes(space, Vector2(200, Z + 90)))
	assert_false(_takes(space, Vector2(200, Z + 60)), "cycle path")


func test_nothing_stands_in_a_parking_bay() -> void:
	var rules := TownPavingRules.shipped().duplicate() as TownPavingRules
	rules.bay_share = 1.0
	var paved := Paving.paved(_town(ZONE.BLOCK_ESTATE), [_street(4)], [], rules)
	var paving: TownPaving = paved[0]
	var town := TownFurniture.make(paving, paved[1], null, _rules)
	var space := _space_of({"town": town, "paving": paving})
	var look := paving.look(0)
	var found := 0
	for i in look.intervals():
		var bay: float = look.side_at(i, look.along[i], 1)[LANE.BAY]
		if bay < 1.0:
			continue
		var x := (look.points[i].x + look.points[i + 1].x) * 0.5
		var y := Z + paving.half_width(0) + bay * 0.5
		assert_false(_takes(space, Vector2(x, y)), "bay")
		found += 1
	assert_true(found > 0, "no bay on the fixture street")


func test_an_item_on_the_building_mask_is_refused() -> void:
	var made := _made(_town(ZONE.OLD_TOWN), [_street(2)])
	var space := _space_of(made)
	var p := Vector2(450, Z + 40)
	assert_true(_takes(space, p))
	var mpu := MapScale.metres_per_unit
	BuildingMask.active = BuildingMask.new(
		BuildingFootprints.new(Paving.buildings_of([Rect2(p.x - 0.5, p.y - 2.0, 1.0, 1.0)])),
		1.0 / mpu
	)
	assert_false(_takes(space, p), "within 1 m of a footprint")
	BuildingMask.active = null


## The estate items of `rect`, from a town that has planned nothing before (no kept sites).
func _estate_items(houses: Array, rect: Rect2) -> Array[Dictionary]:
	Paving._alive.clear()
	var made := _made(_town(ZONE.BLOCK_ESTATE), [_street(3, 500.0)], houses)
	var out: Array[Dictionary] = []
	for item in _items(made, rect):
		if item["item"] in [ITEM.FRAME, ITEM.BIN_SHELTER]:
			out.append(item)
	return out


func test_estate_items_do_not_change_with_the_chunking() -> void:
	# Blocks across the chunk border at x = 256 and the cell border at x = 160.
	var houses := [
		Rect2(135, Z + 25, 45, 12),
		Rect2(232, Z + 25, 45, 12),
		Rect2(232, Z + 75, 45, 12),
		Rect2(340, Z + 25, 45, 12),
		Rect2(420, Z + 25, 45, 12)
	]
	var whole := _keys(_estate_items(houses, Rect2(0, 0, 768, 512)))
	var tiles: Array[String] = []
	for x in [512, 0, 256]:
		for y in [256, 0]:
			tiles.append_array(_keys(_estate_items(houses, Rect2(x, y, 256, 256))))
	tiles.sort()
	assert_eq(tiles, whole)
	var frames := 0
	for key in whole:
		frames += 1 if key.begins_with("%d " % ITEM.FRAME) else 0
	assert_eq(frames, houses.size(), "one a block")


func test_village_shelters_of_close_centres_do_not_overlap() -> void:
	for apart: float in [0.0, 1.0, 120.0]:
		Paving._alive.clear()
		var town := Villages.new()
		town.fill(Rect2(0, 0, 1600, 512), ZONE.VILLAGE)
		town.centres = [Vector2(300, Z + 40), Vector2(300 + apart, Z + 40)]
		var made := _made(town, [_street(3)])
		var shelters := _items(made, Rect2(-50, -50, 1700, 620), ITEM.SHELTER)
		assert_eq(shelters.size(), 1 if apart < 5.0 else 2, "%.0f m apart" % apart)
