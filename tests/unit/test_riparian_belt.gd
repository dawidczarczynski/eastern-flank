extends TestCase
## The riparian belt (TASK-223g, ADR 0034 decision 4): the width rules by water class and land
## cover (RiparianBelt), its zones painted into VegetationMasks along a synthetic WaterNetwork
## (nothing on the water or the bridges, none through built-up land, narrower along fields), the
## parcels erased under it, and the species mix the shrub and grass rules give each zone.

const Shrub := preload("res://tests/unit/test_shrub_rules.gd")
const SEED := 4711
const SIZE_M := 1000.0
const TEXEL_M := 4.0
## The keep-off band round the water (half a texel's diagonal).
const PAD_M := 3.0

static var _water_rules: ShrubRules
static var _water_masks: VegetationMasks


func before_all() -> void:
	MapScale.reset()
	LookPreset.apply(&"muted_summer")


func after_all() -> void:
	_water_rules = null
	_water_masks = null
	LookPreset.reset()
	VisualScale.reset()
	MapScale.reset()


func after_each() -> void:
	MapScale.reset()


# --- fixtures -----------------------------------------------------------------------------------


static func _add_reach(
	water: WaterGeometry, a: Vector2, b: Vector2, width: float, reach_class: int
) -> void:
	water.reach_ids.append(water.reach_count() + 1)
	water.reach_starts.append(0)
	var count := ceili(a.distance_to(b) / 50.0) + 1
	water.reach_sizes.append(count)
	water.reach_classes.append(reach_class)
	water.reach_flags.append(0)
	water.reach_names.append("")
	for i in count:
		water.reach_points.append(a.lerp(b, float(i) / (count - 1)))
		water.reach_widths.append(width)
		water.reach_width_sources.append(WaterGeometry.WidthSource.TAG)


static func _add_lake(water: WaterGeometry, rings: Array[PackedVector2Array]) -> void:
	water.polygon_ids.append(water.polygon_count() + 1)
	water.polygon_kinds.append(WaterGeometry.PolygonKind.STILL)
	water.polygon_levels.append(100.0)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(rings.size())
	for ring in rings:
		water.ring_sizes.append(ring.size())
		water.ring_points.append_array(ring)


static func _square(centre: Vector2, half: float) -> PackedVector2Array:
	return PackedVector2Array(
		[
			centre + Vector2(-half, -half),
			centre + Vector2(-half, half),
			centre + Vector2(half, half),
			centre + Vector2(half, -half),
		]
	)


## The map: a stream (z = 150), a river 30 m wide (z = 450, FIELD land cover south of z = 400 and
## north of z = 700 only along x > 500: see _cover), a lake with an island (centre 750, 800), a
## data bridge over the stream at x = 800 and a built-up block next to the stream at x < 250.
static func _network() -> WaterNetwork:
	var water := WaterGeometry.new()
	_add_reach(water, Vector2(0, 150), Vector2(SIZE_M, 150), 4.0, WaterGeometry.ReachClass.STREAM)
	_add_reach(water, Vector2(0, 450), Vector2(SIZE_M, 450), 30.0, WaterGeometry.ReachClass.RIVER)
	_add_lake(water, [_square(Vector2(750, 800), 120.0), _square(Vector2(750, 800), 25.0)])
	water.bridge_way_ids.append(1)
	water.bridge_kinds.append(WaterGeometry.BridgeKind.ROAD)
	water.bridge_positions.append(Vector2(800, 150))
	water.bridge_lengths.append(30.0)
	return WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)


## Open land; FIELD cover in the strip z 400..520 east of x = 500 (along the river), built-up
## land at x < 250, z 100..200 (beside the stream).
static func _cover() -> LandCover:
	var n := 100
	var cell := SIZE_M / n
	var cells := PackedByteArray()
	cells.resize(n * n)
	for j in n:
		for i in n:
			var c := Vector2((i + 0.5) * cell, (j + 0.5) * cell)
			var kind := LandCover.Kind.OPEN
			if c.x < 250.0 and c.y > 100.0 and c.y < 200.0:
				kind = LandCover.Kind.URBAN
			elif c.x > 500.0 and c.y > 350.0 and c.y < 560.0:
				kind = LandCover.Kind.FIELD
			cells[j * n + i] = kind
	return LandCover.from_cells(
		cells, n, n, Vector2.ONE * MapScale.to_units(cell) * 0.5, MapScale.to_units(cell)
	)


