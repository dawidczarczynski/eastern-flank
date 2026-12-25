# gdlint: disable=max-public-methods
extends TestCase
## Fences and walls, heating pipes, transformers and power lines of the towns (TASK-274f):
## TownFences on fixture streets and areas, one per row of the rule table.

const Fixtures := preload("res://tests/fixtures.gd")
const Paving := preload("res://tests/unit/test_town_paving.gd")
const ZONE := TownGroundRules.Zone
const KIND := TownFences.Kind
const SUPPLY := TownFences.Supply
const SEED := 7
## The street of most tests: west to east along z = 256, metres.
const Z := 256.0
const WHOLE := Rect2(-50, -50, 1700, 620)

var _rules: TownFenceRules


func before_each() -> void:
	_rules = TownFenceRules.load_default()
	_rules.village_fences_enabled = true
	_rules.village_share = 1.0
	_rules.town_share = 1.0


func after_each() -> void:
	Paving._alive.clear()
	MapScale.reset()
	VisualScale.reset()


func _town(zone: int, width := 1600.0) -> Paving.Town:
	return Paving.Town.new().fill(Rect2(0, 0, width, 512), zone)


func _street(class_id := 4, length := 1500.0, z := Z) -> Dictionary:
	return Paving.street(class_id, z, 10.0, 10.0 + length)


func _across(class_id: int, x: float) -> Dictionary:
	return {"class": class_id, "points": PackedVector2Array([Vector2(x, 20), Vector2(x, 480)])}


## The fences of a map; `types`: house number -> building type name; `setup` may change the paving
## (TownPaving) before the plan.
func _made(
	town: TownGround, runs: Array, houses: Array = [], types := {}, setup := Callable()
) -> TownFences:
	var paved := Paving.paved(town, runs, houses)
	var paving: TownPaving = paved[0]
	if setup.is_valid():
		setup.call(paving)
	var geometry := Paving.buildings_of(houses)
	for i: int in types:
		geometry.types[i] = BuildingTags.shipped().type_id(types[i])
	var furniture := TownFurniture.make(paving, paved[1], geometry, TownFurnitureRules.shipped())
	var world := {"built_up": func(_p: Vector2) -> bool: return true}
	var planner := RoadFurniturePlanner.new(
		RoadFurnitureRules.load_default(), RoadFurnitureRuns.runs_of(paved[2]), world, SEED
	)
	var index := TownFenceIndex.make(paving, paved[1], geometry, _rules, SEED)
	return TownFences.make(furniture, planner, index, _rules)


## Houses of 12 x 10 m, their fronts 14 m from the street, west ends at `from`.
func _houses(from: Array, z := Z + 14.0) -> Array:
	return from.map(func(x: float) -> Rect2: return Rect2(x, z, 12, 10))


func _ring(rect: Rect2) -> PackedVector2Array:
	var e := rect.end
	return PackedVector2Array(
		[rect.position, Vector2(e.x, rect.position.y), e, Vector2(rect.position.x, e.y)]
	)


func _kind_of(tag: String) -> int:
	return TownGroundRules.shipped().area_tags.find(tag)


func _of_kind(fences: TownFences, kind: KIND) -> Array[TownFences.Line]:
	return fences.lines_in(WHOLE).filter(
		func(line: TownFences.Line) -> bool: return line.kind == kind
	)


## Every half metre of the lines.
func _points(lines: Array[TownFences.Line]) -> PackedVector2Array:
	var out := PackedVector2Array()
	for line in lines:
		var packed := ScatterPolyline.packed(line.points)
		var total := packed[packed.size() - 1].z
		for k in ceili(total * 2.0) + 1:
			var at := ScatterPolyline.point_at(packed, minf(k * 0.5, total))
			out.append(Vector2(at.x, at.y))
	return out


func _length(lines: Array[TownFences.Line]) -> float:
	var out := 0.0
	for line in lines:
		out += ScatterPolyline.packed(line.points)[line.points.size() - 1].z
	return out


# --- the table ---


func test_the_shipped_table_is_complete_and_village_fences_are_on() -> void:
	assert_eq(TownFenceRules.shipped().problem(), "")
	assert_true(TownFenceRules.shipped().village_fences_enabled)
	_rules.village_styles = PackedByteArray([99])
	assert_true(_rules.problem() != "")


func test_the_share_and_styles_of_rows_follow_the_table() -> void:
	var shipped := TownFenceRules.load_default()
	_rules.village_share = shipped.village_share
	_rules.town_share = shipped.town_share
	var from := []
	for n in 200:
		from.append(20.0 + n * 7.0)
	var fences := _made(_town(ZONE.VILLAGE), [_street()], _houses(from))
	for village: bool in [true, false]:
		var styles := _rules.village_styles if village else _rules.town_styles
		var share := _rules.village_share if village else _rules.town_share
		var with := 0
		var per := {}
		for i in 200:
			var style := fences_style(fences, i, village)
			if style >= 0:
				with += 1
				per[style] = per.get(style, 0) + 1
				assert_true(style in styles, "style %d" % style)
		assert_true(absf(with / 200.0 - share) <= 0.1, "%d of 200, not %.2f" % [with, share])
		for style in styles:
			var part: float = per.get(style, 0) / float(with)
			assert_true(absf(part - 1.0 / styles.size()) <= 0.1, "style %d: %.2f" % [style, part])


static func fences_style(fences: TownFences, i: int, village: bool) -> int:
	return TownFenceRows.new(fences).style_of([[0, 0.0, 0.0, 0.0, 0.0, i]], village)


func test_another_table_makes_another_plan() -> void:
	var houses := _houses([100, 125, 150])
	assert_true(
		_length(_of_kind(_made(_town(ZONE.VILLAGE), [_street()], houses), KIND.HOUSE)) > 30.0
	)
	_rules.village_share = 0.0
	assert_eq(_of_kind(_made(_town(ZONE.VILLAGE), [_street()], houses), KIND.HOUSE).size(), 0)


