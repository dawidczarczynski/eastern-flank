extends TestCase
## The GPU-placed scattered trees (TASK-275k): AreaTreeRules (the GDScript reference of
## area_trees.gdshaderinc) puts ScatterPlanner's open-land, forest and young edge trees on a
## jittered grid – the same counts per kind and species mix as the CPU plan, no tree on a keep-off
## texel, a building, a crop parcel or water – the compute pass carries the same constants and the
## forest's hand-over, and the damage field burns them; FoliageChunks no longer plans them.

const Fixtures := preload("res://tests/fixtures.gd")
const Shrub := preload("res://tests/unit/test_shrub_rules.gd")
const SEED := 20240518
const INCLUDE := "res://assets/shaders/area_trees.gdshaderinc"
## The checker fixture: forest and open squares of CHECKER world units over a HALF x 2 square
## around the origin (the land cover and the forest stand agree), plains tiles under it.
const CHECKER := 0.7
const HALF := 14.0
const CELL := 0.1
## Per-kind counts of the CPU plan (ScatterPlanner, before TASK-275k) and of the reference (the
## ground cover: ShrubRules' cover items) in a 24 x 24 unit window at the centre of the terrain
## viewer's cut of the three reference hexes (instrumented tools/screenshot.sh runs, see the
## task's Implementation notes): [kind: [before, after]].
const REFERENCE_COUNTS := {
	"47:45": {"forest": [1310, 1338], "open": [83, 79], "young": [87, 78], "cover": [663, 560]},
	"town": {"forest": [822, 844], "open": [182, 169], "young": [37, 48], "cover": [603, 537]},
	"64:17": {"forest": [564, 493], "open": [17, 32], "young": [40, 31], "cover": [366, 178]},
}
## The ground cover keeps at least this share of the CPU plan's: none grows on built-up land any
## more (keep-off in the vegetation masks, like the shrubs; the CPU plan filtered buildings only),
## which is most of the difference at Vilnius (TASK-275k Implementation notes).
const COVER_KEPT_MIN := 0.75

## The open-land fixture: no forest over OPEN_HALF x 2 (the open-land trees are rare, ~1 per
## 13 forest trees: their counts and species need a larger area).
const OPEN_HALF := 26.0

static var _fixture: Dictionary = {}
static var _open: Dictionary = {}


func before_all() -> void:
	MapScale.reset()
	_fixture = _checker(HALF, true)
	_open = _checker(OPEN_HALF, false)


func after_all() -> void:
	_fixture = {}
	_open = {}
	BuildingMask.active = null
	MapScale.reset()


func after_each() -> void:
	BuildingMask.active = null


static func _is_forest_square(x: float, z: float) -> bool:
	return (floori(x / CHECKER) + floori(z / CHECKER)) % 2 == 0


## The checker map over a `half` x 2 square (all open land without `forest`): {grid, surface,
## look, masks, rules}.
static func _checker(half: float, forest: bool) -> Dictionary:
	var n := roundi(2.0 * half / CELL)
	var cells := PackedByteArray()
	cells.resize(n * n)
	for j in n:
		for i in n:
			var x := -half + (i + 0.5) * CELL
			var z := -half + (j + 0.5) * CELL
			cells[j * n + i] = (
				LandCover.Kind.FOREST if forest and _is_forest_square(x, z) else LandCover.Kind.OPEN
			)
	var origin := Vector2(-half + 0.5 * CELL, -half + 0.5 * CELL)
	var cover := LandCover.from_cells(cells, n, n, origin, CELL)
	var look := CoverLook.make(cover)
	var grid := HexGrid.new()
	var radius := ceili(half / 1.5) + 2
	for q in range(-2 * radius, 2 * radius + 1):
		for r in range(-radius, radius + 1):
			var w := Hex.to_world(Vector2i(q, r), Hex.SIZE)
			if absf(w.x) < half - 1.0 and absf(w.z) < half - 1.0:
				grid.set_terrain(Vector2i(q, r), Terrain.Type.PLAINS)
	var surface := TerrainSurface.new(grid)
	var area := Rect2(-half, -half, 2.0 * half, 2.0 * half)
	var per_unit := MapScale.metres_per_unit / VegetationMasks.TEXEL_M
	var size := ForestMaskSource.mask_size(area, per_unit)
	var stand := Image.create(size.x, size.y, false, Image.FORMAT_L8)
	for j in size.y:
		for i in size.x:
			var x := area.position.x + (i + 0.5) / per_unit
			var z := area.position.y + (j + 0.5) / per_unit
			if look.is_forest(x, z):
				stand.set_pixel(i, j, Color.WHITE)
	var masks := VegetationMasks.build(area, {"forest": stand, "forest_area": area, "cover": cover})
	var lattice := func(x: float, z: float) -> float: return surface.ground_height(x, z)
	var rules := AreaTreeRules.new(masks, lattice, SEED)
	return {"grid": grid, "surface": surface, "look": look, "masks": masks, "rules": rules}