static func _masks() -> VegetationMasks:
	if _water_masks == null:
		var area := Rect2(0.0, 0.0, MapScale.to_units(SIZE_M), MapScale.to_units(SIZE_M))
		_water_masks = VegetationMasks.build(area, {"water": _network(), "cover": _cover()})
	return _water_masks


static func _code(masks: VegetationMasks, x_m: float, z_m: float) -> int:
	return masks.habitat_at(MapScale.to_units(x_m), MapScale.to_units(z_m))


## The distance (m) from `from_z` along `step` (+1 / -1 in z) to the far end of the belt: the
## keep-off texels of the water are skipped, the walk stops at the first texel that is no belt.
static func _belt_extent(masks: VegetationMasks, x_m: float, from_z: float, step: float) -> float:
	var farthest := 0.0
	var started := false
	for k in 80:
		var d := k * TEXEL_M * 0.5
		var code := _code(masks, x_m, from_z + step * d)
		var in_belt := (
			code >= VegetationMasks.Habitat.RIPARIAN_OUTER
			and code <= VegetationMasks.Habitat.RIPARIAN_NEAR
		)
		if in_belt:
			started = true
			farthest = d
		elif started or code != VegetationMasks.Habitat.KEEP_OFF:
			break
	return farthest


# --- the width rules ------------------------------------------------------------------------------


func test_width_by_water_class() -> void:
	var s := RiparianBelt.Kind.STREAM
	assert_eq(RiparianBelt.width_m(s, 3.0, 0.0), 5.0)
	assert_eq(RiparianBelt.width_m(s, 3.0, 1.0), 10.0)
	var l := RiparianBelt.Kind.LAKE
	assert_eq(RiparianBelt.width_m(l, 0.0, 0.0), 14.0)
	assert_eq(RiparianBelt.width_m(l, 0.0, 1.0), 30.0)
	var r := RiparianBelt.Kind.RIVER
	for w in [5.0, 12.0, 25.0, 40.0, 80.0]:
		for n in [0.0, 0.5, 1.0]:
			var width := RiparianBelt.width_m(r, w, n)
			assert_true(
				width >= 15.0 and width <= 40.0, "river %.0f m, noise %.1f: %.1f" % [w, n, width]
			)
	assert_true(
		RiparianBelt.width_m(r, 40.0, 0.5) > RiparianBelt.width_m(r, 8.0, 0.5), "wider river"
	)
	assert_eq(RiparianBelt.width_m(RiparianBelt.Kind.NONE, 3.0, 0.5), 0.0, "a ditch has no belt")
	assert_eq(RiparianBelt.kind_of_reach(WaterGeometry.ReachClass.DITCH), RiparianBelt.Kind.NONE)
	assert_eq(RiparianBelt.kind_of_reach(WaterGeometry.ReachClass.STREAM), RiparianBelt.Kind.STREAM)
	assert_eq(RiparianBelt.kind_of_reach(WaterGeometry.ReachClass.RIVER), RiparianBelt.Kind.RIVER)


func test_the_belt_is_narrower_along_fields() -> void:
	for kind: RiparianBelt.Kind in [RiparianBelt.Kind.STREAM, RiparianBelt.Kind.RIVER]:
		var open := RiparianBelt.width_m(kind, 30.0, 0.6)
		assert_true(absf(RiparianBelt.width_m(kind, 30.0, 0.6, true) - open * 0.5) < 1e-6)
	# A lake shore keeps most of its belt: the gallery of alder and willow is the point of it.
	var lake := RiparianBelt.width_m(RiparianBelt.Kind.LAKE, 0.0, 0.6)
	var on_field := RiparianBelt.width_m(RiparianBelt.Kind.LAKE, 0.0, 0.6, true)
	assert_true(absf(on_field - lake * RiparianBelt.FIELD_FACTOR_LAKE) < 1e-6)
	assert_true(on_field > lake * 0.7 and on_field < lake)


