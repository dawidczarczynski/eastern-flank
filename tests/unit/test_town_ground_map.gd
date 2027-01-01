extends TestCase
## The town ground as the terrain material draws it (TASK-274e): the class texture, the GDScript
## twin of the shader's class lookup, the look table and the vegetation masks.

const UNITS_M := 100.0
const SHADER := "res://assets/shaders/terrain_material.gdshaderinc"


func after_each() -> void:
	MapScale.reset()


## A map of `rows` (strings of class digits, row 0 north) with its corner at `corner`.
func _map(rows: Array[String], corner := Vector2.ZERO) -> TownGroundMap:
	var data := PackedByteArray()
	for row in rows:
		for k in row.length():
			data.append(int(row[k]))
	var image := Image.create_from_data(rows[0].length(), rows.size(), false, Image.FORMAT_R8, data)
	return TownGroundMap.from_image(image, corner, UNITS_M)


func _hashed_map(side: int) -> TownGroundMap:
	var data := PackedByteArray()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in side * side:
		data.append(rng.randi_range(0, 8))
	return TownGroundMap.from_image(
		Image.create_from_data(side, side, false, Image.FORMAT_R8, data), Vector2(3, -2), UNITS_M
	)


func test_every_class_has_a_texture_a_colour_and_a_real_size() -> void:
	var look := TownLookSettings.shipped()
	assert_eq(look.problem(), "")
	for i in range(1, TownGroundRules.Ground.size()):
		assert_true(TerrainTextures.FOLDERS.has(look.layers[i]), look.layers[i])
		assert_true(look.repeat_m[i] >= 1.0 and look.repeat_m[i] <= 5.0, "real size of %d" % i)
		if look.mix_layers[i] != "":
			assert_true(TerrainTextures.FOLDERS.has(look.mix_layers[i]), look.mix_layers[i])


func test_a_class_without_a_row_is_a_problem() -> void:
	var look := TownLookSettings.shipped().duplicate() as TownLookSettings
	look.layers = look.layers.slice(0, 8)
	assert_true(look.problem().begins_with("layers"), look.problem())
	look = TownLookSettings.shipped().duplicate() as TownLookSettings
	look.warp_m = 1.8
	assert_true(look.problem() != "", "a border that wanders over a cell centre")


func test_the_shader_has_a_slot_per_class_and_the_same_constants() -> void:
	var code := FileAccess.get_file_as_string(SHADER)
	var count := TownGroundRules.Ground.size()
	assert_true(code.contains("const int TOWN_CLASSES = %d;" % count))
	assert_true(code.contains("const int TOWN_HARD_LAST = %d;" % TownLookSettings.HARD_LAST))
	assert_true(code.contains("const float TOWN_CELL_M = %.1f;" % TownData.CELL_M))
	assert_true(code.contains("const float TOWN_NEAR_CELLS = %.1f;" % TownGroundMap.NEAR_CELLS))
	for array: String in ["town_layers", "town_tint", "town_mix_tint", "town_scale", "town_shows"]:
		assert_true(code.contains("%s[%d];" % [array, count]), array)
	assert_true(code.contains("uniform bool town_on = false;"), "off without town data")


func test_the_tables_bring_every_texture_to_the_colour_of_its_class() -> void:
	var look := TownLookSettings.shipped()
	var averages: Array[Color] = []
	for i in TerrainTextures.FOLDERS.size():
		averages.append(Color(0.2, 0.25, 0.1))
	var tables := TownGroundMap.class_tables(look, averages)
	for key: StringName in tables:
		assert_eq(len(tables[key]), TownGroundRules.Ground.size(), key)
	var asphalt := TownGroundRules.Ground.ASPHALT
	var tint: Vector3 = tables[&"town_tint"][asphalt]
	var wanted := look.colours[asphalt].srgb_to_linear()
	assert_true(absf(tint.x * 0.2 - wanted.r) < 1e-4 and absf(tint.z * 0.1 - wanted.b) < 1e-4)
	# A terrain layer's average carries the layer's own tint: it is taken out again.
	var lawn := TownGroundRules.Ground.LAWN
	var layer := TerrainTextures.LAYERS.find(look.layers[lawn])
	var own := LookPreset.layer_tints(TerrainGround.LAYER_TINTS)[layer]
	tint = tables[&"town_tint"][lawn]
	assert_true(absf(tint.y * 0.25 / own.y - look.colours[lawn].srgb_to_linear().g) < 1e-4)