func test_kinds_have_the_heights_of_the_table() -> void:
	var heights := {0: 2.0, 1: 1.5, 2: 1.5, 3: 2.0, 4: 2.0, 5: 1.1, 6: 1.3, 7: 1.2, 9: 1.3, 10: 1.3}
	for n: int in heights:
		assert_true(absf(_rules.styles[n].height_m - heights[n]) < 0.001, _rules.styles[n].name)
	assert_eq(_rules.styles[8].also, 9)


# --- houses ---


func test_a_row_has_one_style_and_a_gate_at_every_house() -> void:
	for zone: int in [ZONE.VILLAGE, ZONE.LARGE_VILLAGE, ZONE.DETACHED_HOUSES]:
		var fences := _made(_town(zone), [_street()], _houses([100, 125, 150]))
		var lines := _of_kind(fences, KIND.HOUSE)
		assert_eq(lines.size(), 4, "zone %d" % zone)
		var ends: Array = []
		for line in lines:
			assert_eq(line.style, lines[0].style)
			ends.append(Vector2(line.box.position.x, line.box.end.x))
		ends.sort()
		for k in range(1, ends.size()):
			assert_true(absf(ends[k].x - ends[k - 1].y - _rules.house_gate_m) < 0.2, "%s" % [ends])


func test_a_row_stands_1_m_behind_the_sidewalk_or_the_verge() -> void:
	for zone: int in [ZONE.VILLAGE, ZONE.DETACHED_HOUSES]:
		var fences := _made(_town(zone), [_street()], _houses([100, 125, 150]))
		for p in _points(_of_kind(fences, KIND.HOUSE)):
			var edge := fences.edge(0, p.x - 10.0, 1)
			var off := edge.x + (0.0 if edge.z > 0.0 else fences.verge(0, p.x - 10.0))
			assert_true(absf(p.y - Z - off - 1.0) < 0.05, "%.2f, not %.2f" % [p.y - Z, off + 1.0])


func test_a_gap_of_more_than_40_m_begins_a_new_row() -> void:
	var rows := func(x: float) -> int:
		var fences := _made(_town(ZONE.VILLAGE), [_street()], _houses([100, x]))
		return TownFenceRows.new(fences).rows_of(0, _rules.village_zones).size()
	assert_eq(rows.call(150.0), 1)
	assert_eq(rows.call(155.0), 2)


func test_estates_and_far_houses_have_no_fence() -> void:
	assert_eq(
		_of_kind(_made(_town(ZONE.BLOCK_ESTATE), [_street()], _houses([100])), KIND.HOUSE).size(), 0
	)
	var far := _houses([100], Z + 40.0)
	assert_eq(_of_kind(_made(_town(ZONE.VILLAGE), [_street()], far), KIND.HOUSE).size(), 0)


func test_the_village_switch_changes_nothing_but_village_fences() -> void:
	var houses := _houses([100, 125, 150, 300, 330])
	var on := _made(_mixed_town(), [_street(), _across(3, 210)], houses)
	var with := on.stretches(WHOLE)
	var wires := on.spans_in(WHOLE).size()
	assert_true(_of_kind(on, KIND.HOUSE).size() > 0)
	_rules.village_fences_enabled = false
	var off := _made(_mixed_town(), [_street(), _across(3, 210)], houses)
	assert_eq(_of_kind(off, KIND.HOUSE).size(), 0)
	var rest := with.filter(
		func(slice: Dictionary) -> bool:
			return slice["kind"] == TownFences.Group.SUPPLY or slice["param"] not in [5, 6, 7]
	)
	assert_true(rest.size() > 5, "%d" % rest.size())
	assert_eq(rest, off.stretches(WHOLE))
	assert_eq(wires, off.spans_in(WHOLE).size())


func _mixed_town() -> Paving.Town:
	var town := _town(ZONE.VILLAGE)
	town.add_area(1, _kind_of("landuse=cemetery"), _ring(Rect2(400, 300, 80, 60)))
	return town


# --- nothing in the way ---


func test_lines_cross_no_paving_house_railway_or_water() -> void:
	var town := _town(ZONE.DETACHED_HOUSES)
	town.add_area(1, _kind_of("landuse=industrial"), _ring(Rect2(500, 200, 220, 200)))
	town.add_area(2, _kind_of("landuse=allotments"), _ring(Rect2(900, 300, 160, 120)))
	town.cycles = {77: true}
	var cycle := _across(6, 960.0)
	cycle["id"] = 77
	var houses := _houses([100, 125, 150, 715, 1050])
	var block := func(paving: TownPaving) -> void:
		paving.water = func(p: Vector2) -> bool: return p.x > 1000.0 and p.x < 1015.0
		paving.add_rail(PackedVector2Array([Vector2(600, 0), Vector2(610, 500)]), 3.0)
	var runs := [_street(), _across(4, 140), _across(2, 560), cycle]
	var fences := _made(town, runs, houses, {}, block)
	var lines := fences.lines_in(WHOLE)
	var points := _points(lines)
	assert_true(points.size() > 1000, "%d" % points.size())
	var space := TownFenceSpace.new(fences)
	for p in points:
		assert_true(space.road_room(p) >= 0.55, "road at %s: %.2f" % [p, space.road_room(p)])
		assert_true(space.solid_room(p) >= 0.4, "house, water or rail at %s" % p)
		# (without the index of TownFenceSpace)
		assert_false(p.x > 1000.0 and p.x < 1015.0, "water %s" % p)
		assert_true(absf(p.y - Z) > 3.0 and absf(p.x - 560.0) > 3.0, "road %s" % p)
		for house: Rect2 in houses:
			assert_false(house.has_point(p), "house %s" % p)


func test_a_wide_street_is_known_beyond_its_own_tile_of_the_index() -> void:
	var z := 8.0 * TownFenceSpace.TILE_M - 6.0
	var fences := _made(_town(ZONE.OLD_TOWN), [_street(2, 1500.0, z)])
	var edge := fences.edge(0, 300.0, 1)
	assert_true(edge.x > 5.0 and edge.z > 0.0, "%s" % edge)
	var room := TownFenceSpace.new(fences).road_room(Vector2(310, z + edge.x + 1.0))
	assert_true(absf(room - 1.0) < 0.05, "%.2f" % room)