func test_a_field_ends_on_a_jittered_line_beyond_the_belt() -> void:
	assert_true(RiparianBelt.cuts_field(-0.1, 0.0), "inside the belt, whatever the noise")
	assert_false(RiparianBelt.cuts_field(0.1, 0.0), "no jitter: the belt's own edge")
	assert_true(RiparianBelt.cuts_field(1.0, 0.5), "the noise moves the line outwards")
	assert_false(RiparianBelt.cuts_field(RiparianBelt.FIELD_JITTER_M, 1.0))
	var text := FileAccess.get_file_as_string("res://assets/shaders/terrain_material.gdshaderinc")
	assert_true(text.contains("margin_m < value_noise(xz * belt_noise_freq) * belt_jitter_m"))
	assert_true(text.contains("uniform float belt_jitter_m = %s;" % RiparianBelt.FIELD_JITTER_M))


func test_the_belt_margin_is_a_smooth_distance_to_the_belt_edge() -> void:
	var masks := _masks()
	# North of the stream (z = 150) in open land: the margin grows by the distance walked.
	var previous := INF
	var first := NAN
	for k in 40:
		var z := 150.0 - 1.5 * k - 6.0
		var m := masks.margin_at(Vector2(MapScale.to_units(400.0), MapScale.to_units(z)))
		if is_nan(first):
			first = m
		assert_true(m >= first - 0.01, "grows away from the water (%f at z %f)" % [m, z])
		if previous < INF:
			assert_true(absf(m - previous) < 1.5 * 1.1, "no step: %f -> %f" % [previous, m])
		previous = m
	assert_true(first < 0.0, "inside the belt next to the water")
	assert_true(previous > 0.0, "beyond the belt's edge")
	assert_eq(
		masks.margin_at(Vector2(900.0, 950.0) / MapScale.metres_per_unit),
		VegetationMasks.MARGIN_RANGE_M
	)


func test_zones_run_from_the_water_outwards() -> void:
	assert_eq(RiparianBelt.zone_of(0.0, 10.0), RiparianBelt.Zone.NEAR)
	assert_eq(RiparianBelt.zone_of(2.9, 10.0), RiparianBelt.Zone.NEAR)
	assert_eq(RiparianBelt.zone_of(3.9, 10.0), RiparianBelt.Zone.NEAR, "at least a texel wide")
	assert_eq(RiparianBelt.zone_of(4.1, 10.0), RiparianBelt.Zone.MID)
	assert_eq(RiparianBelt.zone_of(6.9, 10.0), RiparianBelt.Zone.MID)
	assert_eq(
		RiparianBelt.zone_of(8.0, 30.0), RiparianBelt.Zone.NEAR, "the share rule on a wide belt"
	)
	assert_eq(RiparianBelt.zone_of(7.1, 10.0), RiparianBelt.Zone.OUTER)
	assert_eq(RiparianBelt.zone_of(10.0, 10.0), RiparianBelt.Zone.NONE)
	assert_eq(RiparianBelt.zone_of(-1.0, 10.0), RiparianBelt.Zone.NONE, "water is no belt")
	assert_eq(RiparianBelt.zone_of(1.0, 0.0), RiparianBelt.Zone.NONE)


# --- the habitat texture ------------------------------------------------------------------------


func test_the_stream_belt_is_5_to_10_metres_wide_and_ordered_by_zone() -> void:
	var masks := _masks()
	# Water edge at z = 152; the belt is measured from the stream's centre line (texel 4 m).
	assert_eq(_code(masks, 400.0, 150.0), VegetationMasks.Habitat.KEEP_OFF, "water")
	var extent := _belt_extent(masks, 400.0, 150.0, 1.0) - 2.0
	assert_true(
		extent >= 5.0 - TEXEL_M and extent <= 10.0 + PAD_M + TEXEL_M, "belt %.1f m" % extent
	)
	assert_eq(_code(masks, 400.0, 150.0 + 60.0), VegetationMasks.Habitat.MEADOW, "open land beyond")
	var last := VegetationMasks.Habitat.RIPARIAN_NEAR
	for k in range(1, 20):
		var code := _code(masks, 400.0, 152.0 + k * 1.0)
		if code == VegetationMasks.Habitat.KEEP_OFF:
			continue
		if code == VegetationMasks.Habitat.MEADOW:
			break
		assert_true(
			code <= last, "zones never grow back towards the land: %d after %d" % [code, last]
		)
		last = code