func test_a_cell_centre_shows_its_baked_class() -> void:
	var map := _hashed_map(24)
	var look := TownLookSettings.shipped()
	var cell_units := TownData.CELL_M / UNITS_M
	for y in range(1, 23):
		for x in range(1, 23):
			var p := map.origin + (Vector2(x, y) + Vector2(0.5, 0.5)) * cell_units
			assert_eq(int(map.lookup(p, look).x), map.cell(x, y), "%d %d" % [x, y])


func test_the_class_changes_only_within_the_border_of_the_baked_edge() -> void:
	var map := _map(["3333555", "3333555", "3333555", "3333555", "3333555"])
	var look := TownLookSettings.shipped()
	var reach := look.warp_m + look.edge_m * 0.5
	var mixed := 0
	for i in 900:
		var m := Vector2(3.0 + fposmod(i * 0.731, 22.0), 4.0 + fposmod(i * 0.377, 12.0))
		var seen := map.lookup(m / UNITS_M, look)
		var d := m.x - 16.0
		if absf(d) > reach:
			assert_eq(int(seen.x), 3 if d < 0.0 else 5, str(m))
			assert_eq(seen.z, 1.0, "pure ground at %s" % m)
		elif seen.z < 1.0:
			mixed += 1
	assert_true(mixed > 10, "the border is soft")


func test_two_green_classes_blend_over_a_wide_border() -> void:
	var look := TownLookSettings.shipped()
	assert_eq(look.border_m(3, 5), look.edge_m)
	assert_eq(look.border_m(0, 5), look.edge_m)
	assert_eq(look.border_m(5, 6), look.soft_edge_m)


func test_no_town_ground_outside_the_texture_or_where_the_class_is_zero() -> void:
	var look := TownLookSettings.shipped()
	var map := _map(["00000", "00000", "00050", "00000"])
	var none := Vector3(0, 0, 1)
	assert_eq(map.lookup(Vector2(-0.1, 0.05), look), none)
	assert_eq(map.lookup(Vector2(0.3, 0.05), look), none)
	assert_eq(map.lookup(Vector2(0.06, 0.06), look), none, "all four cells are free")
	assert_eq(int(map.lookup(Vector2(0.14, 0.10), look).x), 5)


## The one fetch the shader leaves on far from the towns: nothing lies within half a square there.
func test_the_near_squares_cover_every_class() -> void:
	var rows: Array[String] = []
	for y in 32:
		rows.append(
			"0".repeat(8) + ("0000000500000000" if y == 9 else "0".repeat(16)) + "0".repeat(8)
		)
	var map := _map(rows)
	assert_eq(map.near.get_size(), Vector2i(4, 4))
	for y in 4:
		for x in 4:
			var marked := map.near.get_pixel(x, y).r > 0.5
			assert_eq(marked, x == 1 and y == 1, "%d %d" % [x, y])


func test_the_material_is_off_without_a_map() -> void:
	var material := ShaderMaterial.new()
	material.shader = TerrainGround.SHADER
	TownGroundMap.apply(material, null, [])
	assert_eq(material.get_shader_parameter(&"town_on"), false)
	assert_eq(TownGroundMap.of_theatre(null), null)


func test_blocks_land_at_their_place_in_the_world() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	var region := Rect2i(680, 678, 40, 30)
	var theatre := TheatreMargin.for_cut(layer, region, 2.0)
	var map := TownGroundMap.of_theatre(theatre)
	var ground := TownGround.cut(layer, region, 0.0)
	var m := layer.metres_per_world_unit()
	var points := PackedVector2Array()
	for i in 400:
		points.append(Vector2(fposmod(i * 137.7, 9000.0), fposmod(i * 91.3, 6000.0)))
	var hits := _count_matches(map, ground, m, points)
	assert_true(hits > 20, "%d points on town ground" % hits)


func _masks(rows: Array[String], corner_m: Vector2) -> VegetationMasks:
	MapScale.metres_per_unit = UNITS_M
	var town := _map(rows, corner_m / UNITS_M)
	return VegetationMasks.build(Rect2(0, 0, 1.6, 1.2), {"town": town})


