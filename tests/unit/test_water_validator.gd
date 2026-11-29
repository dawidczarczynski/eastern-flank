# gdlint: disable=max-public-methods
extends TestCase
## WaterValidator (TASK-223a, ADR 0034 decision 5): each rule fires exactly once on a hand-made
## river that breaks only that rule, and a clean river has no violation.

## World units of 10 m at the default map scale: the tests lay out their rivers in steps of 10 m
## ("tens") so the sums stay easy without changing MapScale (other tests' caches read it).
var _u := MapScale.to_units(10.0)


func _at(x: float, z: float) -> Vector2:
	return Vector2(x * _u, z * _u)


## A ground Callable(x, z) in world units from one written in tens.
func _in_tens(ground: Callable) -> Callable:
	return func(x: float, z: float) -> float: return ground.call(x / _u, z / _u)


## A straight river along +x, one vertex per ten metres, `count` vertices,
## 10 m wide, surface 5 m falling 0.1 m per vertex (1 % gradient), bed 2 m below the surface,
## banks 1 m above it.
func _clean_sample(count := 8) -> WaterSample:
	var sample := WaterSample.new()
	var reach := WaterSample.Reach.new()
	for i in count:
		reach.points.append(_at(float(i), 0.0))
		reach.width_m.append(10.0)
		reach.level.append(5.0 - 0.1 * float(i))
	sample.reaches.append(reach)
	sample.ground = _in_tens(_ground)
	return sample


## Bed 2 m under the surface inside the 10 m water (|z| < 0.5 tens), 1 m above it outside.
func _ground(x: float, z: float) -> float:
	var level := 5.0 - 0.1 * clampf(x, 0.0, 7.0)
	return level - 2.0 if absf(z) < 0.5 else level + 1.0


func _rules(violations: Array[Dictionary]) -> Array:
	var rules := []
	for v in violations:
		rules.append(v["rule"])
	return rules


func test_clean_river_has_no_violation() -> void:
	assert_eq(WaterValidator.check(_clean_sample()), [] as Array[Dictionary])


func test_surface_rises() -> void:
	var sample := _clean_sample()
	sample.reaches[0].level[4] = sample.reaches[0].level[3] + 0.3
	var found := WaterValidator.check(sample)
	assert_eq(_rules(found).count(&"surface_rises"), 1)
	assert_eq(found[0]["position"], _at(4.0, 0.0))


func test_steep_water() -> void:
	var sample := _clean_sample()
	# 0.4 m over 10 m = 4 %, only at the last step (the rest stays 1 %).
	sample.reaches[0].level[7] = sample.reaches[0].level[6] - 0.4
	assert_eq(_rules(WaterValidator.check(sample)).count(&"steep_water"), 1)


func test_junction_step() -> void:
	var sample := _clean_sample()
	var tributary := WaterSample.Reach.new()
	for i in 4:
		tributary.points.append(_at(4.0, 4.0 - float(i) * 1.3))
		tributary.width_m.append(10.0)
		tributary.level.append(6.0 - 0.1 * float(i))
	# ends on the main river at (4, 0.1): main level there is 4.6; tributary ends 0.4 higher
	tributary.points[3] = _at(4.0, 0.0)
	tributary.level[3] = 5.0
	sample.reaches.append(tributary)
	var rules := _rules(WaterValidator.check(sample))
	assert_eq(rules.count(&"junction_step"), 1)


func test_lake_step() -> void:
	var sample := _clean_sample()
	sample.lake_at = func(p: Vector2) -> float: return 0.0 if p.x / _u > 7.5 else NAN
	# river ends at 5.0 - 0.7 = 4.3 m, the lake is at 0.0 m
	var found := WaterValidator.check(sample)
	assert_eq(_rules(found).count(&"lake_step"), 1)
	assert_eq(found[0]["position"], _at(7.0, 0.0))