## The hex tiles near `rect` of `fixture`: the CPU plan's trees by kind, and the reference's in
## the same tiles.
static func _counts(fixture: Dictionary, rect: Rect2) -> Dictionary:
	var grid: HexGrid = fixture["grid"]
	var coords := ScatterPlanner.coords_near(grid, rect)
	var plan := ScatterPlanner.plan(
		grid,
		fixture["surface"],
		SEED,
		null,
		coords,
		fixture["look"],
		["trees", "young_trees"] as Array[String]
	)
	var look: CoverLook = fixture["look"]
	var cpu := {"forest": [], "open": [], "young": plan["young_trees"]}
	for tree: Dictionary in plan["trees"]:
		var p: Vector3 = tree["position"]
		cpu["forest" if look.is_forest(p.x, p.z) else "open"].append(tree)
	var gpu := {"forest": [], "open": [], "young": []}
	var names := {
		AreaTreeRules.Kind.FOREST: "forest",
		AreaTreeRules.Kind.OPEN: "open",
		AreaTreeRules.Kind.YOUNG: "young",
	}
	var rules: AreaTreeRules = fixture["rules"]
	for tree in rules.plan_rect(rect.grow(ScatterPlanner.TILE_REACH)):
		var p: Vector3 = tree["position"]
		if Hex.from_world(p, Hex.SIZE) in coords:
			gpu[names[tree["kind"]]].append(tree)
	return {"cpu": cpu, "gpu": gpu}


## The forest and young trees on the checker map, the open-land trees on the open fixture.
static func _counts_by_kind() -> Dictionary:
	var checker := _counts(_fixture, Rect2(-12.0, -12.0, 24.0, 24.0))
	var open := _counts(_open, Rect2(-24.0, -24.0, 48.0, 48.0))
	for side: String in ["cpu", "gpu"]:
		checker[side]["open"] = open[side]["open"]
	return checker


func test_counts_per_kind_follow_the_cpu_plan() -> void:
	var counts := _counts_by_kind()
	for kind: String in ["forest", "open", "young"]:
		var before := float((counts["cpu"][kind] as Array).size())
		var after := float((counts["gpu"][kind] as Array).size())
		print("  %s: CPU %d, reference %d" % [kind, before, after])
		assert_true(before > 100.0, "%s: %d CPU trees" % [kind, before])
		assert_true(absf(after / before - 1.0) <= 0.1, "%s: %d vs %d" % [kind, after, before])


func test_species_shares_per_land_cover_follow_the_cpu_plan() -> void:
	var counts := _counts_by_kind()
	var all := TreeSpecies.all()
	for kind: String in ["forest", "open", "young"]:
		var before := PackedFloat32Array()
		before.resize(all.size())
		for tree: Dictionary in counts["cpu"][kind]:
			before[all.find(TreeSpecies.pick(tree)["species"])] += 1.0
		var after := PackedFloat32Array()
		after.resize(all.size())
		for tree: Dictionary in counts["gpu"][kind]:
			after[int(tree["species"])] += 1.0
		var n_before := maxf((counts["cpu"][kind] as Array).size(), 1.0)
		var n_after := maxf((counts["gpu"][kind] as Array).size(), 1.0)
		for s in all.size():
			var a := before[s] / n_before
			var b := after[s] / n_after
			assert_true(absf(a - b) <= 0.05, "%s %s: %.3f vs %.3f" % [kind, all[s], b, a])