func test_no_plant_grows_on_hard_town_ground() -> void:
	var rows: Array[String] = []
	for y in 40:
		var row := ""
		for x in 48:
			row += str((x / 3 + y / 4) % 9)
		rows.append(row)
	for corner_m: Vector2 in [Vector2(-8, -12), Vector2(-9.5, -13.0), Vector2(8, 4)]:
		var masks := _masks(rows, corner_m)
		var town := _map(rows, corner_m / UNITS_M)
		var free := 0
		for i in 3000:
			# Metres, off the edge texels of the masks (whole words are painted).
			var p := Vector2(32.0 + fposmod(i * 1.37, 96.0), 1.0 + fposmod(i * 0.93, 118.0))
			var c := Vector2i(((p - corner_m) / TownData.CELL_M).floor())
			var kept_off := (
				masks.habitat_at(p.x / UNITS_M, p.y / UNITS_M) == VegetationMasks.Habitat.KEEP_OFF
			)
			if TownLookSettings.is_hard(town.cell(c.x, c.y)):
				assert_true(kept_off, "%s %s" % [corner_m, p])
			elif not kept_off:
				free += 1
		assert_true(free > 200, "green ground keeps its plants (%d)" % free)


func test_the_parcels_leave_the_hard_ground() -> void:
	MapScale.metres_per_unit = UNITS_M
	# 45 cells wide: the last five lie past the whole words of eight.
	var rows: Array[String] = []
	for y in 30:
		rows.append("555555555533333333555555" + "111111111111" + "5555" + "00444")
	for corner_m: Vector2 in [Vector2.ZERO, Vector2(-9.0, 7.0)]:
		var town := _map(rows, corner_m / UNITS_M)
		var parcels := ParcelMap.new()
		parcels.origin_m = Vector2.ZERO
		parcels.metres_per_pixel = 5.0
		parcels.image = Image.create(40, 24, false, Image.FORMAT_RGB8)
		parcels.image.fill(Color(1.0 / 255.0, 0.5, 0.5))
		town.clear_parcels(parcels)
		for py in 24:
			for px in 40:
				var pixel := Rect2(Vector2(px, py) * 5.0 - corner_m, Vector2.ONE * 5.0)
				var hard := false
				for cy in range(floori(pixel.position.y / 4.0), ceili(pixel.end.y / 4.0)):
					for cx in range(floori(pixel.position.x / 4.0), ceili(pixel.end.x / 4.0)):
						hard = hard or TownLookSettings.is_hard(town.cell(cx, cy))
				var cleared := parcels.image.get_pixel(px, py).r == 0.0
				assert_eq(cleared, hard, "%s pixel %d %d" % [corner_m, px, py])
	_map(rows).clear_parcels(null)


## TASK-350: the fields that fill open land stay out of the towns' lawns (class 5), other maps' not.
func test_the_fill_fields_leave_the_lawns() -> void:
	MapScale.metres_per_unit = UNITS_M
	var rows: Array[String] = []
	for y in 32:
		rows.append("5".repeat(16) + "0".repeat(16))
	var town := _map(rows)
	var kinds := PackedByteArray()
	kinds.resize(64)
	kinds.fill(LandCover.Kind.OPEN)
	var cell := 16.0 / UNITS_M
	var parcels := ParcelMap.new()
	parcels.metres_per_pixel = 4.0
	parcels.look = CoverLook.make(LandCover.from_cells(kinds, 8, 8, Vector2.ONE * cell * 0.5, cell))
	parcels.image = Image.create(32, 32, false, Image.FORMAT_RGB8)
	parcels.image.fill(Color(1.0 / 255.0, 0.5, 0.5))
	town.clear_open_fields(parcels)
	assert_true(parcels.image.get_pixel(2, 2).r > 0.0, "a map with its own parcels keeps them")
	parcels.real = RealParcels.open_land(1)
	town.clear_open_fields(parcels)
	assert_eq(parcels.image.get_pixel(2, 2).r, 0.0, "lawn")
	assert_true(parcels.image.get_pixel(28, 16).r > 0.0, "open land")


## The points of `map` (world units, `m` metres each) at `points` (metres) against `ground`; how
## many of them lie on town ground.
func _count_matches(
	map: TownGroundMap, ground: TownGround, m: float, points: PackedVector2Array
) -> int:
	var hits := 0
	for p in points:
		var at := (p / m - map.origin) * m / TownData.CELL_M
		# A point next to a cell border may round either way.
		var inside := at.posmod(1.0)
		if minf(inside.x, inside.y) < 0.01 or maxf(inside.x, inside.y) > 0.99:
			continue
		var c := Vector2i(at.floor())
		var expected := ground.ground_at(p)
		assert_eq(map.cell(c.x, c.y), expected, str(p))
		hits += 1 if expected != 0 else 0
	return hits