func test_the_river_belt_is_15_to_40_metres_wide() -> void:
	var masks := _masks()
	assert_eq(_code(masks, 300.0, 450.0), VegetationMasks.Habitat.KEEP_OFF, "water")
	var north := _belt_extent(masks, 300.0, 450.0, -1.0) - 15.0
	var south := _belt_extent(masks, 300.0, 450.0, 1.0) - 15.0
	for extent in [north, south]:
		assert_true(
			extent >= 15.0 - TEXEL_M and extent <= 40.0 + PAD_M + TEXEL_M, "belt %.1f m" % extent
		)


func test_the_belt_is_narrower_along_fields_and_absent_in_built_up_land() -> void:
	var masks := _masks()
	var open := _belt_extent(masks, 300.0, 450.0, 1.0)
	var field := _belt_extent(masks, 700.0, 450.0, 1.0)
	assert_true(field < open * 0.75, "field side %.0f m, open side %.0f m" % [field, open])
	# The built-up block beside the stream stays keep-off: no belt over it.
	assert_eq(_code(masks, 100.0, 160.0), VegetationMasks.Habitat.KEEP_OFF, "built-up land")
	assert_true(
		_code(masks, 400.0, 160.0) != VegetationMasks.Habitat.KEEP_OFF, "the same distance, open"
	)


func test_the_lake_is_keep_off_inside_the_island_is_land_and_the_shore_has_a_belt() -> void:
	var masks := _masks()
	assert_eq(_code(masks, 750.0, 700.0), VegetationMasks.Habitat.KEEP_OFF, "open water")
	assert_eq(_code(masks, 700.0, 800.0), VegetationMasks.Habitat.KEEP_OFF, "open water")
	assert_true(_code(masks, 750.0, 800.0) != VegetationMasks.Habitat.KEEP_OFF, "the island")
	var shore := _belt_extent(masks, 750.0, 680.0, -1.0)
	assert_true(
		shore >= 10.0 - TEXEL_M and shore <= 25.0 + PAD_M + TEXEL_M, "lake belt %.1f m" % shore
	)
	var island := _code(masks, 750.0, 800.0 - 25.0 + 6.0)
	assert_true(
		(
			island >= VegetationMasks.Habitat.RIPARIAN_OUTER
			and island <= VegetationMasks.Habitat.RIPARIAN_NEAR
		),
		"a belt on the island's shore (code %d)" % island
	)


func test_a_data_bridge_is_keep_off() -> void:
	var masks := _masks()
	# 12 m beside the stream: belt elsewhere, keep-off inside the bridge's radius.
	assert_eq(_code(masks, 800.0, 150.0 + 12.0), VegetationMasks.Habitat.KEEP_OFF, "bridge")
	assert_true(_code(masks, 500.0, 150.0 + 6.0) != VegetationMasks.Habitat.KEEP_OFF, "no bridge")


func test_the_texture_is_deterministic() -> void:
	var area := Rect2(0.0, 0.0, MapScale.to_units(SIZE_M), MapScale.to_units(SIZE_M))
	var again := VegetationMasks.build(area, {"water": _network(), "cover": _cover()})
	assert_eq(again.habitat_image().get_data(), _masks().habitat_image().get_data())


# --- fields stop at the belt ----------------------------------------------------------------------


## A parcel map of the whole fixture, all of it one crop, 2 m a pixel.
func _all_fields() -> ParcelMap:
	var parcels := ParcelMap.new()
	parcels.metres_per_pixel = 2.0
	parcels.origin_m = Vector2.ZERO
	var n := int(SIZE_M / 2.0)
	var bytes := PackedByteArray()
	bytes.resize(n * n * 2)
	for i in n * n:
		bytes[i * 2] = 0 if i % 97 == 0 else 1
		bytes[i * 2 + 1] = 7
	parcels.image = Image.create_from_data(n, n, false, Image.FORMAT_RG8, bytes)
	return parcels


