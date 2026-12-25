extends TestCase
## TASK-314 on the real roads of the contact battle (6717 runs of Suwalki and its villages): no step
## of the drawn width, no carriageway that grew into a building.

const REGION := Rect2i(660, 678, 40, 30)
## Full width, metres, that two neighbouring cross sections may differ by (RoadStyles.taper_step_m).
const STEP_M := 0.15 + 0.001
const SERVICE_CLASS := 5

static var _grid: HexGrid
static var _houses: BuildingFootprints


func before_all() -> void:
	MapScale.apply_map_id(&"suwalki_tactical")
	var layer := TacticalLayer.find(&"suwalki_tactical")
	var margin := Scenario.WATER_MARGIN_M
	_grid = HexGrid.new()
	_grid.set_roads(RegionRoads.cut(layer, REGION, margin))
	_grid.set_buildings(RegionBuildings.cut(layer, REGION, margin))
	_houses = BuildingFootprints.new(_grid.buildings())


func after_all() -> void:
	_grid = null
	_houses = null
	MapScale.reset()
	VisualScale.reset()


func test_no_run_changes_its_width_in_a_step() -> void:
	var widths := RoadDrawnWidths.of(_grid)
	var tapered := 0
	var wrong := PackedStringArray()
	for run in _grid.roads().run_count():
		var list := widths.stations(run)
		tapered += 0 if list.is_empty() else 1
		for k in range(1, list.size()):
			if absf(list[k].y - list[k - 1].y) * 2.0 > STEP_M or list[k].x < list[k - 1].x:
				wrong.append("run %d at %s after %s" % [run, list[k], list[k - 1]])
	assert_true(tapered > 200, "%d runs with a taper" % tapered)
	assert_eq(wrong.size(), 0, ", ".join(wrong.slice(0, 5)))


func test_roads_that_carry_each_other_on_meet_with_one_width() -> void:
	var roads := _grid.roads()
	var widths := RoadDrawnWidths.of(_grid)
	var courses := RoadRibbons.courses(_grid)
	# The nodes and through roads are found here from the drawn courses, not asked from the widths.
	var tangents: Dictionary = RoadRibbons.junctions(_grid)["tangents"]
	var visits := {}
	var ends := {}
	for run in courses.size():
		if courses[run].size() < 2 or roads.run_has_flag(run, RoadGeometry.FLAG_TUNNEL):
			continue
		for p in courses[run]:
			var key := RoadCurves.key(p)
			visits[key] = int(visits.get(key, 0)) + 1
		var last := courses[run].size() - 1
		for k: int in [0, last]:
			var node := RoadCurves.key(courses[run][k])
			(ends.get_or_add(node, []) as Array).append(Vector2i(run, k))
	var pairs := 0
	var wrong := PackedStringArray()
	for node: Vector2i in ends:
		var here: Array = ends[node]
		if visits[node] > 2:  # at a junction only the through road's ends
			here = here.filter(func(end: Vector2i) -> bool: return tangents.has(end))
		if here.size() != 2 or here[0].x == here[1].x:
			continue
		if (roads.run_classes[here[0].x] == 6) != (roads.run_classes[here[1].x] == 6):
			continue  # a road that goes on as a foot way
		pairs += 1
		var half := PackedFloat32Array()
		for end: Vector2i in here:
			half.append(widths.half_at(end.x, INF if end.y > 0 else 0.0))
		if absf(half[0] - half[1]) * 2.0 > STEP_M:
			wrong.append("%s: %s %s" % [Vector2(node) / 10.0, here, half])
	assert_true(pairs > 900, "%d pairs" % pairs)
	assert_eq(wrong.size(), 0, ", ".join(wrong.slice(0, 5)))


func test_no_carriageway_grows_into_a_building() -> void:
	var roads := _grid.roads()
	var widths := RoadDrawnWidths.of(_grid)
	var wider := 0
	var wrong := PackedStringArray()
	for run in roads.run_count():
		var data := roads.run_width_m(run, RoadRibbons.styles()) * 0.5
		if widths.half(run) <= data + 0.01 or roads.run_classes[run] > SERVICE_CLASS:
			continue
		wider += 1
		var made := widths.sections(run)
		var points: PackedVector2Array = made[0]
		var along: PackedFloat32Array = made[1]
		for k in points.size() - 1:
			var middle := points[k].lerp(points[k + 1], 0.5)
			var normal := (points[k + 1] - points[k]).normalized().orthogonal()
			var half := widths.half_at(run, (along[k] + along[k + 1]) * 0.5)
			for side: float in [-1.0, 1.0]:
				# Between the edge of the data and the drawn one.
				for step in range(1, 5):
					var out := lerpf(data, half, step / 4.0)
					if half > data and _houses.contains(middle + normal * out * side, 0.0):
						if not _houses.contains(middle + normal * data * side, 0.0):
							wrong.append("run %d at %s, %.2f m" % [run, middle, out])
	assert_true(_houses.count() > 5000 and wider > 200, "%d houses, %d" % [_houses.count(), wider])
	assert_eq(wrong.size(), 0, ", ".join(wrong.slice(0, 5)))


func test_an_outline_has_few_points_along_a_taper() -> void:
	var widths := RoadDrawnWidths.of(_grid)
	var fine := 0
	var coarse := 0
	var off := 0.0
	for run in _grid.roads().run_count():
		if not widths.is_tapered(run):
			continue
		fine += widths.stations(run).size()
		var line := widths.outline(run)
		var points: PackedVector2Array = line[0]
		coarse += points.size() - RoadRibbons.courses(_grid)[run].size()
		var places := PackedVector2Array()
		var at := 0.0
		for k in points.size():
			at += points[k - 1].distance_to(points[k]) if k > 0 else 0.0
			places.append(Vector2(at, line[1][k]))
		for station in widths.stations(run):
			off = maxf(off, absf(RoadDrawnWidths.at_stations(places, station.x) - station.y))
	assert_true(coarse * 2 < fine, "%d of %d points" % [coarse, fine])
	assert_true(off <= 2.0 * RoadDrawnWidths.OUTLINE_STEP_M, "%.3f m off the drawn edge" % off)
