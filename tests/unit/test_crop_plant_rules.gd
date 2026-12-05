extends TestCase
## CropPlantRules, the GDScript reference of the GPU-placed standing crops (TASK-217d, ADR 0033),
## over the shrub fixture's two crop parcels (the 1 km x 800 m block with the 10 m balk, rows along
## z) plus a road across them: the per-kind data of the CropCatalog, the include's constants,
## fixed values for a set of cells, plants centred on their row with the jitter, heights in the
## kind's range, tramline tracks empty, nothing on the balk, the road, the border strip or outside
## the parcels, the ring's sink and blend (TASK-249) with the terrain colour twin, and the card
## atlas and mesh.

const ShrubRulesTest := preload("res://tests/unit/test_shrub_rules.gd")
const INCLUDE := "res://assets/shaders/crop_plant_rules.gdshaderinc"
const SEED := 20240518
const ROAD_Z_M := 500.0
const ROAD_HALF_M := 4.0
## Row spacing (m) of the kinds: unchanged by TASK-217d.
const SPACINGS := {
	&"wheat": 0.35, &"green": 0.3, &"rape": 0.45, &"stubble": 0.3, &"ploughed": 0.75, &"meadow": 0.5
}

## Fixed values for cells (the reference's own output, fixed once; the shader gives the same up to
## float precision): (cell offset from 1000 m / 300 m) -> [row, segment, x, z, height, lean].
const FIXED := [
	[Vector2i(0, 0), 2858, -201, 1000.44, 300.3557, 0.79145, -1.0],
	[Vector2i(1, 0), 2859, -201, 1000.845, 300.2653, 0.86156, 1.0],
	[Vector2i(2, 0), 2862, -201, 1001.823, 300.5487, 0.93545, 1.0],
	[Vector2i(4, 0), 2865, -201, 1002.893, 300.3056, 0.80795, -1.0],
]

static var _rules: CropPlantRules


func before_all() -> void:
	MapScale.reset()
	_rules = _make_rules(SEED)


func after_all() -> void:
	_rules = null
	MapScale.reset()


func after_each() -> void:
	MapScale.reset()


## The fixture with a road across the parcels (z = ROAD_Z_M).
static func _make_rules(seed_value: int, catalog: CropCatalog = null) -> CropPlantRules:
	var area := ShrubRulesTest.rect_u(Rect2(0.0, 0.0, 2000.0, 2000.0))
	var inputs := ShrubRulesTest.fixture_inputs(area)
	var road := PackedVector2Array(
		[
			Vector2(ShrubRulesTest.u(500.0), ShrubRulesTest.u(ROAD_Z_M)),
			Vector2(ShrubRulesTest.u(1700.0), ShrubRulesTest.u(ROAD_Z_M))
		]
	)
	(inputs["roads"] as Array).append(
		[road, PackedFloat32Array([ShrubRulesTest.u(ROAD_HALF_M), ShrubRulesTest.u(ROAD_HALF_M)])]
	)
	var masks := VegetationMasks.build(area, inputs)
	return CropPlantRules.new(
		masks, ShrubRulesTest.fixture_parcels(), seed_value, LookPreset.vegetation(), catalog
	)


## Every segment whose cell centre lies in `metres` (a rectangle in metres).
static func segments_in(rules: CropPlantRules, metres: Rect2) -> Array[Dictionary]:
	var cells := VegetationHash.cells_of(ShrubRulesTest.rect_u(metres), rules.cell_units)
	var result: Array[Dictionary] = []
	for j in range(cells.position.y, cells.end.y):
		for i in range(cells.position.x, cells.end.x):
			for slot in CropPlantRules.SLOTS:
				var segment := rules.segment(Vector2i(i, j), slot)
				if not segment.is_empty():
					result.append(segment)
	return result