func test_the_margin_off_the_map_has_its_town_ground() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	var region := Rect2i(680, 678, 40, 30)
	var m := layer.metres_per_world_unit()
	var margin := 8.0
	var map := TownGroundMap.of_theatre(TheatreMargin.for_cut(layer, region, margin))
	var ground := TownGround.cut(layer, region, margin * m)
	# The region's hexes: 40 columns and 30 rows from the centre of the first.
	var hexes := Rect2(-0.5 * Hex.SQRT3, -1.0, 40.5 * Hex.SQRT3, 45.5)
	var points := PackedVector2Array()
	for i in 6000:
		var p := (
			hexes.position
			- Vector2.ONE * margin
			+ Vector2(
				fposmod(i * 1.377, hexes.size.x + 2.0 * margin),
				fposmod(i * 0.913, hexes.size.y + 2.0 * margin)
			)
		)
		if not hexes.has_point(p):
			points.append(p * m)
	assert_true(points.size() > 1000, "points off the map")
	var hits := _count_matches(map, ground, m, points)
	assert_true(hits > 20, "%d points on town ground off the map" % hits)


func test_an_imported_map_shows_the_ground_of_its_layer() -> void:
	var imported := ImportedMap.find(Scenario.SUWALKI_MAP_ID)
	var m := imported.metres_per_world_unit()
	var map := TownGroundMap.of_theatre(TheatreMargin.for_imported(imported, 8.0))
	var ground := TownGround.for_imported(imported, 8.0 * m)
	var points := PackedVector2Array()
	for i in 6000:
		var at := Vector2(fposmod(i * 0.7317, 1.0), fposmod(i * 0.3779, 1.0))
		points.append(at * Vector2(imported.width * Hex.SQRT3, imported.height * 1.5) * m)
	var hits := _count_matches(map, ground, m, points)
	assert_true(hits > 20, "%d points on town ground" % hits)


## the battle look (TASK-317d): the slabs around the houses of block estates and detached houses are
## drawn as lawn, those of the inner city and of paved OSM areas stay; the classes themselves do not
## change.
func test_lawn_reaches_the_walls_on_the_battle_look_alone() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	var ground := TownGround.cut(layer, Rect2i(696, 678, 6, 6), 100.0)
	var map := TownGroundMap.of_ground(ground, UNITS_M)
	var before := map.bytes().duplicate()
	assert_eq(map.drawn(), map.image, "LOW draws the classes")
	map.lay_lawn_to_walls()
	assert_eq(map.bytes(), before)
	assert_eq(map.image.get_data(), before)
	var after := map.drawn().get_data()
	var laid := 0
	var kept := 0
	for k in before.size():
		var at := Vector2(k % map.size().x, k / map.size().x) + Vector2(0.5, 0.5)
		if before[k] != TownGroundRules.Ground.SLABS:
			if before[k] != after[k]:
				assert_eq(before[k], after[k], "class of cell %s" % at)
			continue
		var zone := ground.zone_at(map.origin * UNITS_M + at * TownGroundMap.CELL_M)
		if after[k] == TownGroundRules.Ground.LAWN:
			laid += 1
			assert_true(TownGroundMap.LAWN_ZONES.has(int(zone)), "zone %d" % zone)
		else:
			assert_eq(int(after[k]), TownGroundRules.Ground.SLABS)
			kept += 1
	assert_true(laid > 500, "%d cells of lawn" % laid)


## A paved square of an estate stays paved.
func test_a_paved_square_stays() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	var ground := TownGround.cut(layer, Rect2i(690, 672, 20, 20), 100.0)
	var map := TownGroundMap.of_ground(ground, UNITS_M)
	map.lay_lawn_to_walls()
	var rules := TownGroundRules.shipped()
	var cells := 0
	for area in ground.areas():
		var made := int(rules.area_classes[area.kind])
		if made != 0 and area.surface != 0:
			made = int(rules.surface_classes[area.surface])
		if made != TownGroundRules.Ground.SLABS:
			continue
		var middle := area.bounds().get_center()
		if area.rings.size() > 1 or not Geometry2D.is_point_in_polygon(middle, area.rings[0]):
			continue
		var at := Vector2i(((middle - map.origin * UNITS_M) / TownGroundMap.CELL_M).floor())
		if not Rect2i(Vector2i.ZERO, map.size()).has_point(at):
			continue
		var centre := (
			map.origin * UNITS_M + (Vector2(at) + Vector2(0.5, 0.5)) * TownGroundMap.CELL_M
		)
		if not Geometry2D.is_point_in_polygon(centre, area.rings[0]):
			continue
		cells += 1
		var index := at.y * map.size().x + at.x
		assert_eq(map.drawn().get_data()[index], map.bytes()[index], "area %d" % area.id)
	assert_true(cells > 0, "paved areas in the cut")
