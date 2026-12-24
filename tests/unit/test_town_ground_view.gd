extends TestCase
## The town ground in a built MapView (TASK-274e): on every quality and with or without worker
## threads no parcel lies on the hard classes, and where plants are drawn none grows there.

const Fixtures := preload("res://tests/fixtures.gd")
## Stripes of 32 m, west to east over the 256 m of the block: hard and green classes in turn.
const STRIPES: Array[int] = [1, 5, 2, 6, 3, 7, 4, 8]
const CORNER_M := Vector2(-128, -128)

## Without plants (the LOW quality), and with them: masks made on workers / by ShrubField itself.
static var _bare: MapView
static var _threaded: MapView
static var _unthreaded: MapView


## A theatre whose only data is one block of town ground.
class OneBlock:
	extends TheatreMargin

	func town_ground() -> TownGround:
		var classes := PackedByteArray()
		for i in TownData.CLASS_BYTES:
			classes.append(STRIPES[(i % TownData.BLOCK_CELLS) / 8])
		var ground := TownGround.new()
		ground._origin = CORNER_M
		ground._classes[Vector2i.ZERO] = classes
		return ground


func before_all() -> void:
	_bare = _build(false, true)
	_threaded = _build(true, true)
	_unthreaded = _build(true, false)


func after_all() -> void:
	for view: MapView in [_bare, _threaded, _unthreaded]:
		view.free()
	_bare = null
	_threaded = null
	_unthreaded = null
	VisualScale.reset()
	MapScale.reset()


## One hex ring with fields round the block of town ground in the middle (open land further out:
## the parcel bake stays short).
static func _build(foliage: bool, threads: bool) -> MapView:
	var view := MapView.new()
	view._ready()
	view.quality = GraphicsQuality.features(GraphicsQuality.Level.LOW)
	view.quality["foliage"] = foliage
	view.threads = threads
	var cells := PackedByteArray()
	cells.resize(80 * 80)
	cells.fill(LandCover.Kind.OPEN)
	for y in range(28, 52):
		for x in range(28, 52):
			cells[y * 80 + x] = LandCover.Kind.FIELD
	view.land_cover = LandCover.from_cells(cells, 80, 80, Vector2(-4, -4), 0.1)
	view.theatre = OneBlock.new()
	view.theatre.continues_rasters = false
	view.theatre.layer = TacticalLayer.from_grid(HexGrid.new(), 1, 1, 250.0, 0.0, 0.0, 16)
	view.build(Fixtures.plains_grid(1))
	return view


## The points of the block in metres, off the borders of the stripes: [point, class].
func _points() -> Array:
	var out := []
	for i in STRIPES.size():
		for k in 40:
			var at := Vector2(i * 32.0 + 8.0 + fposmod(k * 5.3, 16.0), 4.0 + k * 6.2)
			out.append([CORNER_M + at, STRIPES[i]])
	return out


func _check_parcels(view: MapView) -> void:
	assert_true(view.town_ground != null, "the town ground of the theatre is drawn")
	var fields := 0
	for entry: Array in _points():
		var p: Vector2 = entry[0]
		var kind := view._parcels.kind_at_metres(p.x, p.y)
		if TownLookSettings.is_hard(entry[1]):
			assert_eq(kind, FieldParcels.Kind.NONE, "class %d at %s" % [entry[1], p])
		elif kind != FieldParcels.Kind.NONE:
			fields += 1
	assert_true(fields > 80, "the green classes keep their parcels (%d of 160)" % fields)


func _check_plants(view: MapView) -> void:
	var masks := view._vegetation.shrubs.masks
	var free := 0
	for entry: Array in _points():
		var p: Vector2 = entry[0] / MapScale.metres_per_unit
		var kept_off := masks.habitat_at(p.x, p.y) == VegetationMasks.Habitat.KEEP_OFF
		if TownLookSettings.is_hard(entry[1]):
			assert_true(kept_off, "class %d at %s" % [entry[1], entry[0]])
		elif not kept_off:
			free += 1
	assert_true(free > 80, "the green classes keep their plants (%d of 160)" % free)


func test_parcels_leave_the_hard_ground_without_plants() -> void:
	assert_true(_bare._vegetation.shrubs.masks == null, "a build without plant masks")
	_check_parcels(_bare)


func test_parcels_leave_the_hard_ground_with_plants() -> void:
	_check_parcels(_threaded)
	_check_parcels(_unthreaded)


func test_no_plant_grows_on_the_hard_ground_of_a_built_map() -> void:
	_check_plants(_threaded)
	_check_plants(_unthreaded)