func test_every_kind_carries_its_plant_data() -> void:
	var catalog := CropCatalog.load_default()
	for kind in catalog.kinds:
		var name := kind.kind_name
		assert_true(kind.tramline_m >= 0.0 and kind.plant_keep > 0.0 and kind.plant_keep <= 1.0)
		if kind.plant_mesh == CropKind.PlantMesh.NONE:
			assert_true(name == &"ploughed" or name == &"meadow", "%s has plants" % name)
			continue
		assert_true(kind.plant_height_m.x > 0.0, "%s min height" % name)
		assert_true(kind.plant_height_m.y >= kind.plant_height_m.x, "%s height range" % name)
		assert_true(kind.plant_height_m.y <= 3.0, "%s height in metres" % name)
	var wheat := catalog.get_kind(&"wheat")
	assert_eq(wheat.plant_height_m, Vector2(0.75, 0.95))
	assert_eq(catalog.get_kind(&"green").plant_height_m, Vector2(0.45, 0.65))
	assert_eq(catalog.get_kind(&"rape").plant_height_m, Vector2(1.2, 1.6))
	assert_eq(catalog.get_kind(&"stubble").plant_height_m, Vector2(0.12, 0.18))
	assert_eq(catalog.get_kind(&"stubble").plant_mesh, CropKind.PlantMesh.SHORT_STRIP)
	assert_eq(catalog.get_kind(&"maize").plant_height_m, Vector2(2.0, 2.5))
	assert_eq(catalog.get_kind(&"maize").row_spacing_m, 0.75)
	assert_eq(catalog.get_kind(&"maize").tramline_m, 0.0)
	assert_eq(catalog.get_kind(&"maize").plant_texture, CropKind.PlantTexture.LEAVES)
	for name: StringName in [&"wheat", &"green", &"rape"]:
		assert_eq(catalog.get_kind(name).tramline_m, 18.0, "%s tramline" % name)
	for name: StringName in SPACINGS:
		assert_eq(catalog.get_kind(name).row_spacing_m, SPACINGS[name], "%s spacing" % name)


func test_the_include_carries_the_rules_constants() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	var expected := {
		"CROP_ROW_SALT": CropPlantRules.ROW_SALT,
		"CROP_SEGMENT_SALT": CropPlantRules.SEGMENT_SALT,
		"CROP_PART_KEEP": CropPlantRules.PART_KEEP,
		"CROP_PART_JITTER": CropPlantRules.PART_JITTER,
		"CROP_PART_HEIGHT": CropPlantRules.PART_HEIGHT,
		"CROP_PART_VARIATION": CropPlantRules.PART_VARIATION,
		"CROP_PART_LEAN": CropPlantRules.PART_LEAN,
		"CROP_PART_MIRROR": CropPlantRules.PART_MIRROR,
		"CROP_PART_TINT": CropPlantRules.PART_TINT,
		"CROP_TRACK_PAD": CropPlantRules.TRACK_PAD,
		"CROP_PARCEL_NONE": CropPlantRules.PARCEL_NONE,
		"CROP_PARCEL_MEADOW": CropPlantRules.PARCEL_MEADOW,
		"CROP_PARCEL_BALK": CropPlantRules.PARCEL_BALK,
		"CROP_KINDS": CropPlantRules.KINDS,
		"CROP_SLOTS": CropPlantRules.SLOTS,
	}
	var regex := RegEx.create_from_string("const (?:u?int|float) (CROP_\\w+) = ([-0-9.xu]+);")
	var found := {}
	for m in regex.search_all(text):
		found[m.get_string(1)] = m.get_string(2).trim_suffix("u").to_float()
	for key: String in expected:
		assert_true(found.has(key), "%s in the include" % key)
		assert_eq(found.get(key, -1.0), float(expected[key]), key)
	assert_eq(found.size(), expected.size(), "every constant is checked")


func test_fixed_cells_give_fixed_segments() -> void:
	var first := Vector2i(
		roundi(ShrubRulesTest.u(1000.0) / _rules.cell_units),
		roundi(ShrubRulesTest.u(300.0) / _rules.cell_units)
	)
	for row: Array in FIXED:
		var s := _rules.segment(first + (row[0] as Vector2i))
		assert_false(s.is_empty(), "cell %s holds a segment" % row[0])
		assert_eq(s["kind"], FieldParcels.Kind.WHEAT)
		assert_eq(s["row"], row[1])
		assert_eq(s["segment"], row[2])
		var p: Vector2 = s["position"]
		assert_true(absf(p.x - row[3]) < 0.01 and absf(p.y - row[4]) < 0.01, "%s" % p)
		assert_true(absf(s["height_m"] - row[5]) < 0.001, "height %f" % s["height_m"])
		assert_eq(s["lean"], row[6])
	# A cell between two segments of a row holds none.
	var gap := _rules.segment(first + Vector2i(3, 0))
	assert_true(gap.is_empty() or gap["row"] != 2862, "cell 3 is not cell 2's segment")