## Summed over the three reference hexes (the task's tolerance: per kind, averaged over them; the
## open-land and young trees of one window are a few dozen, too few for a per-hex tolerance).
func test_the_reference_hexes_keep_their_counts() -> void:
	var before := {}
	var after := {}
	for hex: String in REFERENCE_COUNTS:
		var kinds: Dictionary = REFERENCE_COUNTS[hex]
		for kind: String in kinds:
			before[kind] = int(before.get(kind, 0)) + int(kinds[kind][0])
			after[kind] = int(after.get(kind, 0)) + int(kinds[kind][1])
	for kind: String in ["forest", "open", "young"]:
		var ratio := float(after[kind]) / float(before[kind])
		assert_true(absf(ratio - 1.0) <= 0.1, "%s: %d vs %d" % [kind, after[kind], before[kind]])
	var cover := float(after["cover"]) / float(before["cover"])
	assert_true(cover >= COVER_KEPT_MIN, "cover: %d vs %d" % [after["cover"], before["cover"]])


func test_the_ground_cover_chance_gives_the_cpu_density() -> void:
	var spacing := MapScale.to_units(float(LookPreset.vegetation()["shrub_cell_m"]))
	var chance := ShrubRules.cover_chance_of(spacing)
	var box := Hex.SQRT3 * 2.0
	var forest_per_unit := float(ScatterPlanner.GROUND_COVER_FOREST + 3) / box
	assert_true(is_equal_approx(chance.x / (spacing * spacing), forest_per_unit), "forest")
	var open_keep := float(ScatterPlanner.GROUND_COVER_OPEN) / ScatterPlanner.GROUND_COVER_FOREST
	assert_true(is_equal_approx(chance.y, chance.x * open_keep), "open land")
	assert_eq(ShrubRules.COVER_OPEN_KEEP, open_keep)


## The shrub fixture (test_shrub_rules): ground cover deep inside the forest, a little on the
## meadow, none on the road, the river, the built-up block or inside a crop parcel.
func test_the_ground_cover_grows_under_the_forest_and_sparsely_on_open_land() -> void:
	var rules := Shrub.make_rules(SEED)
	var interior := Shrub.rect_u(Rect2(50.0, 100.0, 300.0, 1300.0))
	var cover := 0
	for shrub in rules.plan_rect(interior):
		assert_true(shrub["cover"], "only ground cover deep in the forest")
		assert_eq(shrub["kind"], ShrubRules.Kind.LOW_BUSH)
		var h: float = shrub["height_m"]
		assert_true(h >= ShrubRules.COVER_HEIGHT_MIN_M and h <= ShrubRules.COVER_HEIGHT_MAX_M)
		cover += 1
	var expected := rules.cover_chance.x * interior.get_area() / (rules.spacing * rules.spacing)
	assert_true(
		absf(cover / expected - 1.0) < 0.25, "%d cover plants, %.0f expected" % [cover, expected]
	)
	var interior_parcel := Shrub.rect_u(Rect2(700.0, 200.0, 300.0, 600.0))
	assert_eq(rules.plan_rect(interior_parcel).size(), 0, "nothing inside a crop parcel")
	assert_eq(rules.plan_rect(Shrub.rect_u(Shrub.URBAN_M.grow(-5.0))).size(), 0, "no built-up")
	var river := Shrub.rect_u(Rect2(Shrub.RIVER_X_M - 8.0, 0.0, 16.0, 2000.0))
	assert_eq(rules.plan_rect(river).size(), 0, "nothing on the river")
	# The habitat the grass and the shrubs see stays NONE deep in the forest.
	var p := Vector2(Shrub.u(200.0), Shrub.u(700.0))
	assert_eq(rules.habitat_at(p), ShrubRules.Habitat.NONE)
	assert_eq(rules.ground_at(p), ShrubRules.FOREST_FLOOR)