func test_fences_keep_off_lamps_furniture_trees_and_places() -> void:
	var town := _town(ZONE.DETACHED_HOUSES)
	town.add_area(1, _kind_of("landuse=allotments"), _ring(Rect2(900, 300, 160, 120)))
	var fences := _made(town, [_street(3), _across(3, 600)], _houses([100, 125, 150, 175, 200]))
	var things := PackedVector2Array()
	var trees := PackedVector2Array()
	var free := _made(town, [_street(3), _across(3, 600)], _houses([100, 125, 150, 175, 200]))
	var before := _points(free.lines_in(WHOLE))
	for k in range(5, before.size(), 40):
		(trees if k % 80 == 5 else things).append(before[k])
	fences.town.avoid(trees, things)
	var points := _points(fences.lines_in(WHOLE))
	assert_true(things.size() > 5 and trees.size() > 5 and points.size() > before.size() / 2)
	var items := 0
	for p in points:
		for thing in things:
			assert_true(p.distance_to(thing) >= _rules.place_room_m - 0.1, "place %s" % p)
		for tree in trees:
			assert_true(p.distance_to(tree) >= _rules.tree_room_m - 0.1, "tree %s" % p)
		for item in fences.furniture_near(p, 8.0):
			items += 1
			assert_true(TownFurniture.distance_to(item, p) >= 0.2, "%s" % item)
	assert_true(items > 5, "%d" % items)


func test_a_house_fence_keeps_off_poles_stations_hedges_and_older_fences() -> void:
	var town := _town(ZONE.VILLAGE)
	var houses := _houses(range(20, 1480, 30))
	var plain := _made(town, [_street()], houses)
	var bare := _of_kind(plain, KIND.HOUSE)
	# (a cemetery whose wall runs along the row)
	town.add_area(1, _kind_of("landuse=cemetery"), _ring(Rect2(700, bare[0].points[0].y, 60, 9)))
	var fences := _made(town, [_street()], houses)
	fences.hedges.append(bare[2])
	var lines := _of_kind(fences, KIND.HOUSE)
	var points := _points(lines)
	assert_true(points.size() > 1000, "%d" % points.size())
	var walls := _of_kind(fences, KIND.BORDER)
	assert_true(walls.size() > 0)
	for p in points:
		assert_true(bare[2].distance(p, 2.0) >= _rules.hedge_room_m - 0.05, "hedge %s" % p)
		for wall in walls:
			assert_true(wall.distance(p, 2.0) >= _rules.line_room_m - 0.05, "wall %s" % p)
	var near := 0
	for item in fences.poles_in(WHOLE) + fences.transformers_in(WHOLE):
		for line in lines:
			if line.box.grow(3.0).has_point(item["position"]):
				for p in _points([line] as Array[TownFences.Line]):
					near += 1
					assert_true(TownFurniture.distance_to(item, p) >= _rules.item_room_m - 0.05)
	assert_true(near > 0, "nothing stands near a fence")


func test_the_furniture_of_a_quarter_is_that_of_its_chunk() -> void:
	var runs := [_street(3), _across(3, 600)]
	var alone := _made(_town(ZONE.DETACHED_HOUSES), runs)
	var known := _made(_town(ZONE.DETACHED_HOUSES), runs)
	known.town.keeps_standing = true
	var side := RoadFurnitureField.CHUNK_UNITS * MapScale.metres_per_unit
	for x in ceili(1600 / side):
		for y in ceili(512 / side):
			known.town.apply(known.planner, Rect2(Vector2(x, y) * side, Vector2.ONE * side))
	var places := func(fences: TownFences) -> Array:
		var out := fences.furniture_in(Rect2(0, 0, 1600, 512)).map(
			func(item: Dictionary) -> Array: return [item["item"], item["position"]]
		)
		out.sort()
		return out
	var found: Array = places.call(alone)
	assert_true(found.size() > 20, "%d" % found.size())
	assert_eq(found, places.call(known))


# --- borders ---


func _area_town(zone: int, tag: String, rect: Rect2) -> Paving.Town:
	var town := _town(zone)
	town.add_area(1, _kind_of(tag), _ring(rect))
	return town


func test_every_fenced_area_has_the_style_of_its_row() -> void:
	for n in _rules.border_tags.size():
		var tag := _rules.border_tags[n]
		var town := _area_town(ZONE.WASTELAND, tag, Rect2(200, 300, 100, 100))
		var lines := _of_kind(_made(town, [_street()]), KIND.BORDER)
		assert_true(_length(lines) > 380.0, "%s: %.0f m" % [tag, _length(lines)])
		for line in lines:
			assert_true(line.style in [_rules.border_styles[n], _rules.border_other_styles[n]], tag)


func test_small_works_yards_have_no_fence() -> void:
	var town := _area_town(ZONE.OUTSKIRTS, "landuse=industrial", Rect2(200, 300, 60, 60))
	assert_eq(_of_kind(_made(town, [_street()]), KIND.BORDER).size(), 0)


func test_a_road_through_an_area_opens_its_width_and_two_metres_and_there_is_a_gate() -> void:
	var town := _area_town(ZONE.WASTELAND, "landuse=cemetery", Rect2(200, 300, 100, 100))
	var fences := _made(town, [_street(), _across(4, 250)])
	var lines := _of_kind(fences, KIND.BORDER)
	var half := fences.town.paving.half_width(1)
	var near := INF
	for p in _points(lines):
		near = minf(near, absf(p.x - 250.0))
	assert_true(absf(near - half - _rules.road_side_m) < 0.2, "%.2f beside %.2f" % [near, half])
	var open := 400.0 - _length(lines)
	var gaps := 4.0 * (half + _rules.road_side_m) + _rules.gate_m
	assert_true(absf(open - gaps) < 4.0, "%.1f m open, not %.1f" % [open, gaps])