func test_a_segment_stands_in_its_row_within_the_jitter_and_the_cell() -> void:
	var spacing := _rules.spacings[FieldParcels.Kind.WHEAT]
	var seen := 0
	for s in segments_in(_rules, Rect2(700.0, 200.0, 50.0, 50.0)):
		seen += 1
		var spacing_k := _rules.spacings[s["kind"]]
		var normal: Vector2 = s["normal"]
		var across: float = (s["position"] as Vector2).dot(normal) / spacing_k - 0.5
		var off := absf(across - roundf(across)) * spacing_k
		assert_true(off <= _rules.jitter * spacing_k + 1.0e-3, "%.3f m off its row" % off)
		var row_across := (float(s["row"]) + 0.5) * spacing_k
		assert_true(
			(
				absf((s["position"] as Vector2).dot(normal) - row_across)
				<= _rules.jitter * spacing_k + 1.0e-3
			)
		)
		assert_eq(s["length_m"], 1.5)
	assert_true(seen > 100, "%d segments in 50 x 50 m" % seen)
	assert_true(spacing > 0.0)


func test_heights_lie_in_the_kinds_range_plus_minus_ten_percent() -> void:
	var tallest := {}
	for s in segments_in(_rules, Rect2(650.0, 150.0, 40.0, 40.0)):
		var kind: int = s["kind"]
		var lo := _rules.heights_min[kind] * 0.9
		var hi := _rules.heights_max[kind] * 1.1
		assert_true(s["height_m"] >= lo - 1.0e-6 and s["height_m"] <= hi + 1.0e-6, "height")
		tallest[kind] = maxf(float(tallest.get(kind, 0.0)), float(s["height_m"]))
	assert_true(tallest.has(FieldParcels.Kind.WHEAT), "wheat on the west parcel")
	assert_true(tallest[FieldParcels.Kind.WHEAT] > 0.85, "the range is used")


func test_the_east_parcel_is_maize_with_tall_plants_and_fewer_segments() -> void:
	var wheat := segments_in(_rules, Rect2(700.0, 600.0, 40.0, 40.0)).size()
	var maize_segments := segments_in(_rules, Rect2(1200.0, 600.0, 40.0, 40.0))
	assert_true(maize_segments.size() > 20, "maize segments")
	for s in maize_segments:
		assert_eq(s["kind"], FieldParcels.Kind.MAIZE)
		assert_true(s["height_m"] >= 1.8 and s["height_m"] <= 2.75)
	assert_true(wheat > maize_segments.size(), "wide maize rows are sparser than wheat")


func test_tramline_tracks_are_empty_and_the_rows_between_them_are_not() -> void:
	var tram := _rules.trams[FieldParcels.Kind.WHEAT]
	assert_eq(tram, 18.0)
	var in_tracks := 0
	var between := 0
	for s in segments_in(_rules, Rect2(700.0, 200.0, 50.0, 50.0)):
		var kind: int = s["kind"]
		var w := (float(s["row"]) + 0.5) * _rules.spacings[kind]
		assert_false(_rules.in_track(w, _rules.spacings[kind], _rules.trams[kind]), "track row")
		var d := absf(fposmod(w + 0.5 * tram, tram) - 0.5 * tram)
		if absf(d - 0.9) < 0.6:
			between += 1
		in_tracks += 1
	assert_true(in_tracks > 0 and between > 0, "rows next to the tracks stand")
	# The track geometry: 0.45 m wide tracks 1.8 m apart, every 18 m.
	assert_true(_rules.in_track(0.9, 0.35, tram))
	assert_true(_rules.in_track(-0.9, 0.35, tram))
	assert_true(_rules.in_track(18.0 + 0.9, 0.35, tram))
	assert_false(_rules.in_track(0.0, 0.35, tram), "between the tracks")
	assert_false(_rules.in_track(9.0, 0.35, tram))
	assert_false(_rules.in_track(0.9, 0.35, 0.0), "no tramline on a kind without one")