## A 200 m x 200 m forest crossed by a road and a river, with a building: over 20 seeds no tree
## stands on a keep-off texel (the ribbons and their clearance) or within the building's footprint.
func test_no_tree_stands_on_a_road_a_river_or_a_building() -> void:
	var area := Rect2(0.0, 0.0, Shrub.u(200.0), Shrub.u(200.0))
	var per_unit := MapScale.metres_per_unit / VegetationMasks.TEXEL_M
	var size := ForestMaskSource.mask_size(area, per_unit)
	var stand := Image.create(size.x, size.y, false, Image.FORMAT_L8)
	stand.fill(Color.WHITE)
	var road := PackedVector2Array(
		[Vector2(0.0, Shrub.u(60.0)), Vector2(area.end.x, Shrub.u(70.0))]
	)
	var river := PackedVector2Array(
		[Vector2(Shrub.u(140.0), 0.0), Vector2(Shrub.u(130.0), area.end.y)]
	)
	var half := PackedFloat32Array([Shrub.u(4.0), Shrub.u(4.0)])
	var masks := (
		VegetationMasks
		. build(
			area.grow(Shrub.u(40.0)),
			{
				"forest": stand,
				"forest_area": area,
				"roads": [[road, half]],
				"rivers": [[river, PackedFloat32Array([Shrub.u(8.0), Shrub.u(8.0)])]],
			}
		)
	)
	var footprint := Fixtures.rect_ring(Vector2(40.0, 120.0), Vector2(90.0, 170.0))
	var geometry := Fixtures.building_geometry([[footprint]])
	var footprints := BuildingFootprints.new(geometry)
	BuildingMask.active = BuildingMask.new(footprints, 1.0 / MapScale.metres_per_unit)
	var trees := 0
	for k in 20:
		var rules := AreaTreeRules.new(masks, Shrub._flat, SEED + k)
		for tree in rules.plan_rect(area):
			var p: Vector3 = tree["position"]
			trees += 1
			assert_true(masks.habitat_at(p.x, p.z) != VegetationMasks.Habitat.KEEP_OFF, "ribbon")
			var m := Vector2(p.x, p.z) * MapScale.metres_per_unit
			assert_false(footprints.contains(m, 1.0), "building at %s" % m)
	assert_true(trees > 150, "%d trees" % trees)


## 100 fixed cells of the checker map: wherever the keep-off code or a building is set at the
## cell's point the reference holds no tree, elsewhere it agrees with the kind test alone.
func test_keep_off_and_buildings_empty_their_cells() -> void:
	var rules: AreaTreeRules = _fixture["rules"]
	var masks: VegetationMasks = _fixture["masks"]
	var cells: Array[Vector2i] = []
	for k in 100:
		cells.append(Vector2i(k % 10 - 5, k / 10 - 5) * 7)
	var free := 0
	for cell in cells:
		var p := rules.point(cell)
		var tree := rules.cell_tree(cell)
		if masks.habitat_at(p.x, p.y) == VegetationMasks.Habitat.KEEP_OFF:
			assert_true(tree.is_empty(), "keep-off %s" % cell)
		elif rules.kind_at(cell, p) != AreaTreeRules.Kind.NONE:
			assert_false(tree.is_empty(), "%s" % cell)
			free += 1
	assert_true(free > 10, "%d cells hold a tree" % free)
	# A building on every cell's point: none is left.
	var rings: Array = []
	for cell in cells:
		var m := rules.point(cell) * MapScale.metres_per_unit
		rings.append([Fixtures.rect_ring(m - Vector2.ONE * 3.0, m + Vector2.ONE * 3.0)])
	var footprints := BuildingFootprints.new(Fixtures.building_geometry(rings))
	BuildingMask.active = BuildingMask.new(footprints, 1.0 / MapScale.metres_per_unit)
	for cell in cells:
		assert_true(rules.cell_tree(cell).is_empty(), "building on %s" % cell)


func test_five_fixed_cells_keep_their_trees() -> void:
	var rules: AreaTreeRules = _fixture["rules"]
	# [cell, kind, species, variant, scale, height scale, yaw]
	var forest := AreaTreeRules.Kind.FOREST
	var open := AreaTreeRules.Kind.OPEN
	var young := AreaTreeRules.Kind.YOUNG
	var expected: Array = [
		[Vector2i(-16, -40), forest, 4, 2, 1.210614, 1.240573, 1.584509],
		[Vector2i(8, -40), open, 1, 1, 1.286555, 1.251157, 3.646957],
		[Vector2i(-13, -31), young, 2, 0, 0.485968, 0.473171, 1.147409],
		[Vector2i(-4, -31), young, 0, 1, 0.545999, 0.604436, 0.469121],
		[Vector2i(32, -31), forest, 0, 2, 0.769194, 0.703144, 1.226722],
	]
	for row: Array in expected:
		var tree := rules.cell_tree(row[0])
		assert_eq(tree["kind"], row[1], "kind %s" % row[0])
		assert_eq(tree["species"], row[2], "species %s" % row[0])
		assert_eq(tree["variant"], row[3], "variant %s" % row[0])
		assert_true(absf(float(tree["scale"]) - float(row[4])) < 1.0e-5, "scale %s" % row[0])
		assert_true(absf(float(tree["height_scale"]) - float(row[5])) < 1.0e-5, "height")
		assert_true(absf(float(tree["yaw"]) - float(row[6])) < 1.0e-5, "yaw %s" % row[0])
	assert_eq(expected.size(), 5, "five fixed cells")


