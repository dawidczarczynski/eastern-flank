extends TestCase
## Every placing layer keeps off the buildings (TASK-195b): the densest part of the Suwalki battle
## village, moved onto each layer's fixture, removes the items of the layer's GDScript reference
## (the twin of its shader) or CPU plan that stand within footprint + 1 m, and leaves every item
## farther than footprint + 2 m as it was (the mask only removes).

const Fixtures := preload("res://tests/fixtures.gd")
const Shrub := preload("res://tests/unit/test_shrub_rules.gd")
const Grass := preload("res://tests/unit/test_grass_rules.gd")
const Crop := preload("res://tests/unit/test_crop_plant_rules.gd")
const CropFar := preload("res://tests/unit/test_crop_far_rules.gd")
const SEED := 20240518
## Geometry fields a footprint index reads (copied into the moved village).
const FIELDS: Array[String] = [
	"ids",
	"types",
	"flags",
	"levels",
	"materials",
	"roof_shapes",
	"roof_materials",
	"heights_dm",
	"roof_colours",
	"ring_counts",
	"ring_sizes",
]

static var _geometry: BuildingGeometry
## The village building with the most neighbours within 40 m (metres, grid frame).
static var _centre := Vector2.ZERO
## The village's buildings (indices), the only ones moved.
static var _village: PackedInt32Array


func before_all() -> void:
	MapScale.reset()
	_geometry = ImportedMap.find(Scenario.SUWALKI_MAP_ID).to_grid().buildings()
	var footprints := BuildingFootprints.new(_geometry)
	_village = footprints.in_rect(Fixtures.suwalki_village_m(), 0.0)
	var best := -1
	for i in _village:
		var a := footprints.anchor(i)
		var n := footprints.in_rect(Rect2(a - Vector2.ONE * 40.0, Vector2.ONE * 80.0), 0.0).size()
		if n > best:
			best = n
			_centre = a


func after_all() -> void:
	_geometry = null
	BuildingMask.active = null
	MapScale.reset()


func after_each() -> void:
	BuildingMask.active = null
	LookPreset.reset()
	VisualScale.reset()
	MapScale.reset()


## The village alone, moved so `_centre` lies at `at_m` (metres): its footprints.
static func _moved(at_m: Vector2) -> BuildingFootprints:
	var g := BuildingGeometry.new()
	var offset := at_m - _centre
	var counts := PackedInt32Array()
	var sizes := PackedInt32Array()
	var points := PackedVector2Array()
	var values := {}
	for f in FIELDS:
		values[f] = []
	var footprints := BuildingFootprints.new(_geometry)
	for i in _village:
		for f in FIELDS:
			if f != "ring_counts" and f != "ring_sizes":
				values[f].append(_geometry.get(f)[i])
		var rings := footprints.rings(i)
		counts.append(rings.size())
		for ring in rings:
			sizes.append(ring.size())
			for p in ring:
				points.append(p + offset)
	for f in FIELDS:
		if f != "ring_counts" and f != "ring_sizes":
			var packed: Variant = _geometry.get(f).duplicate()
			packed.resize(0)
			for v: Variant in values[f]:
				packed.append(v)
			g.set(f, packed)
	g.ring_counts = counts
	g.ring_sizes = sizes
	g.points = points
	return BuildingFootprints.new(g)


## Activates the mask of the village moved to `at_m` (metres).
static func _activate(at_m: Vector2) -> BuildingFootprints:
	var footprints := _moved(at_m)
	BuildingMask.active = BuildingMask.new(footprints, 1.0 / MapScale.metres_per_unit)
	return footprints


## Checks one layer: `make` (Callable() -> Array of items) planned without and with the mask,
## `metres_of` (Callable(item) -> Vector2, metres). Returns the removed count.
func _check_layer(label: String, make: Callable, metres_of: Callable, at_m: Vector2) -> int:
	BuildingMask.active = null
	var without: Array = make.call()
	var footprints := _activate(at_m)
	var with: Array = make.call()
	BuildingMask.active = null
	var kept := {}
	for item: Variant in with:
		kept[var_to_str(item)] = true
		var p: Vector2 = metres_of.call(item)
		assert_false(footprints.contains(p, 1.0), "%s: an item within 1 m at %s" % [label, p])
	var near := 0
	for item: Variant in without:
		var p: Vector2 = metres_of.call(item)
		var key := var_to_str(item)
		if footprints.contains(p, 1.0):
			near += 1
		if not footprints.contains(p, 2.0):
			assert_true(kept.has(key), "%s: an item beyond 2 m removed at %s" % [label, p])
	assert_true(with.size() <= without.size(), label)
	var removed := without.size() - with.size()
	assert_true(near > 0, "%s: the window has items on the buildings" % label)
	assert_true(removed >= near, "%s: %d removed, %d near" % [label, removed, near])
	print("  %s: %d items, %d removed (%d within 1 m)" % [label, without.size(), removed, near])
	return removed


## A rect of `side` metres around `at_m`.
static func _around(at_m: Vector2, side: float) -> Rect2:
	return Rect2(at_m - Vector2.ONE * side * 0.5, Vector2.ONE * side)


static func _xz_m(item: Dictionary) -> Vector2:
	var p: Vector3 = item["position"]
	return Vector2(p.x, p.z) * MapScale.metres_per_unit