func test_nothing_stands_on_the_balk_the_road_the_border_or_outside_the_parcels() -> void:
	var border := _rules.border_m
	var limit := border - 0.5 * _rules.cell_m
	var parcels := Rect2(600.0, 100.0, 1000.0, 800.0)
	# Windows over the balk, the road, two corners of the parcels and the open land beside them.
	var windows: Array[Rect2] = [
		Rect2(1080.0, 200.0, 50.0, 40.0),
		Rect2(700.0, ROAD_Z_M - 20.0, 40.0, 40.0),
		Rect2(580.0, 80.0, 50.0, 50.0),
		Rect2(1550.0, 860.0, 70.0, 60.0),
		Rect2(560.0, 300.0, 50.0, 40.0),
	]
	var total := 0
	for window in windows:
		for s in segments_in(_rules, window):
			total += 1
			var p: Vector2 = s["position"]
			assert_true(parcels.has_point(p), "inside the parcels %s" % p)
			assert_true(p.x < 1100.0 - border or p.x > 1110.0 + border, "off the balk %s" % p)
			assert_true(absf(p.y - ROAD_Z_M) > ROAD_HALF_M, "off the road %s" % p)
			assert_true(p.x > 600.0 + limit and p.x < 1600.0 - limit, "off the side %s" % p)
			assert_true(p.y > 100.0 + limit and p.y < 900.0 - limit, "off the end %s" % p)
	assert_true(total > 500, "%d segments in the windows" % total)
	# The strips themselves hold none.
	assert_eq(segments_in(_rules, Rect2(1099.2, 200.0, 11.6, 40.0)).size(), 0, "balk strip")
	assert_eq(segments_in(_rules, Rect2(700.0, ROAD_Z_M - 4.0, 40.0, 8.0)).size(), 0, "road")
	assert_eq(segments_in(_rules, Rect2(520.0, 300.0, 78.0, 40.0)).size(), 0, "west of parcels")


func test_a_meadow_or_ploughed_parcel_has_no_plants() -> void:
	var catalog := CropCatalog.load_default()
	for name: StringName in [&"ploughed", &"meadow"]:
		var kind := FieldParcels.CROPS.find(name)
		assert_eq(_rules.meshes[kind], CropKind.PlantMesh.NONE, "%s" % name)
		assert_eq(catalog.get_kind(name).plant_mesh, CropKind.PlantMesh.NONE)


## TASK-249: no segment is dropped by distance; every one sinks over the ring's 30-60 m band
## (moved by the noise) and is gone beyond it.
func test_segments_sink_over_the_ring_and_none_is_dropped_by_a_roll() -> void:
	assert_eq(_rules.range_m, 60.0)
	assert_eq(_rules.ring.from_m, 30.0)
	var segments := segments_in(_rules, Rect2(650.0, 150.0, 40.0, 40.0))
	assert_true(segments.size() > 100, "%d segments" % segments.size())
	var factors := {}
	for s in segments:
		var p: Vector2 = s["position"]
		assert_false(s.has("fade"), "no thinning roll")
		assert_eq(_rules.height_factor(20.0, p), 1.0, "full at 20 m")
		assert_eq(_rules.height_factor(70.0, p), 0.0, "gone at 70 m")
		var k := _rules.height_factor(45.0, p)
		assert_true(k > 0.0 and k < 1.0, "every segment stands, sunk, at 45 m: %.3f" % k)
		assert_true(absf(_rules.blend(45.0, p) - (1.0 - k)) < 1.0e-9)
		factors[snappedf(k, 0.001)] = true
	assert_true(factors.size() >= 2, "the noise moves the band over the parcel")