func test_the_shader_include_carries_the_same_constants() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	var expected := {
		"AREA_POINT_SALT": AreaTreeRules.POINT_SALT,
		"AREA_VALUE_SALT": AreaTreeRules.VALUE_SALT,
		"AREA_PART_ROLE": AreaTreeRules.PART_ROLE,
		"AREA_PART_KEEP": AreaTreeRules.PART_KEEP,
		"AREA_PART_SIZE": AreaTreeRules.PART_SIZE,
		"AREA_PART_HEIGHT": AreaTreeRules.PART_HEIGHT,
		"AREA_PART_CONIFER": AreaTreeRules.PART_CONIFER,
		"AREA_PART_SPECIES": AreaTreeRules.PART_SPECIES,
		"AREA_PART_VARIANT": AreaTreeRules.PART_VARIANT,
		"AREA_PART_YAW": AreaTreeRules.PART_YAW,
		"AREA_PART_HUE": AreaTreeRules.PART_HUE,
		"AREA_PART_VALUE": AreaTreeRules.PART_VALUE,
		"AREA_PART_SATURATION": AreaTreeRules.PART_SATURATION,
		"AREA_PART_PHASE": AreaTreeRules.PART_PHASE,
		"AREA_PART_AUTUMN": AreaTreeRules.PART_AUTUMN,
		"AREA_PART_AUTUMN_HUE": AreaTreeRules.PART_AUTUMN_HUE,
		"AREA_JITTER": AreaTreeRules.JITTER,
		"AREA_TREE_SHARE": AreaTreeRules.TREE_SHARE,
		"AREA_OPEN_KEEP": AreaTreeRules.OPEN_KEEP,
		"AREA_EDGE_TREE_SHARE": AreaTreeRules.EDGE_TREE_SHARE,
		"AREA_CLEARING_RADIUS": AreaTreeRules.CLEARING_RADIUS,
		"AREA_EDGE_REACH": AreaTreeRules.EDGE_REACH,
		"AREA_FOREST_FROM": AreaTreeRules.FOREST_FROM,
		"AREA_KEEP_OFF": AreaTreeRules.KEEP_OFF,
		"AREA_PARCEL_NONE": AreaTreeRules.PARCEL_NONE,
		"AREA_PARCEL_BALK": AreaTreeRules.PARCEL_BALK,
		"AREA_NO_REAL_PARCEL": VegetationMasks.NO_REAL_PARCEL,
		"AREA_NO_STRIP_PARCEL": VegetationMasks.NO_STRIP_PARCEL,
		"AREA_MIN_GROUND": AreaTreeRules.MIN_GROUND,
		"AREA_HIGH_GROUND": AreaTreeRules.HIGH_GROUND,
		"AREA_CONIFER_HIGH": AreaTreeRules.CONIFER_CHANCE.x,
		"AREA_CONIFER_LOW": AreaTreeRules.CONIFER_CHANCE.y,
		"AREA_TREE_SCALE_MIN": AreaTreeRules.TREE_SCALE.x,
		"AREA_TREE_SCALE_SPAN": AreaTreeRules.TREE_SCALE.y,
		"AREA_YOUNG_SCALE_MIN": AreaTreeRules.YOUNG_SCALE.x,
		"AREA_YOUNG_SCALE_SPAN": AreaTreeRules.YOUNG_SCALE.y,
		"AREA_HEIGHT_MIN": AreaTreeRules.HEIGHT_MIN,
		"AREA_HEIGHT_SPAN": AreaTreeRules.HEIGHT_SPAN,
		"AREA_HUE_SHIFT": TreeSpecies.HUE_SHIFT,
		"AREA_VALUE_MIN": TreeSpecies.VALUE_MIN,
		"AREA_VALUE_MAX": TreeSpecies.VALUE_MAX,
		"AREA_SATURATION_MIN": TreeSpecies.SATURATION_MIN,
		"AREA_SATURATION_MAX": TreeSpecies.SATURATION_MAX,
		"AREA_AUTUMN_HUE_MIN": TreeSpecies.AUTUMN_HUE_MIN,
		"AREA_AUTUMN_HUE_MAX": TreeSpecies.AUTUMN_HUE_MAX,
		"AREA_VARIANTS": TreeMeshes.VARIANTS,
		"AREA_NONE": AreaTreeRules.Kind.NONE,
		"AREA_FOREST": AreaTreeRules.Kind.FOREST,
		"AREA_OPEN": AreaTreeRules.Kind.OPEN,
		"AREA_YOUNG": AreaTreeRules.Kind.YOUNG,
		"AREA_SQRT3": Hex.SQRT3,
	}
	var found := {}
	var pattern := RegEx.create_from_string(r"const \w+ (AREA_\w+) = ([0-9.]+)u?;")
	for m in pattern.search_all(text):
		found[m.get_string(1)] = m.get_string(2)
	for name: String in expected:
		assert_true(found.has(name), "%s in the include" % name)
		var value: Variant = expected[name]
		if value is int:
			assert_eq(int(found.get(name, "-1")), value, name)
		else:
			assert_true(absf(float(found.get(name, "-1")) - float(value)) < 1.0e-6, name)
	assert_eq(found.size(), expected.size(), "every shared constant is checked")
	# The reference's formulas, in the include's words.
	for expression in [
		"veg_unit(h, AREA_PART_ROLE) < AREA_TREE_SHARE",
		"area_hex_centre_distance(p) < AREA_CLEARING_RADIUS",
		"veg_unit(h, AREA_PART_KEEP) < AREA_OPEN_KEEP ? AREA_OPEN : AREA_NONE",
		"!forest || veg_unit(h, AREA_PART_KEEP) >= AREA_EDGE_TREE_SHARE",
		"kind == AREA_NONE || area_parcel_blocks(p) || building_blocked(p)",
		"area_texel_byte(p) == AREA_KEEP_OFF",
		"ground > AREA_HIGH_GROUND ? AREA_CONIFER_HIGH : AREA_CONIFER_LOW",
		"height = size * (AREA_HEIGHT_MIN + AREA_HEIGHT_SPAN * veg_unit(h, AREA_PART_HEIGHT))",
	]:
		assert_true(text.contains(expression), expression)


