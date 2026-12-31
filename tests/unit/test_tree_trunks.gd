extends TestCase
## TASK-291: the trunks the rules know (TreeTrunks) are the trees the view draws – every tree of the
## forest fill (ForestFill) and of the scattered trees (AreaTreeRules) on the Suwalki battle map has
## one, and in the woods there are hardly any more.

static var _map: TacticalMap
static var _look: CoverLook


func before_all() -> void:
	BuildingMask.active = null
	_map = TacticalMap.from_imported(ImportedMap.find(Scenario.SUWALKI_MAP_ID))
	_look = CoverLook.make(_map.cover())


func after_all() -> void:
	_map = null
	_look = null


static func _flat(_x: float, _z: float) -> float:
	return 0.5


## The square of `half` world units around the forest tile nearest the middle of the map that has a
## road on it or beside it.
static func _wood(half: float) -> Rect2:
	var grid := _map.grid()
	var middle := Hex.from_world(Vector3(20.0, 0.0, 14.0), Hex.SIZE)
	var best := Vector2i.ZERO
	var best_d := 1 << 30
	for c in grid.coords():
		var d := Hex.distance(c, middle)
		if d < best_d and grid.get_terrain(c) == Terrain.Type.FOREST and grid.road_links(c) != 0:
			best = c
			best_d = d
	var at := Hex.to_world(best, Hex.SIZE)
	return Rect2(at.x - half, at.z - half, half * 2.0, half * 2.0)


static func _fill(area: Rect2) -> ForestFill:
	var source := LandCoverForestMaskSource.new(_look, MapScale.to_units(TreeTrunks.CLEARING_M))
	return ForestFill.new(_map, _flat, MapView.SCATTER_SEED, area, null, {}, source)


static func _keys(points: PackedVector2Array) -> Dictionary:
	var result := {}
	for p in points:
		result[Vector2i((p * 10.0).round())] = true
	return result


func _near(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= tolerance, "%s: %f, not %f" % [message, actual, expected]
	)


func test_every_tree_of_a_wood_has_a_trunk() -> void:
	var area := _wood(2.5)
	var fill := _fill(area)
	var trunks := TreeTrunks.new(_map)
	var metres := Rect2(area.position * _map.metres_per_unit, area.size * _map.metres_per_unit)
	var known := _keys(trunks.trunks_in(metres))
	var drawn := fill.plan_rect(area)
	assert_true(drawn.size() > 3000, "%d trees" % drawn.size())
	var missing := 0
	for tree in drawn:
		var at: Vector3 = tree["position"]
		if not known.has(Vector2i((Vector2(at.x, at.z) * _map.metres_per_unit * 10.0).round())):
			missing += 1
	assert_eq(missing, 0, "trees without a trunk of %d" % drawn.size())
	# Beside the fill: the ~40 scattered trees of a tile, the strips along roads and the outline.
	var more := float(known.size()) / drawn.size()
	assert_true(more < 1.15, "%.2f trunks per tree" % more)


func test_every_scattered_tree_has_a_trunk() -> void:
	var area := _wood(3.0)
	var masks := VegetationMasks.from_map(_map.grid(), area, _fill(area), _map.cover(), null)
	var rules := AreaTreeRules.new(masks, _flat, MapView.SCATTER_SEED)
	var trunks := TreeTrunks.new(_map)
	var metres := Rect2(area.position * _map.metres_per_unit, area.size * _map.metres_per_unit)
	var known := _keys(trunks.trunks_in(metres))
	var drawn := rules.plan_rect(area)
	assert_true(drawn.size() > 100, "%d trees" % drawn.size())
	var missing := 0
	for tree in drawn:
		var at: Vector3 = tree["position"]
		if not known.has(Vector2i((Vector2(at.x, at.z) * _map.metres_per_unit * 10.0).round())):
			missing += 1
	assert_eq(missing, 0, "trees without a trunk of %d" % drawn.size())


func test_the_numbers_are_those_of_the_view() -> void:
	var metres := MapScale.metres_per_unit
	_near(TreeTrunks.forest_spacing_m(metres), ForestFill.spacing_of() * metres, 0.0001)
	_near(TreeTrunks.area_spacing(), AreaTreeRules.spacing_of(), 0.000001)
	var row_width: Vector3 = LookPreset.vegetation()["tree_line_width_m"]
	_near(TreeTrunks.ROW_HALF_WIDTH_M, row_width.y / 2.0, 0.0001)


func test_the_tree_rows_of_the_data_are_known() -> void:
	var imported := ImportedMap.find(Scenario.SUWALKI_MAP_ID)
	var line := imported.tree_row_polyline(0)
	var middle := (line[0] + line[1]) * 0.5
	assert_true(_map.standing().trunks.touches(middle, 3.0, 2.0))
	assert_true(_map.standing().trunks.touches(imported.tree_point(0), 1.0, 1.0))


func test_segment_cells() -> void:
	var cells := SegmentCells.new(10.0)
	assert_true(cells.is_empty())
	assert_false(cells.near(Vector2.ZERO, 10.0))
	cells.add_line(PackedVector2Array([Vector2(-200, 0), Vector2(200, 0)]), 3.0)
	assert_true(cells.near(Vector2(130, 12.9), 10.0))
	assert_false(cells.near(Vector2(130, 13.1), 10.0))
	assert_false(cells.near(Vector2(203.5, 0), 0.0))