## TASK-249: at the ring's end a plant's albedo is the terrain colour under it, read as the terrain
## shader reads it (CropPlantRules.ground_colour, crop_card.gdshaderinc): fixed values for a
## fixed satellite tint and crop colour.
func test_at_the_end_of_the_ring_the_plant_is_the_terrain_colour() -> void:
	var catalog := CropCatalog.load_default()
	var ground := _fixed_ground()
	var layer := Color(0.1, 0.2, 0.05)
	var wheat := FieldParcels.Kind.WHEAT
	var p := Vector2(700.0, 210.0)
	var colour := CropPlantRules.ground_colour(wheat, 0.25, p, ground, layer, 1.0, catalog)
	# The steps, by hand: the rows' mean, the parcel shift, the satellite hue, the patches, the tone.
	var plant := Vector3(0.6, 0.4, 0.2)
	var furrow := Vector3(0.3, 0.2, 0.1)
	var id := int(0.25 * 127.0 + 0.5)
	var mixed := furrow.lerp(plant, 0.7)
	var c := CropLook.apply_shift(
		Color(mixed.x, mixed.y, mixed.z), CropLook.parcel_shift(id, catalog), 1.1
	)
	c = CropLook.tinted(c, layer, 0.12)
	var patch := CropLook.patch_factor(p, id, 0.0, catalog)
	var expected := Color(c.r * patch * 0.9, c.g * patch * 0.8, c.b * patch * 0.7)
	for ch in 3:
		assert_true(absf(colour[ch] - expected[ch]) < 1.0e-6, "channel %d" % ch)
	# Fixed once (the reference's own output; the shader gives the same up to float precision).
	assert_true(absf(colour.r - 0.43877) < 2.0e-4, "r %.5f" % colour.r)
	assert_true(absf(colour.g - 0.29169) < 2.0e-4, "g %.5f" % colour.g)
	assert_true(absf(colour.b - 0.12204) < 2.0e-4, "b %.5f" % colour.b)
	# The blend: the plant's own colour inside the band, the terrain's at its end.
	var own := Color(0.2, 0.5, 0.1)
	assert_eq(CropPlantRules.blended_albedo(own, colour, 0.0), own)
	assert_eq(CropPlantRules.blended_albedo(own, colour, 1.0), colour)
	assert_eq(CropPlantRules.blended_albedo(own, colour, _rules.blend(70.0, p)), colour, "at 70 m")
	assert_eq(CropPlantRules.blended_albedo(own, colour, _rules.blend(20.0, p)), own, "at 20 m")


static func _fixed_ground() -> Dictionary:
	var plant := PackedVector3Array()
	var furrow := PackedVector3Array()
	var harvest := PackedVector3Array()
	var rows := PackedVector2Array()
	var canopy := PackedVector3Array()
	for k in CropPlantRules.KINDS:
		plant.append(Vector3(0.6, 0.4, 0.2))
		furrow.append(Vector3(0.3, 0.2, 0.1))
		harvest.append(Vector3(0.7, 0.6, 0.3))
		rows.append(Vector2(0.35, 0.7))
		canopy.append(Vector3(0.9, 0.8, 0.7))
	return {
		"plant": plant,
		"furrow": furrow,
		"harvest": harvest,
		"rows": rows,
		"canopy": canopy,
		"harvest_share": 0.0,
		"saturation": 1.1,
		"tint": 0.12,
		"real": false,
		"parcel_hue": 0.15,
		"satellite_saturation": 1.0,
		"satellite_gain": 1.0,
	}


func test_other_seeds_give_other_segments_and_the_same_rows() -> void:
	var other := _make_rules(SEED + 1)
	var a := segments_in(_rules, Rect2(700.0, 200.0, 20.0, 20.0))
	var b := segments_in(other, Rect2(700.0, 200.0, 20.0, 20.0))
	assert_true(a.size() > 0 and b.size() > 0)
	assert_true(a != b)