func test_neighbours_share_the_higher_fence() -> void:
	var town := _town(ZONE.WASTELAND)
	town.add_area(1, _kind_of("landuse=allotments"), _ring(Rect2(200, 300, 100, 100)))
	town.add_area(2, _kind_of("landuse=industrial"), _ring(Rect2(300, 300, 100, 100)))
	var lines := _of_kind(_made(town, []), KIND.BORDER)
	var seen := {}
	for line in lines:
		for p in _points([line] as Array[TownFences.Line]):
			if absf(p.x - 300.0) < 2.0 and p.y > 310.0 and p.y < 390.0:
				seen[line.style] = true
	assert_eq(seen.keys(), [0])


## The longest stretch of the outline of `rect` without a fence on it, metres (the
## outline is closed: a stretch may lie across its first corner).
func _widest_opening(rect: Rect2, lines: Array[TownFences.Line]) -> float:
	var ring := _ring(rect)
	ring.append(ring[0])
	var packed := ScatterPolyline.packed(ring)
	var total := packed[packed.size() - 1].z
	var longest := 0.0
	var run := 0.0
	for k in ceili(total * 8.0):
		var at := ScatterPolyline.point_at(packed, fposmod(k * 0.25, total))
		var p := Vector2(at.x, at.y)
		var closed := lines.any(
			func(line: TownFences.Line) -> bool: return line.distance(p, 1.0) < 0.1
		)
		run = 0.0 if closed else run + 0.25
		longest = maxf(longest, run)
	return longest


func test_the_gate_is_whole_where_the_road_comes_to_the_first_corner() -> void:
	var rect := Rect2(200, 300, 100, 100)
	for corner: Vector2 in _ring(rect):
		var way := (corner - rect.get_center()).normalized()
		var road := {
			"class": 4, "points": PackedVector2Array([corner + way * 60.0, corner + way * 8.0])
		}
		var town := _area_town(ZONE.WASTELAND, "landuse=cemetery", rect)
		var lines := _of_kind(_made(town, [road]), KIND.BORDER)
		assert_true(_length(lines) > 380.0, "%.0f" % _length(lines))
		var open := _widest_opening(rect.grow(-_rules.border_shifts_m[0]), lines)
		assert_true(open >= _rules.gate_m - 0.3, "gate of %.2f m at %s" % [open, corner])


func test_half_of_the_cemeteries_take_the_other_style() -> void:
	var town := _town(ZONE.WASTELAND)
	for n in 200:
		var at := Vector2(20 + (n % 40) * 38.0, 20 + n / 40 * 90.0)
		town.add_area(n + 1, _kind_of("landuse=cemetery"), _ring(Rect2(at, Vector2(20, 20))))
	var row := _rules.border_tags.find("landuse=cemetery")
	var other := 0
	var borders := _made(town, []).index.borders
	assert_eq(borders.size(), 200)
	for border in borders:
		assert_true(border.style in [_rules.border_styles[row], _rules.border_other_styles[row]])
		other += int(border.style == _rules.border_other_styles[row])
	assert_true(absf(other / 200.0 - 0.5) <= 0.1, "%d of 200" % other)


# --- schools ---


func test_a_school_fence_keeps_off_a_car_park() -> void:
	var town := _town(ZONE.WASTELAND)
	var park := Rect2(280, 325, 90, 60)
	town.add_area(1, _kind_of("amenity=parking"), _ring(park))
	var house := Rect2(300, 300, 50, 20)
	var points := _points(_of_kind(_made(town, [], [house], {0: "school"}), KIND.SCHOOL))
	assert_true(points.size() > 100, "%d" % points.size())
	for p in points:
		assert_false(park.has_point(p), "on the car park %s" % p)


func test_a_school_fence_stands_15_m_off_and_back_from_a_road() -> void:
	var house := Rect2(300, 300, 50, 20)
	var lines := _of_kind(_made(_town(ZONE.WASTELAND), [], [house], {0: "school"}), KIND.SCHOOL)
	var box := lines[0].box
	for line in lines:
		box = box.merge(line.box)
		assert_eq(line.style, _rules.school_style)
	assert_true(box.is_equal_approx(house.grow(15)), "%s" % box)
	var road := _street(4, 1500.0, 292.0)
	var fences := _made(_town(ZONE.WASTELAND), [road], [house], {0: "kindergarten"})
	lines = _of_kind(fences, KIND.SCHOOL)
	assert_true(_length(lines) > 50.0, "%.0f" % _length(lines))
	for p in _points(lines):
		assert_true(p.y > 292.0 + fences.town.paving.half_width(0), "beyond the road %s" % p)


func test_a_school_without_room_has_no_fence() -> void:
	var house := Rect2(300, 300, 50, 20)
	var runs := [
		_across(4, 295), _across(4, 355), _street(4, 900.0, 295.0), _street(4, 900.0, 325.0)
	]
	var lines := _of_kind(_made(_town(ZONE.WASTELAND), runs, [house], {0: "school"}), KIND.SCHOOL)
	assert_eq(lines.size(), 0)


# --- yard walls ---


func test_narrow_gaps_of_the_inner_city_get_a_wall_with_a_passage() -> void:
	var houses := _houses([100, 119, 143], Z + 6.0)
	var zone: int = _rules.yard_zones[0]
	var lines := _of_kind(_made(_town(zone), [_street(3)], houses), KIND.YARD)
	assert_eq(lines.size(), 2, "the gap of 7 m, not that of 12 m")
	for line in lines:
		assert_true(line.box.position.x > 111.9 and line.box.end.x < 119.1, "%s" % line.box)
	assert_true(absf(_length(lines) - (7.0 - _rules.yard_passage_m)) < 0.4, "%.2f" % _length(lines))


# --- power lines ---