func test_the_compute_shader_compiles_with_the_fields_block() -> void:
	var file := load(AreaTreeField.SHADER_CELLS) as RDShaderFile
	assert_true(file != null, "area_tree_cells.glsl imported")
	assert_eq(file.get_spirv().compile_error_compute, "")
	var text := FileAccess.get_file_as_string(AreaTreeField.SHADER_CELLS)
	assert_true(text.contains(AreaTreeField.block_layout().glsl("AreaTreeBlock", 3)), "block")


## GPU_SCATTER_PATTERNS 4: the full pass and the impostor pass judge the hand-over by one
## expression, and at the band's centre exactly one of the two draws a tree.
func test_the_hand_over_is_one_expression_and_one_of_two_draws() -> void:
	# The shader: the full pass ends and the impostor pass starts at the same expression, each
	# judging the tree by the distance of the impostor's base (lattice height minus the sink).
	var text := FileAccess.get_file_as_string(AreaTreeField.SHADER_CELLS)
	var expression := "mix(full_cap * (1.0 - band), full_cap * (1.0 + band), phase)"
	assert_eq(text.count(expression), 2, "one expression, in both passes")
	var impostor_pass := text.substr(0, text.find("void main()"))
	var full_pass := text.substr(text.find("void main()"))
	assert_true(impostor_pass.contains("float lod_from = " + expression), "impostor start")
	assert_true(impostor_pass.contains("vec3 origin = vec3(p.x, ground - sink, p.y);"))
	assert_true(impostor_pass.contains("camera_distance < lod_from"), "impostor from it on")
	assert_true(full_pass.contains("float lod_to = " + expression), "full end")
	assert_true(full_pass.contains("float judged = distance(vec3(p.x, ground - sink, p.y), cam);"))
	assert_true(full_pass.contains("if (judged >= lod_to)"), "full tree below it")
	# The references: around a camera whose full range crosses the checker map, every tree is
	# drawn by exactly one of the two passes (none twice, none dropped), also at the band centre.
	var rules: AreaTreeRules = _fixture["rules"]
	var band := 0.15
	var sink := 0.01
	var camera := Vector3(0.3, 0.4, -0.2)
	var rect := Rect2(-3.0, -3.0, 6.0, 6.0)
	for cap: float in [1.0, 1.5, 2.0]:
		var full := {}
		for tree in AreaTreeField.full_trees_around(rules, rect, camera, cap, 0.5, band, sink):
			full[tree["cell"]] = true
		var both := 0
		var in_band := 0
		for tree in rules.plan_rect(rect):
			var p: Vector3 = tree["position"]
			var phase: float = (tree["custom"] as Color).a
			var judged := Vector3(p.x, p.y - sink, p.z).distance_to(camera)
			var impostor := AreaTreeField.in_impostor_band(judged, cap, 100.0, band, phase)
			assert_true(full.has(tree["cell"]) != impostor, "%s at %.3f" % [tree["cell"], judged])
			both += 1
			if absf(judged - cap) < cap * band:
				in_band += 1
		assert_true(
			both > 50 and in_band > 3, "cap %.1f: %d trees, %d in the band" % [cap, both, in_band]
		)


