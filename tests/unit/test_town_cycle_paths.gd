extends TestCase
## The bicycles painted on the cycle paths (TASK-314): TownCyclePaths and what the ribbon carries.

const Paving := preload("res://tests/unit/test_town_paving.gd")
const ZONE := TownGroundRules.Zone


func after_each() -> void:
	Paving._alive.clear()
	MapScale.reset()
	VisualScale.reset()


## A cycle path along z = 128 from x = 10, cut at `cuts`; every second way runs backwards.
static func path(cuts: Array) -> Array:
	var runs: Array = []
	for k in range(1, cuts.size()):
		var points := PackedVector2Array([Vector2(cuts[k - 1], 128), Vector2(cuts[k], 128)])
		if k % 2 == 0:
			points.reverse()
		runs.append({"class": 6, "id": 70 + k, "points": points})
	return runs


static func paved(runs: Array) -> Array:
	var town := Paving.Town.new().fill(Rect2(0, 0, 256, 256), ZONE.DETACHED_HOUSES)
	for run: Dictionary in runs:
		if run.get("id", 0) > 70:
			town.cycles[run["id"]] = true
	return Paving.paved(town, runs)


## x of every painted bicycle in the plans of the cells of `size` units, ascending.
static func painted(index: RoadRibbonChunks, size: float) -> PackedFloat32Array:
	var found := {}
	var cells := ceili(450.0 / MapScale.metres_per_unit / size)
	for x in cells:
		for y in cells:
			var plan := index.plan(Vector2.ZERO, size, Vector2i(x, y))
			var custom0: PackedFloat32Array = plan["custom0"]
			var points: PackedVector2Array = plan["points"]
			var uv: PackedVector2Array = plan["uv"]
			var list: PackedInt32Array = plan["indices"]
			for t in range(0, list.size(), 3):
				var a := list[t]
				var b := list[t + 1]
				var da := custom0[4 * a + 2]
				var db := custom0[4 * b + 2]
				if maxf(absf(da), absf(db)) > 20.0 or absf(uv[a].x - uv[b].x) < 0.01:
					continue
				var xa := points[a].x * MapScale.metres_per_unit
				var xb := points[b].x * MapScale.metres_per_unit
				if signf(da) != signf(db) and da != db:
					found[roundi(lerpf(xa, xb, da / (da - db)))] = true
	var out := PackedFloat32Array()
	for x: int in found:
		out.append(x)
	out.sort()
	return out


func test_the_bicycles_lie_every_40_m_whatever_the_ways_and_chunks() -> void:
	var wanted := PackedFloat32Array([30, 70, 110, 150, 190, 230, 270, 310, 350, 390])
	for cuts: Array in [[10, 410], [10, 77, 150, 163, 410]]:
		var index: RoadRibbonChunks = paved(path(cuts))[1]
		for size: float in [1.0, 2.0]:
			assert_eq(painted(index, size), wanted, "cut at %s, cells of %s" % [cuts, size])


func test_all_bicycles_of_a_path_face_one_way() -> void:
	# Every second way is drawn against the path; one joint lies in the middle of a bicycle.
	var index: RoadRibbonChunks = paved(path([10, 77, 150, 163, 410]))[1]
	var plan := index.plan(Vector2.ZERO, 4.0, Vector2i(0, 0))
	var custom0: PackedFloat32Array = plan["custom0"]
	var points: PackedVector2Array = plan["points"]
	var uv: PackedVector2Array = plan["uv"]
	var list: PackedInt32Array = plan["indices"]
	var seen := {}
	for t in range(0, list.size(), 3):
		for e in 3:
			var a := list[t + e]
			var b := list[t + (e + 1) % 3]
			if maxf(absf(custom0[4 * a + 2]), absf(custom0[4 * b + 2])) > 20.0:
				continue
			var step := (points[b] - points[a]) * MapScale.metres_per_unit
			if absf(step.x) > 0.01:  # forward on the painted bicycle, metres per metre east
				seen["forward %.1f" % ((custom0[4 * b + 2] - custom0[4 * a + 2]) / step.x)] = true
			elif absf(step.y) > 0.01:  # its right hand side, per metre south
				seen["right %.1f" % ((uv[b].y - uv[a].y) / step.y)] = true
	assert_eq(seen.size(), 2, "%s" % [seen.keys()])
	var east: bool = seen.has("forward 1.0") and seen.has("right 1.0")
	assert_true(east or seen.has("forward -1.0") and seen.has("right -1.0"), "%s" % [seen.keys()])


func test_no_bicycle_within_5_m_of_a_junction() -> void:
	var runs := path([10, 410])
	runs[0]["points"] = PackedVector2Array([Vector2(10, 128), Vector2(74, 128), Vector2(410, 128)])
	runs.append({"class": 4, "points": PackedVector2Array([Vector2(74, 128), Vector2(74, 240)])})
	var index: RoadRibbonChunks = paved(runs)[1]
	var at := painted(index, 2.0)
	assert_false(at.has(70.0), "%s" % at)
	assert_true(at.has(30.0) and at.has(110.0), "%s" % at)


func test_only_cycle_paths_carry_a_bicycle() -> void:
	var paving: TownPaving = paved([Paving.street(6, 900.0, 10.0, 400.0), Paving.street(4)])[0]
	assert_true(paving.look(0) == null)
	assert_true(paving.look(1).symbols.is_empty())
	assert_eq(TownPavingRules.shipped().problem(), "")


func test_the_shader_reads_the_paint_kinds_of_the_look() -> void:
	var code := FileAccess.get_file_as_string("res://assets/shaders/road.gdshader")
	var paint := TownPavingLook.Paint
	# Not on a junction patch: its CUSTOM0.z is 0 everywhere, its CUSTOM1.w 1.
	var bicycle := "paint_kind == %d && road_b.w < 0.5 && abs(road_a.z)"
	assert_true(code.contains(bicycle % paint.CYCLE_PATH))
	assert_true(code.contains("bool pavers = paint_kind == %d;" % paint.PARK_PAVERS))
	assert_true(code.contains("(paint_kind == %d ? 1.7 : 1.0)" % paint.GRAVEL))
	assert_true(code.contains("if (paint_kind == %d) {\n\t\t// The bays" % paint.BAY_LINES))
	assert_true(code.contains("if (paint_kind == %d) {\n\t\t// The kerb round" % paint.KERB_LINE))
	assert_true(code.contains("} else if (paint_kind == %d) {" % paint.ASPHALT))