func test_a_village_street_has_poles_every_40_m_on_one_side_and_wires_between_them() -> void:
	var fences := _made(_town(ZONE.VILLAGE), [_street(4)])
	assert_eq(fences.power_lines(0).size(), 1)
	var poles := fences.poles_in(WHOLE)
	var spans := fences.spans_in(WHOLE)
	assert_true(poles.size() >= 36, "%d" % poles.size())
	assert_eq(spans.size(), poles.size() - 1)
	var side := signf(poles[0]["position"].y - Z)
	var hand := 1 if side > 0.0 else 0
	var standard := 0
	for pole in poles:
		var p: Vector2 = pole["position"]
		var edge := fences.edge(0, p.x - 10.0, hand)
		assert_true(absf(p.y - Z) >= edge.x + 0.3, "on the paving %s" % p)
		standard += int(absf(absf(p.y - Z) - edge.y - 2.0) < 0.3 or edge.x > edge.y)
	assert_true(standard > poles.size() * 0.8, "%d of %d" % [standard, poles.size()])
	for k in spans.size():
		var span: TownSupply.Span = spans[k]
		assert_eq(span.a, poles[k]["position"])
		assert_eq(span.b, poles[k + 1]["position"])
		assert_eq(signf(span.b.y - Z), side)
		assert_true(span.sag >= 0.5 and span.sag <= 1.5, "sag %.2f" % span.sag)
	assert_eq(_made(_town(ZONE.BLOCK_ESTATE), [_street(4)]).poles_in(WHOLE).size(), 0)


func test_wires_keep_5_m_over_a_hump_and_a_deep_valley_has_the_shipped_sag() -> void:
	var fences := _made(_town(ZONE.VILLAGE), [_street(4)])
	fences.ground = func(p: Vector2) -> float: return 2.6 * sin(p.x * 0.05)
	var spans := fences.spans_in(WHOLE)
	assert_true(spans.size() > 10, "%d" % spans.size())
	for span: TownSupply.Span in spans:
		assert_true(span.sag >= 0.5 and span.sag <= 1.5, "sag %.2f" % span.sag)
		var points := TownWireMesh.points_of(span, 0, _rules, 1.0, fences.ground)
		for n in 21:
			var t := n / 20.0
			var p := span.a.lerp(span.b, t)
			var ends := lerpf(points[0].y, points[points.size() - 1].y, t)
			var wire := ends - 4.0 * t * (1.0 - t) * span.sag
			assert_true(wire - float(fences.ground.call(p)) >= 4.99, "%.2f" % wire)


func test_wires_end_at_the_height_of_both_poles_arms() -> void:
	var fences := _made(_town(ZONE.VILLAGE), [_street(4)])
	var hill := func(p: Vector2) -> float: return p.x * 0.03
	var span: TownSupply.Span = fences.spans_in(WHOLE)[3]
	for wire in _rules.wire_across_m.size():
		var points := TownWireMesh.points_of(span, wire, _rules, 1.0, hill)
		var last := points[points.size() - 1]
		assert_true(absf(points[0].y - span.a.x * 0.03 - _rules.wire_height_m) < 0.001)
		assert_true(absf(last.y - span.b.x * 0.03 - _rules.wire_height_m) < 0.001)
		var off := Vector2(last.x, last.z).distance_to(span.b)
		assert_true(absf(off - absf(_rules.wire_across_m[wire])) < 0.001, "%.3f" % off)


func test_poles_keep_3_m_from_lamps_trees_and_shelters() -> void:
	var fences := _made(_town(ZONE.LARGE_VILLAGE), [_street(3), _across(4, 700)])
	var trees := PackedVector2Array()
	for n in 90:
		for side: float in [-1.0, 1.0]:
			trees.append(Vector2(20 + n * 16.0, Z + side * 6.5))
	fences.town.avoid(trees, PackedVector2Array())
	var poles := fences.poles_in(WHOLE)
	assert_true(poles.size() > 20, "%d" % poles.size())
	var others := 0
	for pole in poles:
		var p: Vector2 = pole["position"]
		for tree in trees:
			assert_true(p.distance_to(tree) >= 3.0, "tree %s" % p)
		for item in fences.furniture_near(p, 12.0):
			others += 1
			assert_true(TownFurniture.distance_to(item, p) >= 2.99, "item %s" % item)
	assert_true(others > 5, "%d" % others)


func test_two_poles_side_by_side_carry_no_wire() -> void:
	var fences := _made(_town(ZONE.VILLAGE), [_street(4)])
	var supply := TownSupply.new(fences)
	var pole := func(x: float) -> Dictionary:
		return {"position": Vector2(x, 200), "dir": Vector2.RIGHT}
	assert_eq(supply.span(pole.call(100.0), pole.call(102.0)), null)
	assert_true(supply.span(pole.call(100.0), pole.call(110.0)) != null)


func test_the_share_of_wooden_lines_follows_the_table() -> void:
	var runs := []
	for n in 200:
		var at := Vector2(12.0 + (n % 20) * 78.0, 10.0 + n / 20 * 48.0)
		runs.append({"class": 4, "points": PackedVector2Array([at, at + Vector2(0, 41)])})
	_rules.pole_every_m = 18.0
	var fences := _made(_town(ZONE.VILLAGE), runs)
	var wood := 0
	var lines := 0
	for n in fences.index.streets.size():
		for line: TownSupply.PowerLine in fences.power_lines(n):
			lines += 1
			wood += int(line.item == SUPPLY.POLE_WOOD)
	assert_eq(lines, 200)
	assert_true(absf(wood / 200.0 - _rules.wood_share) <= 0.1, "%d of 200" % wood)


func test_the_inner_wires_are_marked_with_the_room_to_their_neighbours() -> void:
	assert_eq(_rules.wire_across_m, PackedFloat32Array([-0.9, -0.45, 0.45, 0.9]))
	for wire in 4:
		var apart := TownWireMesh.apart_of(wire, _rules)
		assert_true(absf(apart - (0.45 if wire in [1, 2] else 0.0)) < 0.001, "%.2f" % apart)