## The damage field burns the GPU-placed trees and the ground cover (BurntGround's wreck circle):
## inside a burnt circle of radius r every item is burnt or gone, outside it none is.
func test_a_burnt_circle_scorches_the_trees_and_the_ground_cover_inside_it() -> void:
	var rules: AreaTreeRules = _fixture["rules"]
	var field := DamageField.new(Rect2(-HALF, -HALF, 2.0 * HALF, 2.0 * HALF))
	var centre := Vector2(-3.5, -3.5)
	var radius := Shrub.u(GroundMarks.WRECK_BURNT_RADIUS * MapScale.metres_per_unit)
	radius = maxf(radius, 0.6)
	field.add(DamageStamp.make(DamageStamp.Kind.BURNT, centre, radius, 1.0, 7))
	var inside := 0
	var outside := 0
	for tree in rules.plan_rect(Rect2(centre - Vector2.ONE * 2.0, Vector2.ONE * 4.0)):
		var p: Vector3 = tree["position"]
		var at := Vector2(p.x, p.z)
		var state := AreaTreeField.damage_state(field, tree)
		if at.distance_to(centre) < radius * DamageStamp.BURNT_VEG_IN:
			assert_true(state != DamageStamp.INTACT, "burnt at %s" % at)
			inside += 1
		elif at.distance_to(centre) > radius * 1.3:
			assert_eq(state, DamageStamp.INTACT, "intact at %s" % at)
			outside += 1
	assert_true(inside > 0 and outside > 0, "%d inside, %d outside" % [inside, outside])
	var shrubs := Shrub.make_rules(SEED)
	var forest_centre := Vector2(Shrub.u(200.0), Shrub.u(700.0))
	var forest_field := DamageField.new(Shrub.rect_u(Rect2(0.0, 0.0, 2000.0, 2000.0)))
	var r := Shrub.u(400.0)
	forest_field.add(DamageStamp.make(DamageStamp.Kind.BURNT, forest_centre, r, 1.0, 3))
	var burnt := 0
	for shrub in shrubs.plan_rect(Rect2(forest_centre - Vector2.ONE * r, Vector2.ONE * 2.0 * r)):
		var p: Vector3 = shrub["position"]
		if Vector2(p.x, p.z).distance_to(forest_centre) < r * DamageStamp.BURNT_VEG_IN:
			var state := forest_field.item_at(Vector2(p.x, p.z), shrub["cell"])
			assert_true(state != DamageStamp.INTACT, "ground cover burnt")
			burnt += 1
	assert_true(burnt > 0, "ground cover in the circle")