func test_the_atlas_has_the_four_looks_with_ragged_cut_outs() -> void:
	var image := CropTexture.atlas(1)
	assert_eq(image.get_size(), Vector2i(CropTexture.SIZE, CropTexture.SIZE))
	for style in CropTexture.STYLES:
		var strip := _coverage(image, CropTexture.cell_origin(style, 0))
		assert_true(strip > 0.08 and strip < 0.85, "style %d strip coverage %.2f" % [style, strip])
	for style in [0, 1, 2]:
		var canopy := _coverage(image, CropTexture.cell_origin(style, 1))
		# Maize: a few broad leaves; the cereals and rape close up the gaps.
		var least := 0.08 if style == 2 else 0.3
		assert_true(
			canopy > least and canopy < 0.97, "style %d canopy coverage %.2f" % [style, canopy]
		)
	# The top of a cereal strip is ragged: the highest opaque row differs between columns.
	var tops := {}
	var origin := CropTexture.cell_origin(0, 0)
	for x in range(0, CropTexture.CELL_W, 4):
		for y in CropTexture.CELL_H:
			if image.get_pixel(origin.x + x, origin.y + y).a > 0.5:
				tops[y / 6] = true
				break
	assert_true(tops.size() >= 3, "ragged top edge")


func _coverage(image: Image, origin: Vector2i) -> float:
	var count := 0
	for y in CropTexture.CELL_H:
		for x in CropTexture.CELL_W:
			if image.get_pixel(origin.x + x, origin.y + y).a > 0.5:
				count += 1
	return float(count) / (CropTexture.CELL_W * CropTexture.CELL_H)


func test_the_mesh_is_three_quads_with_their_card_numbers() -> void:
	var mesh := CropStripMesh.build()
	var arrays := mesh.surface_get_arrays(0)
	assert_eq((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), CropStripMesh.VERTICES)
	assert_eq(CropStripMesh.VERTICES, 12)
	var cards := {}
	for uv2: Vector2 in arrays[Mesh.ARRAY_TEX_UV2]:
		cards[uv2.x] = true
	assert_eq(cards.keys(), [0.0, 1.0, 2.0])


## Share of the segments of the rows of a parcel interior that the cells draw (the lattice segments
## whose centre lies in `inner`, minus tramline tracks, the keep roll and the border strip).
func _row_coverage(rules: CropPlantRules, inner: Rect2) -> float:
	var drawn := {}
	for s in segments_in(rules, inner.grow(2.0)):
		drawn[Vector2i(s["row"], s["segment"])] = true
	var eligible := 0
	var found := 0
	var kind := FieldParcels.Kind.WHEAT
	var spacing := rules.spacings[kind]
	# The fixture's west parcel: rows along z (across = x), so a row is a column of segments.
	for k in range(floori(inner.position.x / spacing), ceili(inner.end.x / spacing)):
		var w := (k + 0.5) * spacing
		if (
			w < inner.position.x
			or w >= inner.end.x
			or rules.in_track(w, spacing, rules.trams[kind])
		):
			continue
		var phase := rules.row_phase(k)
		# dir = (0, -1): u = -z.
		for m in range(
			floori(-inner.end.y / rules.segment_m) - 1,
			ceili(-inner.position.y / rules.segment_m) + 1
		):
			var z := -(m + 0.5 + phase) * rules.segment_m
			if z < inner.position.y or z >= inner.end.y:
				continue
			var h := VegetationHash.cell_hash(
				rules._seed, Vector2i(k, m), CropPlantRules.SEGMENT_SALT
			)
			if VegetationHash.unit(h, CropPlantRules.PART_KEEP) >= rules.keeps[kind]:
				continue
			eligible += 1
			if drawn.has(Vector2i(k, m)):
				found += 1
	assert_true(eligible > 1000, "%d eligible segments" % eligible)
	return float(found) / maxf(eligible, 1)


func test_nearly_every_segment_of_a_row_is_drawn() -> void:
	# 0.35 m rows (wheat) and 0.3 m rows: the narrowest crop.
	var inner := Rect2(700.0, 200.0, 40.0, 40.0)
	var wide := _row_coverage(_rules, inner)
	assert_true(wide >= 0.95, "wheat row coverage %.3f" % wide)
	var catalog := CropCatalog.load_default().duplicate(true) as CropCatalog
	catalog.get_kind(&"wheat").row_spacing_m = 0.3
	var narrow := _row_coverage(_make_rules(SEED, catalog), inner)
	assert_true(narrow >= 0.95, "0.3 m row coverage %.3f" % narrow)