## Poles and pipes over a map with every obstacle beside their streets.
func test_poles_and_pipes_stand_on_no_house_water_railway_sidewalk_or_road() -> void:
	_rules.pipe_share = 1.0
	_rules.pipe_min_m = 20.0
	var town := _town(ZONE.OUTSKIRTS).fill(Rect2(0, 0, 200, 512), ZONE.BLOCK_ESTATE)
	var houses: Array = []
	for n in 24:
		houses.append(Rect2(205 + n * 30.0, Z + (6.0 if n % 2 == 0 else -14.0), 7, 8))
	var block := func(paving: TownPaving) -> void:
		paving.water = func(p: Vector2) -> bool: return p.x > 420.0 and p.x < 440.0
		paving.add_rail(PackedVector2Array([Vector2(330, 0), Vector2(345, 500)]), 3.0)
	var fences := _made(town, [_street(3), _across(4, 470)], houses, {}, block)
	var points: Array = []
	for pole in fences.poles_in(WHOLE):
		points.append([pole["position"], _rules.pole_radius_m])
	assert_true(points.size() > 10, "%d poles" % points.size())
	var half := _rules.pipe_spread_m + _rules.pipe_diameter_m * 0.5
	var pipes := fences.pipes(0)
	assert_true(pipes.size() > 0, "no pipe")
	for pipe: TownSupply.Pipe in pipes:
		var packed := ScatterPolyline.packed(pipe.points)
		var chamber := _rules.pipe_chamber_m.x
		for k in pipe.parts.size():
			var part: Vector2 = pipe.parts[k]
			var from := part.x - (chamber if k == 0 else 0.0)
			var to := part.y + (chamber if k == pipe.parts.size() - 1 else 0.0)
			for n in ceili((to - from) * 4.0) + 1:
				var at := ScatterPolyline.point_at(packed, minf(from + n * 0.25, to))
				points.append([Vector2(at.x, at.y), half])
	var drawn := fences.town.paving
	for pair: Array in points:
		var p: Vector2 = pair[0]
		var wide: float = pair[1]
		for house: Rect2 in houses:
			var near := p.clamp(house.position, house.end)
			assert_true(near.distance_to(p) >= wide, "house at %s" % p)
		assert_false(p.x > 420.0 and p.x < 440.0, "water %s" % p)
		var rail := Geometry2D.get_closest_point_to_segment(p, Vector2(330, 0), Vector2(345, 500))
		assert_true(rail.distance_to(p) >= 3.0 + wide, "railway %s" % p)
		var edge := fences.edge(0, clampf(p.x - 10.0, 0.0, 1500.0), 1 if p.y > Z else 0)
		assert_true(absf(p.y - Z) >= edge.x + wide, "sidewalk %s" % p)
		assert_true(absf(p.x - 470.0) >= drawn.half_width(1) + wide, "road %s" % p)


# --- transformers and pipes ---


func test_stations_keep_150_m_apart_in_any_order() -> void:
	var runs := [_street(4, 1500.0, 100.0), _street(4, 1500.0, 290.0), _street(4, 1500.0, 310.0)]
	for n in 8:
		runs.append(_across(4, 100.0 + n * 190.0))
	var places := func(cells: Array) -> Array:
		var fences := _made(_town(ZONE.VILLAGE), runs)
		var out := []
		for cell: Vector2i in cells:
			var station := fences.transformer(cell)
			if not station.is_empty():
				out.append(station["position"])
		out.sort()
		return out
	var cells := TownFenceIndex._cells(Rect2(0, 0, 1599, 511), _rules.transformer_cell_m)
	var found: Array = places.call(cells)
	cells.reverse()
	assert_eq(found, places.call(cells))
	assert_true(found.size() >= 6, "%d" % found.size())
	for a in found.size():
		for b in a:
			var apart: float = found[a].distance_to(found[b])
			assert_true(apart >= _rules.transformer_between_m, "%.0f m" % apart)


func test_no_station_stands_in_an_allotment_garden() -> void:
	var gardens := Rect2(0, 200, 1590, 300)
	var without := _made(_town(ZONE.VILLAGE), [_street(4)]).transformers_in(gardens)
	assert_true(without.size() > 3)
	var town := _area_town(ZONE.VILLAGE, "landuse=allotments", gardens)
	assert_eq(_made(town, [_street(4)]).transformers_in(gardens.grow(-0.1)).size(), 0)


func test_both_ends_of_a_pipe_go_down_into_a_chamber() -> void:
	_rules.pipe_share = 1.0
	var town := _town(ZONE.OUTSKIRTS).fill(Rect2(0, 0, 200, 512), ZONE.BLOCK_ESTATE)
	var fences := _made(town, [_street(4)])
	var ends := fences.supply_stretches(WHOLE).filter(
		func(slice: Dictionary) -> bool: return slice["param"] == SUPPLY.PIPE_END
	)
	assert_eq(ends.size(), fences.pipes(0).size() * 2)
	var deepest := INF
	var arrays := TownFenceMeshes.supply(_rules).surface_get_arrays(0)
	for k: int in arrays[Mesh.ARRAY_VERTEX].size():
		if int(arrays[Mesh.ARRAY_TEX_UV][k].x) == SUPPLY.PIPE_END:
			var v: Vector3 = arrays[Mesh.ARRAY_VERTEX][k]
			deepest = minf(deepest, v.y)
			assert_true(v.x <= _rules.pipe_chamber_m.x + 0.001, "beyond the chamber %s" % v)
	assert_true(deepest < 0.0)


func test_one_transformer_per_cell_and_none_near_one_of_the_data() -> void:
	var item: int = SUPPLY.TOWER
	for zone: int in [ZONE.VILLAGE, ZONE.BLOCK_ESTATE]:
		var found := _made(_town(zone), [_street(4)]).transformers_in(WHOLE)
		assert_true(found.size() >= 4, "%d" % found.size())
		var cells := {}
		for station in found:
			assert_eq(station["item"], item)
			cells[Vector2i((station["position"] / _rules.transformer_cell_m).floor())] = true
		assert_eq(cells.size(), found.size())
		item = SUPPLY.KIOSK
	var tower := [Rect2(500, 300, 5, 5)]
	var types := {0: "transformer_tower"}
	for station in _made(_town(ZONE.VILLAGE), [_street(4)], tower, types).transformers_in(WHOLE):
		assert_true(station["position"].distance_to(Vector2(502.5, 302.5)) >= 300.0)