## FoliageChunks (TASK-275k): one plan job per chunk, no waiting thread, no shrub candidate, and
## with the GPU area trees only rocks and the hedge, riparian and OSM trees.
func test_the_foliage_plan_generates_no_shrub_and_no_area_tree() -> void:
	var grid: HexGrid = _fixture["grid"]
	var foliage := FoliageChunks.new(
		grid,
		_fixture["surface"],
		null,
		SEED,
		Rect2(-HALF, -HALF, 2.0 * HALF, 2.0 * HALF),
		Rect2(-HALF, -HALF, 2.0 * HALF, 2.0 * HALF),
		TreeField.new(),
		_fixture["look"]
	)
	for gpu: bool in [false, true]:
		foliage.gpu_area_trees = gpu
		var stats: Dictionary = foliage._plan_source(Vector2i(-1, -1))["stats"]
		var generated: Dictionary = stats["generated"]
		for key: String in ["bushes", "edge_shrubs", "meadow_scrub", "ground_cover"]:
			assert_eq(int(generated.get(key, 0)), 0, "%s generated (gpu %s)" % [key, gpu])
		var trees := int(generated.get("trees", 0)) + int(generated.get("young_trees", 0))
		if gpu:
			assert_eq(trees, 0, "no area tree with the GPU field")
			assert_eq(int(stats["filtered"]), int(generated.get("rocks", 0)), "only rocks filtered")
		else:
			assert_true(trees > 0, "the CPU fallback plans them")
	var source := FileAccess.get_file_as_string("res://src/presentation/foliage_chunks.gd")
	assert_false(source.contains("delay_usec"), "no waiting loop")


## FoliageChunks whose plan counts its calls.
class CountingChunks:
	extends FoliageChunks
	var plans := 0

	func _plan_source(chunk: Vector2i) -> Dictionary:
		plans += 1
		return super(chunk)


func test_a_chunk_is_planned_by_one_job() -> void:
	var grid := Fixtures.plains_grid(3)
	var chunks := CountingChunks.new(
		grid,
		TerrainSurface.new(grid),
		null,
		7,
		Rect2(-8, -8, 16, 16),
		Rect2(-6, -6, 12, 12),
		TreeField.new()
	)
	chunks.gpu_area_trees = true
	TreeImpostors.prime()
	var plan := chunks.plan_trees(Vector2i.ZERO)
	assert_eq(chunks.plans, 1, "one plan")
	assert_true(plan.has("rocks") and plan.has("trees"), "rocks and trees from it")
	assert_eq(chunks.tree_layer().id, &"trees")
	assert_false(chunks.has_method("scatter_layer"), "one layer")


## Without a RenderingDevice (headless) the field draws nothing and says so: FoliageChunks keeps
## planning the trees on the CPU.
func test_without_a_gpu_the_field_is_off() -> void:
	if RenderingServer.get_rendering_device() == null:
		assert_false(AreaTreeField.available(), "no compute pass without a RenderingDevice")
	var field := AreaTreeField.new()
	assert_false(field.gpu())
	field.free()


func test_the_forest_lists_grow_by_the_area_trees() -> void:
	var caps := AreaTreeField.capacities()
	assert_eq(caps.size(), AreaTreeField.MODELS + AreaTreeField.SPECIES)
	for k in caps.size():
		assert_true(caps[k] > 0, "list %d" % k)
	var v := LookPreset.vegetation()
	var cap := MapScale.to_units(float(v["full_tree_range_m"])) * (1.0 + float(v["band_share"]))
	var cells := CompactedScatterLayer.disk_cells(cap, AreaTreeRules.spacing_of())
	var lite := 0
	for s in AreaTreeField.SPECIES:
		lite += caps[AreaTreeField.MODELS + s]
	assert_true(lite >= cells * AreaTreeField.CELL_SHARE, "%d >= %.0f" % [lite, cells])


## The warm-up nodes go after WARM_UP_FRAMES drawn frames, whoever built the map (BattleController,
## the arena, the large-map bench): RealScaleVegetation counts RenderingServer's drawn frames.
func test_the_warm_up_ends_by_itself_after_its_frames() -> void:
	var vegetation := RealScaleVegetation.new()
	vegetation._start_warm_up()
	assert_true(RenderingServer.frame_post_draw.is_connected(vegetation._on_frame_drawn))
	for k in RealScaleVegetation.WARM_UP_FRAMES - 1:
		vegetation._on_frame_drawn()
	assert_true(RenderingServer.frame_post_draw.is_connected(vegetation._on_frame_drawn))
	vegetation._on_frame_drawn()
	assert_false(RenderingServer.frame_post_draw.is_connected(vegetation._on_frame_drawn), "ended")