func test_parcels_are_erased_by_the_belt_margin_at_pixel_resolution() -> void:
	var masks := _masks()
	var parcels := _all_fields()
	var n := parcels.size_px().x
	var cleared := masks.clear_parcels(parcels)
	assert_true(cleared > 1000, "%d pixels cleared" % cleared)
	# A pixel without a parcel is blanked too (both bytes; every 97th carries only the second).
	for i in range(0, n * n, 97):
		var p := Vector2i(i % n, i / n)
		var world := (Vector2(p) + Vector2(0.5, 0.5)) * 2.0 / MapScale.metres_per_unit
		var margin := masks.margin_at(world)
		if margin < -2.0 and margin > -VegetationMasks.MARGIN_RANGE_M + 0.01:
			assert_eq(parcels.image.get_pixelv(p).g8, 0, str(p))
	# TASK-303: shared between threads the same pixels go.
	var shared := _all_fields()
	assert_eq(masks.clear_parcels(shared, WorkerCrew.new("Parcel belt")), cleared)
	assert_true(shared.image.get_data() == parcels.image.get_data(), "the same image")
	var inside := 0
	var outside := 0
	for py in range(0, n, 3):
		for px in range(0, n, 3):
			var at := Vector2(px + 0.5, py + 0.5) * 2.0
			var margin := masks.margin_at(at / MapScale.metres_per_unit)
			var kind := parcels.image.get_pixel(px, py).r8
			if margin <= -VegetationMasks.MARGIN_RANGE_M + 0.01:
				continue  # the middle of a lake: no parcel there to erase (the shader cuts it)
			if margin < -2.0:
				assert_eq(kind, 0, "belt or water at %s: margin %.2f" % [at, margin])
				inside += 1
			elif margin >= 0.0:
				assert_eq(
					kind,
					0 if (py * n + px) % 97 == 0 else 1,
					"field beyond the belt at %s: margin %.2f" % [at, margin]
				)
				outside += 1
	assert_true(inside > 500 and outside > 1000, "%d inside, %d outside" % [inside, outside])
	# The belt texels themselves (the zones the shrubs read) are all inside the margin.
	var texels := 0
	for x in range(20, 980, 37):
		for z in range(20, 980, 3):
			var code := _code(masks, x + 0.5, z + 0.5)
			if (
				code >= VegetationMasks.Habitat.RIPARIAN_OUTER
				and code <= VegetationMasks.Habitat.RIPARIAN_NEAR
			):
				var at := masks.texel_centre(
					masks.texel(MapScale.to_units(x + 0.5), MapScale.to_units(z + 0.5))
				)
				assert_true(masks.margin_at(at) < 0.0, "belt texel at %d, %d" % [x, z])
				texels += 1
	assert_true(texels > 50, "%d belt texels" % texels)


# --- species -----------------------------------------------------------------------------------


func _rules() -> ShrubRules:
	if _water_rules == null:
		_water_rules = ShrubRules.new(_masks(), Shrub._flat, SEED, null, LookPreset.vegetation())
	return _water_rules


## The share of every ShrubRules.Kind among the shrubs on texels of `code` (and the count).
func _kind_shares(code: int) -> Array:
	var rules := _rules()
	var counts := PackedInt32Array([0, 0, 0, 0, 0, 0])
	var total := 0
	for shrub in rules.plan_rect(_masks().area):
		var p := Vector2(shrub["position"].x, shrub["position"].z)
		if _masks().habitat_at(p.x, p.y) == code:
			counts[int(shrub["kind"])] += 1
			total += 1
	return [counts, total]