func test_dry_bed() -> void:
	var sample := _clean_sample()
	var ground := _ground  # in tens
	sample.ground = _in_tens(
		func(x: float, z: float) -> float:
			return 6.0 if absf(x - 3.0) < 0.01 and absf(z) < 0.01 else ground.call(x, z)
	)
	var rules := _rules(WaterValidator.check(sample))
	assert_eq(rules.count(&"dry_bed"), 1)
	assert_eq(rules.count(&"shallow"), 0)


func test_flooded_bank() -> void:
	var sample := _clean_sample()
	var ground := _ground  # in tens
	# the bank beside vertex 5 (z = 0.6 units, just outside the water) lies under the surface
	sample.ground = _in_tens(
		func(x: float, z: float) -> float:
			return 1.0 if absf(x - 5.0) < 0.01 and z > 0.5 and z < 0.8 else ground.call(x, z)
	)
	assert_eq(_rules(WaterValidator.check(sample)).count(&"flooded_bank"), 1)


func test_shallow() -> void:
	var sample := _clean_sample()
	var ground := _ground  # in tens
	# bed only 0.2 m under the surface at vertex 2
	sample.ground = _in_tens(
		func(x: float, z: float) -> float:
			if absf(x - 2.0) < 0.01 and absf(z) < 0.01:
				return 5.0 - 0.1 * 2.0 - 0.2
			return ground.call(x, z)
	)
	var rules := _rules(WaterValidator.check(sample))
	assert_eq(rules.count(&"shallow"), 1)
	assert_eq(rules.count(&"dry_bed"), 0)


func test_narrow_river_may_be_shallow() -> void:
	var sample := _clean_sample()
	for i in sample.reaches[0].width_m.size():
		sample.reaches[0].width_m[i] = 4.0
	sample.ground = func(_x: float, _z: float) -> float: return -100.0
	var rules := _rules(WaterValidator.check(sample))
	assert_eq(rules.count(&"shallow"), 0)


func test_width_jump() -> void:
	var sample := _clean_sample(12)
	sample.reaches[0].width_m[6] = 20.0  # x2 within 10 m of its neighbours
	sample.ground = func(_x: float, _z: float) -> float: return -100.0
	var rules := _rules(WaterValidator.check(sample))
	assert_true(rules.has(&"width_jump"))
	assert_eq(rules.count(&"width_jump"), 1, "one violation per jump, not per vertex after it")


func test_width_jump_ignored_at_a_junction() -> void:
	var sample := _clean_sample(12)
	sample.reaches[0].width_m[6] = 20.0
	sample.ground = func(_x: float, _z: float) -> float: return -100.0
	var tributary := WaterSample.Reach.new()
	tributary.points = PackedVector2Array([_at(6.5, 5.0), _at(6.5, 0.0)])
	tributary.width_m = PackedFloat32Array([10.0, 10.0])
	tributary.level = PackedFloat32Array([4.35, 4.35])
	sample.reaches.append(tributary)
	assert_eq(_rules(WaterValidator.check(sample)).count(&"width_jump"), 0)


func test_bridge_short() -> void:
	var sample := _clean_sample()
	sample.bridges.append({"position": _at(3.0, 0.0), "span_m": 8.0})  # water is 10 m wide
	sample.bridges.append({"position": _at(5.0, 0.0), "span_m": 18.0})
	var found := WaterValidator.check(sample)
	assert_eq(_rules(found).count(&"bridge_short"), 1)
	assert_eq(found[0]["position"], _at(3.0, 0.0))
	assert_eq(found[0]["value"], 8.0)
	assert_eq(found[0]["limit"], 10.0)


func test_check_is_deterministic() -> void:
	var sample := _clean_sample()
	sample.reaches[0].level[4] = 9.0
	assert_eq(WaterValidator.check(sample), WaterValidator.check(sample))


func test_adapter_of_a_grid_without_rivers_is_empty_and_clean() -> void:
	var grid := HexGrid.new()
	var surface := TerrainSurface.new(grid)
	var sample := WaterSampleAdapter.build(grid, surface)
	assert_eq(sample.reaches.size(), 0)
	assert_eq(WaterValidator.check(sample), [] as Array[Dictionary])