func test_pipes_run_beside_works_streets_near_an_estate_with_portals_over_side_roads() -> void:
	_rules.pipe_share = 1.0
	var town := _town(ZONE.OUTSKIRTS).fill(Rect2(0, 0, 200, 512), ZONE.BLOCK_ESTATE)
	var fences := _made(town, [_street(4), _across(4, 380)])
	var pipes := fences.pipes(0)
	assert_true(pipes.size() > 0)
	var portals := 0
	var space := TownFenceSpace.new(fences)
	for pipe: TownSupply.Pipe in pipes:
		portals += pipe.portals.size()
		var packed := ScatterPolyline.packed(pipe.points)
		for part in pipe.parts:
			for k in ceili(part.y - part.x) + 1:
				var at := ScatterPolyline.point_at(packed, minf(part.x + k, part.y))
				var p := Vector2(at.x, at.y)
				assert_true(space.road_room(p) > 0.6, "road at %s" % p)
				var edge := fences.edge(0, p.x - 10.0, 1 if p.y > Z else 0).x
				assert_true(absf(absf(p.y - Z) - edge - _rules.pipe_off_m) < 0.6, "%s" % p)
				assert_true(p.x < 200.0 + 320.0, "too far from the estate %s" % p)
	assert_true(portals >= 1, "%d" % portals)
	_rules.pipe_share = 0.0
	assert_eq(_made(town, [_street(4)]).pipes(0).size(), 0)


func test_the_share_of_streets_with_pipes_follows_the_table() -> void:
	var town := _town(ZONE.OUTSKIRTS).fill(Rect2(0, 0, 200, 512), ZONE.BLOCK_ESTATE)
	var runs := []
	for n in 20:
		for k in 10:
			var at := Vector2(204.0 + k * 28.0 + n * 0.5, 6.0 + n * 25.0)
			runs.append({"class": 4, "points": PackedVector2Array([at, at + Vector2(26, 0)])})
	_rules.pipe_min_m = 8.0
	var shares := {}
	for share: float in [1.0, TownFenceRules.shipped().pipe_share]:
		_rules.pipe_share = share
		var fences := _made(town, runs)
		var count := 0
		for street in fences.index.streets.size():
			count += fences.pipes(street).size()
		shares[share] = count
	var all: int = shares[1.0]
	var some: int = shares[TownFenceRules.shipped().pipe_share]
	assert_true(all >= 150, "%d" % all)
	assert_true(absf(some / float(all) - 0.15) <= 0.1, "%d of %d" % [some, all])


# --- chunks ---


## Items of `slices`: [kind and param, position].
func _placed(slices: Array[Dictionary]) -> Array:
	var out: Array = []
	for slice in slices:
		for k in int(slice["count"]):
			var at := TownFenceItems.point(slice["verts"], TownFenceItems.item_s(slice, k))
			out.append([int(slice["kind"]) * 100 + int(slice["param"]), Vector2(at.x, at.y)])
	return out


## How many of `items` have none of the same kind in `others` at their place.
func _strangers(items: Array, others: Array) -> int:
	var known := {}
	for other: Array in others:
		var cell := Vector2i((other[1] as Vector2).round())
		for x in range(-1, 2):
			for y in range(-1, 2):
				var key := [other[0], cell + Vector2i(x, y)]
				if not known.has(key):
					known[key] = []
				(known[key] as Array).append(other[1])
	var out := 0
	for item: Array in items:
		var near: Array = known.get([item[0], Vector2i((item[1] as Vector2).round())], [])
		if not near.any(func(p: Vector2) -> bool: return p.distance_to(item[1]) < 0.03):
			out += 1
	return out


func test_chunks_neither_double_nor_lose_nor_move_anything_in_any_order() -> void:
	_rules.pipe_share = 1.0
	var town := _town(ZONE.LARGE_VILLAGE).fill(Rect2(1100, 0, 200, 512), ZONE.BLOCK_ESTATE)
	town.fill(Rect2(1300, 0, 300, 512), ZONE.OUTSKIRTS)
	town.add_area(1, _kind_of("landuse=industrial"), _ring(Rect2(480, 300, 160, 130)))
	town.add_area(2, _kind_of("landuse=allotments"), _ring(Rect2(640, 300, 160, 130)))
	var houses := _houses([180, 205, 230, 255, 280, 305, 900, 930])
	houses.append(Rect2(950, 380, 40, 20))
	var runs := [_street(), _across(4, 700), _across(4, 1400)]
	var types := {8: "school"}
	var whole := _made(town, runs, houses, types)
	var expected := _placed(whole.stretches(WHOLE))
	assert_true(expected.size() > 200, "%d" % expected.size())
	for size: float in [200.0, 97.0]:
		var fences := _made(town, runs, houses, types)
		var slices: Array[Dictionary] = []
		var spans := 0
		# (from the far end)
		for x in range(ceili(1700 / size), -2, -1):
			for y in range(ceili(620 / size), -2, -1):
				var rect := Rect2(Vector2(x, y) * size, Vector2.ONE * size)
				slices.append_array(fences.stretches(rect))
				spans += fences.spans_in(rect).size()
		var found := _placed(slices)
		assert_eq(found.size(), expected.size(), "chunks of %.0f" % size)
		assert_eq(_strangers(found, expected) + _strangers(expected, found), 0)
		assert_eq(spans, whole.spans_in(WHOLE).size())


# --- drawing ---