func test_species_mix_follows_the_zones() -> void:
	var near := _kind_shares(VegetationMasks.Habitat.RIPARIAN_NEAR)
	var mid := _kind_shares(VegetationMasks.Habitat.RIPARIAN_MID)
	var outer := _kind_shares(VegetationMasks.Habitat.RIPARIAN_OUTER)
	var kinds := ShrubRules.Kind
	for zone: Array in [near, mid, outer]:
		assert_true(zone[1] > 400, "%d shrubs in a zone" % zone[1])
	var near_counts: PackedInt32Array = near[0]
	var mid_counts: PackedInt32Array = mid[0]
	var outer_counts: PackedInt32Array = outer[0]
	assert_true(near_counts[kinds.TALL_WILLOW] > 0.45 * near[1], "willows by the water")
	assert_true(mid_counts[kinds.ALDER] > 0.4 * mid[1], "alders in the middle")
	assert_true(outer_counts[kinds.HAZEL] > 0.35 * outer[1], "hazel scrub outside")
	var near_share: float = float(near_counts[kinds.TALL_WILLOW]) / float(near[1])
	var mid_share: float = float(mid_counts[kinds.TALL_WILLOW]) / float(mid[1])
	assert_true(near_share > mid_share, "willows thin out away from the water")
	for zone: Array in [near, mid, outer]:
		var counts: PackedInt32Array = zone[0]
		assert_eq(counts[kinds.JUNIPER], 0, "no junipers in the belt")


func test_trees_stand_in_their_height_ranges_in_metres() -> void:
	var seen := {}
	for shrub in _rules().plan_rect(_masks().area):
		var kind: int = shrub["kind"]
		if kind == ShrubRules.Kind.ALDER or kind == ShrubRules.Kind.TALL_WILLOW:
			var range_m: Vector2 = ShrubRules.KIND_HEIGHT_M[kind]
			var h: float = shrub["height_m"]
			assert_true(h >= range_m.x - 1e-6 and h <= range_m.y + 1e-6, "height %.2f" % h)
			assert_eq(shrub["source"], &"alder", "the alder model draws both trees")
			seen[kind] = true
	assert_eq(seen.size(), 2, "both tree kinds appear")


func test_nothing_stands_on_the_water_or_the_bridge() -> void:
	var masks := _masks()
	var net := _network()
	var count := 0
	for shrub in _rules().plan_rect(masks.area):
		var p := Vector2(shrub["position"].x, shrub["position"].z)
		var at_m := p * MapScale.metres_per_unit
		assert_true(masks.habitat_at(p.x, p.y) != VegetationMasks.Habitat.KEEP_OFF, "keep-off")
		assert_true(is_nan(net.surface_at(at_m)), "a shrub on the water at %s" % at_m)
		assert_true(at_m.distance_to(Vector2(800.0, 150.0)) >= 15.0, "a shrub on the bridge")
		count += 1
	assert_true(count > 1000, "%d shrubs checked" % count)


func test_reeds_grow_only_in_the_water_side_zone_on_flat_ground() -> void:
	var grass := GrassRules.new(_masks(), Shrub._flat, Vector2.ZERO, SEED, null)
	var p := Vector2(0.4, 0.4)
	var reeds := 0
	var flat_reeds := 0
	var steep_reeds := 0
	var mid_reeds := 0
	for h in range(0, 4000, 7):
		if (
			grass.pick_kind(ShrubRules.Habitat.RIPARIAN_NEAR, p, h * 1048573, 0.0, 0.0, 0.0)
			== GrassRules.Kind.REED
		):
			flat_reeds += 1
		if (
			grass.pick_kind(ShrubRules.Habitat.RIPARIAN_NEAR, p, h * 1048573, 0.0, 0.0, 0.5)
			== GrassRules.Kind.REED
		):
			steep_reeds += 1
		if (
			grass.pick_kind(ShrubRules.Habitat.RIPARIAN_MID, p, h * 1048573, 0.0, 0.0, 0.0)
			== GrassRules.Kind.REED
		):
			mid_reeds += 1
		reeds += 1
	assert_true(flat_reeds > reeds / 4, "reeds on flat wet banks: %d of %d" % [flat_reeds, reeds])
	assert_eq(steep_reeds, 0, "none on a steep bank")
	assert_eq(mid_reeds, 0, "none away from the water")