static func _plane_m(item: Dictionary) -> Vector2:
	return item["position"]


func test_grass_keeps_off_the_buildings() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	LookPreset.apply(&"muted_summer")
	var rules := Grass.make_rules(SEED, Shrub._flat)
	var at := Grass.MEADOW_M.get_center()
	var make := func() -> Array: return Grass.clumps_in(rules, _around(at, 36.0))
	_check_layer("grass", make, _xz_m, at)


func test_shrubs_keep_off_the_buildings() -> void:
	var rules := Shrub.make_rules(SEED)
	var at := Shrub.HEATH_M.get_center()
	var make := func() -> Array:
		var result: Array = []
		var cells := VegetationHash.cells_of(Shrub.rect_u(_around(at, 200.0)), rules.spacing)
		for j in range(cells.position.y, cells.end.y):
			for i in range(cells.position.x, cells.end.x):
				var shrub := rules.cell_shrub(Vector2i(i, j))
				if not shrub.is_empty():
					result.append(shrub)
		return result
	_check_layer("shrubs", make, _xz_m, at)


func test_crops_near_and_far_keep_off_the_buildings() -> void:
	var near := Crop._make_rules(Crop.SEED)
	var at := Shrub.PARCELS_M.get_center()
	var segments := func() -> Array: return Crop.segments_in(near, _around(at, 60.0))
	_check_layer("crop segments", segments, _plane_m, at)
	var far := CropFarRules.new(near, LookPreset.vegetation())
	var cards := func() -> Array: return CropFar.cards_in(far, _around(at, 240.0))
	_check_layer("crop cards", cards, _plane_m, at)


func test_tree_lines_keep_off_the_buildings() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var lines := TreeLines.new(SEED, Shrub._flat)
	var at := Vector2(1000.0, 1000.0)
	var runs: Array[PackedVector2Array] = []
	for k in 9:
		var z := at.y - 160.0 + 40.0 * k
		runs.append(PackedVector2Array([Vector2(at.x - 200.0, z), Vector2(at.x + 200.0, z)]))
	lines.add_runs(runs, TreeLines.Kind.HEDGE)
	var make := func() -> Array:
		var result: Array = []
		for piece in lines.piece_count():
			for slot in int(lines.pieces[piece].w):
				var tree := lines.slot_tree(piece, slot)
				if not tree.is_empty():
					result.append(tree)
		return result
	_check_layer("tree lines", make, _xz_m, at)


func test_the_forest_keeps_off_the_buildings() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var grid := Fixtures.plains_grid(3)
	for c in grid.coords():
		grid.set_terrain(c, Terrain.Type.FOREST)
	var fill := ForestFill.new(grid, Shrub._flat, SEED, Rect2(-4.0, -4.0, 8.0, 8.0))
	var rect := Shrub.rect_u(_around(Vector2.ZERO, 120.0))
	var make := func() -> Array: return fill.plan_rect(rect)
	_check_layer("forest", make, _xz_m, Vector2.ZERO)


func test_the_cpu_planners_keep_off_the_buildings() -> void:
	var grid := Fixtures.plains_grid(5)
	var surface := TerrainSurface.new(grid)
	var grass := func() -> Array:
		return GrassPlanner.plan_chunk(Vector2i.ZERO, grid, surface, SEED, 1.0)
	var chunk_m := Vector2.ONE * GrassPlanner.CHUNK_SIZE * 0.5 * MapScale.metres_per_unit
	_check_layer("grass planner", grass, _xz_m, chunk_m)
	var forest := Fixtures.plains_grid(3)
	for c in forest.coords():
		forest.set_terrain(c, Terrain.Type.FOREST)
	var scatter := func() -> Array:
		var plan := ScatterPlanner.plan(forest, TerrainSurface.new(forest), SEED)
		var items: Array = []
		for key: String in plan:
			items.append_array(plan[key])
		return items
	_check_layer("scatter planner", scatter, _xz_m, Vector2.ZERO)


func test_road_furniture_drops_the_items_by_a_wall() -> void:
	var rules := RoadFurnitureRules.load_default()
	var footprints := _activate(Vector2.ZERO)
	var line := ScatterPolyline.packed(
		PackedVector2Array([Vector2(-150.0, 0.0), Vector2(150.0, 0.0)])
	)
	var blocked := 0
	for row in 41:
		var offset := -60.0 + 3.0 * row
		var slice := {
			"kind": RoadFurnitureRules.Kind.DELINEATOR,
			"run": row,
			"cell0": 0,
			"s_first": 0.0,
			"step": 0.5,
			"count": 600,
			"jitter_m": 0.0,
			"side": 1,
			"offset_m": offset,
		}
		var salt := RoadFurnitureItems.salt_of(rules, RoadFurnitureRules.Kind.DELINEATOR)
		for k in 600:
			var item := RoadFurnitureItems.item(slice, line, k, 7, salt)
			var p: Vector2 = item["position"]
			if footprints.contains(p, 1.0):
				assert_true(item["blocked"], "an item within 1 m at %s" % p)
			elif not footprints.contains(p, 2.0):
				assert_false(item["blocked"], "an item beyond 2 m at %s" % p)
			blocked += int(item["blocked"])
	BuildingMask.active = null
	assert_true(blocked > 100, "%d blocked" % blocked)