func test_panels_of_a_stretch_meet_and_stand_on_the_ground() -> void:
	var points := PackedVector2Array([Vector2.ZERO, Vector2(20, 0), Vector2(39, 5), Vector2(60, 5)])
	var line := TownFences.Line.new(points, 0, KIND.BORDER)
	var fences := _made(_town(ZONE.WASTELAND), [])
	var slices: Array[Dictionary] = []
	fences._add_line(slices, line, WHOLE)
	assert_eq(slices.size(), 1)
	var hill := func(p: Vector2) -> float: return p.x * 0.1
	var style := _rules.styles[0]
	for k in int(slices[0]["count"]) - 1:
		var end := TownFenceItems.panel_vertex(
			slices[0], k, style, TownFenceItems.Part.PANEL, Vector3(0.5, 1, 0), hill
		)
		var next := TownFenceItems.panel_vertex(
			slices[0], k + 1, style, TownFenceItems.Part.PANEL, Vector3(-0.5, 1, 0), hill
		)
		assert_true(end.distance_to(next) < 0.01, "gap of %.3f" % end.distance_to(next))
		assert_true(absf(end.y - end.x * 0.1 - style.height_m) < 0.01)


func test_every_instance_finds_its_stretch_in_the_table() -> void:
	var fences := _made(_town(ZONE.VILLAGE), [_street()], _houses([100, 125, 150, 300]))
	var slices := fences.stretches(WHOLE)
	var plain := RoadFurnitureRules.load_default()
	for group: int in TownFenceField.GROUPS:
		var packed := RoadFurnitureTexture.pack(slices, group, plain, 1.0, Callable())
		var before: PackedFloat32Array = (packed["data"] as PackedFloat32Array).duplicate()
		var made := TownFenceItems.with_table(packed)
		if packed["slices"] == 0:
			continue
		var data: PackedFloat32Array = made["data"]
		assert_true(data.slice(0, before.size()) == before, "the pack is kept")
		assert_eq(data.size(), int(made["height"]) * 1024)
		for id in int(made["instances"]):
			var head := int(data[int(made["table"]) * 4 + id]) * 16
			var first := int(data[head + 2])
			assert_true(id >= first and id < first + int(data[head + 3]), "instance %d" % id)


func test_the_shaders_use_the_numbers_of_the_code() -> void:
	var fence := FileAccess.get_file_as_string("res://assets/shaders/town_fence.gdshaderinc")
	assert_true(fence.contains("const float FOOT_M = %s;" % TownFenceItems.FOOT_M))
	assert_true(fence.contains("const float CAP_OVER_M = %s;" % TownFenceItems.CAP_OVER_M))
	assert_true(fence.contains("const int MAX_STYLES = %d;" % TownFenceField.MAX_STYLES))
	assert_true(_rules.styles.size() <= TownFenceField.MAX_STYLES)
	var supply := FileAccess.get_file_as_string("res://assets/shaders/town_supply.gdshader")
	assert_true(supply.contains("FIRST_UPRIGHT = %d;" % SUPPLY.POLE_CONCRETE))
	assert_true(supply.contains("FIRST_STATION = %d;" % SUPPLY.KIOSK))
	var line := FileAccess.get_file_as_string("res://assets/shaders/town_line.gdshaderinc")
	assert_true(line.contains("TOWN_WIDTH = %d;" % RoadFurnitureTexture.WIDTH))
	assert_true(line.contains("TOWN_HEADER_TEXELS = %d;" % RoadFurnitureTexture.HEADER_TEXELS))


func test_low_draws_walls_concrete_panels_and_poles_only() -> void:
	assert_false(GraphicsQuality.features(GraphicsQuality.Level.LOW)["town_fences_small"])
	assert_true(GraphicsQuality.features(GraphicsQuality.Level.HIGH)["town_fences_small"])
	var field := TownFenceField.new()
	field.rules = _rules
	field.small_things = false
	for n in _rules.styles.size():
		var slice := {"kind": TownFences.Group.WALLS, "param": n}
		assert_eq(field.drawn(slice), n in [0, 3, 4, 8], _rules.styles[n].name)
	for thing: int in SUPPLY.values():
		var slice := {"kind": TownFences.Group.SUPPLY, "param": thing}
		assert_eq(field.drawn(slice), thing in [SUPPLY.POLE_CONCRETE, SUPPLY.POLE_WOOD])
	field.free()


func test_the_far_layer_plans_poles_and_no_fence() -> void:
	var field := TownFenceField.new()
	field.fences = _made(_town(ZONE.VILLAGE), [_street()], _houses([100, 125, 150]))
	field.setup(Rect2(0, 0, 20, 8), func(_x: float, _z: float) -> float: return 0.0, _rules, true)
	var layers := field.chunk_layers()
	assert_eq(layers[0].reach_m, _rules.wall_range_m)
	var built := layers[1].reach_m * ChunkRings.load_default().build_factor
	assert_true(built >= maxf(_rules.pole_range_m, _rules.supply_range_m), "all that is drawn")
	var lamps := RoadFurnitureRules.load_default().visibility_m
	assert_true(layers[1].reach_m <= Array(lamps).max(), "their plans are read, not made again")
	var side := TownFenceField.CHUNK_UNITS * MapScale.metres_per_unit
	var chunk := Vector2i((Vector2(130, Z) / side).floor())
	var far: Dictionary = field.plan_supply(chunk)
	assert_eq((far["packs"] as Dictionary).keys(), [TownFenceField.SUPPLY])
	for key: Array in field.fences._cache:
		assert_false(key[0] in ["row", "rows", "yards"], "%s" % [key])
	var near: Dictionary = field.plan_chunk(chunk)
	assert_eq((near["packs"] as Dictionary).keys(), [0, 1])
	assert_true(near["wires"] != null)
	field.free()


func test_there_are_no_fences_without_town_data() -> void:
	assert_eq(TownPaving.of(null, null), null)
	assert_eq(TownFences.make(null, null, null), null)
	var field := TownFenceField.new()
	assert_eq(field.plan_chunk(Vector2i.ZERO), {})
	assert_eq(field.plan_supply(Vector2i.ZERO), {})
	field.free()
	var view := Fixtures.map_view(Fixtures.plains_grid(1))
	assert_eq(view.town_fences(), null)
	view.free()