func test_overlay_describes_a_violation() -> void:
	var text := WaterErrorOverlay.describe(
		{"rule": &"dry_bed", "position": Vector2.ZERO, "value": 2.165, "limit": 0.05}
	)
	assert_eq(text, "dry_bed  2.17 / 0.05")


func test_bank_probe_in_a_tributary_is_not_a_flooded_bank() -> void:
	var sample := _clean_sample()
	var ground := _ground  # in tens
	# the tributary's water beside vertex 4 lies under the main surface – it is water, not a bank
	sample.ground = _in_tens(
		func(x: float, z: float) -> float:
			return 1.0 if absf(x - 4.0) < 0.3 and z > 0.5 else ground.call(x, z)
	)
	var tributary := WaterSample.Reach.new()
	tributary.points = PackedVector2Array([_at(4.0, 5.0), _at(4.0, 0.0)])
	tributary.width_m = PackedFloat32Array([10.0, 10.0])
	tributary.level = PackedFloat32Array([4.6, 4.6])
	sample.reaches.append(tributary)
	var found := WaterValidator.check(sample)
	for v in found:
		if v["rule"] == &"flooded_bank":
			assert_true(
				absf((v["position"] as Vector2).x / _u - 4.0) > 0.01,
				"probe in the tributary flagged"
			)


## TASK-223d: a bank probe of a vertex at a hairpin bend that lands in the reach's own water (the
## other leg of the bend) is water, not a flooded bank.
func test_bank_probe_in_the_own_channel_at_a_hairpin_is_not_a_flooded_bank() -> void:
	var sample := WaterSample.new()
	var reach := WaterSample.Reach.new()
	var legs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(1, 0.3)])
	for p in legs:
		reach.points.append(_at(p.x, p.y))
		reach.width_m.append(10.0)
		reach.level.append(5.0)
	sample.reaches.append(reach)
	sample.ground = _in_tens(
		func(x: float, z: float) -> float:
			var q := Vector2(x, z)
			for i in legs.size() - 1:
				var t := WaterGeom.project(q, legs[i], legs[i + 1])
				if legs[i].lerp(legs[i + 1], t).distance_to(q) < 0.5:
					return 3.0
			return 6.0
	)
	assert_eq(_rules(WaterValidator.check(sample)), [])


## TASK-223d: a bank probe inside a river area polygon (an OSM riverbank wider than the reach's
## width) lies in the water, not on a flooded bank.
func test_bank_probe_in_a_river_area_is_not_a_flooded_bank() -> void:
	var sample := _clean_sample()
	var ground := _ground
	# The water reaches 2 m further on the left (z < 0) than the reach's width says.
	sample.ground = _in_tens(
		func(x: float, z: float) -> float:
			return 3.0 if z < 0.0 and z > -0.75 else ground.call(x, z)
	)
	assert_true(_rules(WaterValidator.check(sample)).has(&"flooded_bank"))
	var u := _u
	sample.in_area = func(p: Vector2) -> bool: return p.y < 0.0 and p.y > -0.75 * u
	assert_eq(_rules(WaterValidator.check(sample)), [])


## A lake whose shore is the line x = `shore_tens` (water beyond it), at `level` metres, as
## WaterSample.lake_near reads it; seen only from the river's downstream half (x >= 3 tens), so the
## start of the 70 m test river never finds it.
func _lake_beyond(shore_tens: float, level: float) -> Callable:
	return func(p: Vector2, radius_m: float) -> Dictionary:
		var d := maxf(0.0, shore_tens * 10.0 - p.x / _u * 10.0)
		return {"distance_m": d, "level": level} if d <= radius_m and p.x / _u >= 3.0 else {}


func test_orphan_end_near_a_lake_but_not_joined() -> void:
	var sample := _clean_sample()
	# river ends at x = 70 m, the lake shore is 50 m further on (within LAKE_SNAP_M)
	sample.lake_near = _lake_beyond(12.0, 4.3)
	var found := WaterValidator.check(sample)
	assert_eq(_rules(found), [&"orphan_end"])
	assert_eq(found[0]["position"], _at(7.0, 0.0))
	assert_true(absf(float(found[0]["value"]) - 50.0) < 1e-3)
	assert_true(WaterValidator.RULES.has(&"orphan_end"))


