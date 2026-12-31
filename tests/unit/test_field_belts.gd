extends TestCase
## The green between the fields of the operational map's battles (TASK-350): FieldBelts cuts the
## borders of the fill fields into stretches of different covers, TreeLines plants them.

const LINE_M := 600.0

static var _settings: RealParcelLook


func before_all() -> void:
	_settings = RealParcelLook.load_open_land()


func after_all() -> void:
	_settings = null


func _line(at: float = 0.0) -> PackedVector2Array:
	return PackedVector2Array([Vector2(0.0, at), Vector2(LINE_M, at)])


func test_the_stretches_cover_the_line_without_a_gap() -> void:
	for key in 40:
		var parts := FieldBelts.split(
			_line(), key, _settings.hedge_covers, _settings.cover_length_m
		)
		var at := 0.0
		for part: Array in parts:
			var line: PackedVector2Array = part[0]
			assert_true(absf(line[0].x - at) < 0.01, "starts where the last one ends")
			at = line[line.size() - 1].x
			assert_true(at - line[0].x >= FieldBelts.SHORTEST_M - 0.01, "not a crumb")
		assert_true(absf(at - LINE_M) < 0.01, "to the end")


func test_a_border_changes_its_cover_along_the_way() -> void:
	for key in 40:
		var parts := FieldBelts.split(
			_line(), key, _settings.hedge_covers, _settings.cover_length_m
		)
		assert_true(parts.size() >= 3, "600 m hold several stretches")
		for i in range(1, parts.size()):
			assert_true(parts[i][1] != parts[i - 1][1], "two neighbours differ")


func test_the_shares_give_every_cover() -> void:
	assert_eq(_settings.hedge_covers.size(), FieldBelts.COVER_COUNT)
	assert_eq(_settings.balk_covers.size(), FieldBelts.COVER_COUNT)
	var length := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0])
	for key in 300:
		for part: Array in FieldBelts.split(
			_line(), key, _settings.hedge_covers, _settings.cover_length_m
		):
			var line: PackedVector2Array = part[0]
			length[part[1]] += (line[line.size() - 1].x - line[0].x) / (300.0 * LINE_M)
	for cover in FieldBelts.COVER_COUNT:
		var share := _settings.hedge_covers[cover]
		assert_true(share > 0.0, "cover %d is used" % cover)
		assert_true(
			length[cover] > 0.6 * share and length[cover] < 1.6 * share,
			"cover %d: %.2f of %.2f" % [cover, length[cover], share]
		)
	assert_true(length[FieldBelts.Cover.MIXED] < 0.45, "no cover rules the land")


func test_old_trees_and_grass_have_no_bushes() -> void:
	var belts := FieldBelts.new()
	for key in 60:
		belts.add(_line(key * 50.0), key, _settings.hedge_covers, _settings.cover_length_m)
	assert_eq(belts.trees.size(), belts.tree_kinds.size())
	var bushy := {}
	for line in belts.bushes:
		bushy[line[0]] = true
	for i in belts.trees.size():
		assert_eq(
			bushy.has(belts.trees[i][0]),
			belts.tree_kinds[i] != TreeLines.Kind.OLD_TREES,
			"kind %d" % belts.tree_kinds[i]
		)
		assert_eq(bushy.has(belts.trees[i][0]), TreeLines.has_bushes(belts.tree_kinds[i]))


func test_old_trees_stand_apart_with_wide_crowns() -> void:
	var lines := TreeLines.new(7, func(_x: float, _z: float) -> float: return 1.0)
	var old := TreeLines.Kind.OLD_TREES
	assert_true(lines.spacing[old] >= 2.0 * lines.spacing[TreeLines.Kind.HEDGE])
	assert_true(lines.crown[old] > 1.5)
	assert_eq(lines.crown[TreeLines.Kind.STREET], 1.0, "the towns keep their trees")
	lines.add_runs([_line()] as Array[PackedVector2Array], old)
	var least := INF
	var most := 0.0
	var trees := lines.piece_trees(0)
	assert_true(trees.size() > 30)
	for i in range(1, trees.size()):
		var a: Vector3 = trees[i - 1]["position"]
		var b: Vector3 = trees[i]["position"]
		least = minf(least, a.distance_to(b) * MapScale.metres_per_unit)
		most = maxf(most, a.distance_to(b) * MapScale.metres_per_unit)
	assert_true(most > 2.0 * least, "uneven gaps: %.1f to %.1f m" % [least, most])


func test_only_the_open_land_has_belts() -> void:
	assert_true(RealParcelLook.load_default().hedge_covers.is_empty())
	assert_eq(RealParcelLook.load_default().split_balk_share, 0.0)