func test_orphan_end_joined_at_the_lake_level_is_clean() -> void:
	var sample := _clean_sample()
	sample.lake_near = _lake_beyond(7.0, 4.3)
	assert_eq(WaterValidator.check(sample), [] as Array[Dictionary])


func test_orphan_end_joined_but_off_the_lake_level() -> void:
	var sample := _clean_sample()
	# joined on the shore, but the river ends at 4.3 m and the lake lies at 2.0 m
	sample.lake_near = _lake_beyond(7.0, 2.0)
	var found := WaterValidator.check(sample)
	assert_eq(_rules(found).count(&"orphan_end"), 1)
	var orphan: Dictionary = found[_rules(found).find(&"orphan_end")]
	assert_true(absf(float(orphan["value"]) - 2.3) < 1e-3)
	assert_eq(orphan["limit"], WaterValidator.ORPHAN_STEP_M)


func test_orphan_end_at_the_start_of_a_reach() -> void:
	var sample := _clean_sample()
	# a lake 40 m behind the start (shore at x = -40 m), the river leaves nowhere near it
	sample.lake_near = func(p: Vector2, radius_m: float) -> Dictionary:
		var d := maxf(0.0, p.x / _u * 10.0 + 40.0)
		return {"distance_m": d, "level": 5.0} if d <= radius_m else {}
	var found := WaterValidator.check(sample)
	assert_eq(_rules(found), [&"orphan_end"])
	assert_eq(found[0]["position"], _at(0.0, 0.0))


func test_an_end_far_from_any_lake_is_no_orphan() -> void:
	var sample := _clean_sample()
	sample.lake_near = _lake_beyond(7.0 + WaterValidator.LAKE_SNAP_M / 10.0 + 1.0, 0.0)
	assert_eq(WaterValidator.check(sample), [] as Array[Dictionary])


## A 10 m wide river 40 vertices (390 m) long with a tributary ending on its first vertex (a
## confluence mouth: bank rules are skipped within mouth_skip_base_m + mouth_skip_widths x width
## of it, 40 m here). `flooded` = vertex x (tens) whose bank probe is under the surface.
func _long_river_with_mouth(flooded: float) -> WaterSample:
	var sample := WaterSample.new()
	var reach := WaterSample.Reach.new()
	for i in 40:
		reach.points.append(_at(float(i), 0.0))
		reach.width_m.append(10.0)
		reach.level.append(5.0 - 0.01 * float(i))
	sample.reaches.append(reach)
	var tributary := WaterSample.Reach.new()
	tributary.points = PackedVector2Array([_at(0.0, 6.0), _at(0.0, 0.5)])
	tributary.width_m = PackedFloat32Array([10.0, 10.0])
	tributary.level = PackedFloat32Array([5.0, 5.0])
	sample.reaches.append(tributary)
	sample.ground = _in_tens(
		func(x: float, z: float) -> float:
			var level := 5.0 - 0.01 * clampf(x, 0.0, 39.0)
			if absf(x - flooded) < 0.01 and z > 0.5 and z < 0.8:
				return level - 1.0
			return level - 2.0 if absf(z) < 0.5 else level + 1.0
	)
	return sample


func _flooded_at(sample: WaterSample, x_tens: float) -> int:
	var n := 0
	for v in WaterValidator.check(sample):
		if v["rule"] == &"flooded_bank" and absf((v["position"] as Vector2).x / _u - x_tens) < 0.1:
			n += 1
	return n


func test_a_flooded_bank_far_from_a_mouth_is_still_reported() -> void:
	assert_eq(_flooded_at(_long_river_with_mouth(20.0), 20.0), 1)


func test_a_flooded_bank_inside_the_flare_of_a_mouth_is_skipped() -> void:
	assert_eq(_flooded_at(_long_river_with_mouth(2.0), 2.0), 0)


func test_a_flooded_bank_just_past_the_flare_is_reported() -> void:
	assert_eq(_flooded_at(_long_river_with_mouth(6.0), 6.0), 1)
