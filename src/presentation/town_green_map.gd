class_name TownGreenMap
extends RefCounted
## Where the plants of the towns may grow (TASK-274c): per 4 m cell of the town ground
## (TownGroundMap, ADR 0048) the habitat that TownGreenRules makes of its class, zone and polygon,
## and a keep-off level round footprints and paving. The compute passes read the same four byte
## textures (assets/shaders/town_green.gdshaderinc, the GLSL twin of `habitat` and `keep`).
##
## Outside the town ground nothing changes: a cell without a class has a habitat only inside a park,
## cemetery or scrub polygon, and the plants of the open country read none of this.
##
## Made on a worker thread (`make`), read-only after it.

const CELL_M := TownData.CELL_M
## A cell is kept off when its centre is nearer than the clearance plus half its diagonal, so no
## point of a free cell is too near.
const PAD_M := CELL_M * 0.70711
const PLACE := TownGreenRules.Place
const KEEP := TownGreenRules.Keep
const HARD_FIRST := 1
const HARD_LAST := TownLookSettings.HARD_LAST
## `houses`: a footprint within thuja_house_m, within garden_house_m.
const BY_HOUSE := 2
const NEAR_HOUSE := 1

## Fields of a compute pass's block (Std430Block) that includes town_green.gdshaderinc.
const BLOCK_FIELDS: Array = [
	[&"town_on", "bool"],
	[&"town_origin", "vec2"],
	[&"town_per_unit", "float"],
	[&"town_habitat_by_zone", "int", 27],
	[&"town_habitat_by_place", "int", 7],
	[&"town_open_by_zone", "int", 9],
	[&"town_field_edge", "float"],
]

## The samplers of the include, in the order of the passes' last bindings.
const TEXTURES: Array[StringName] = [
	&"town_classes", &"town_zones", &"town_places", &"town_keep_map", &"town_houses"
]

## The green of the battle being drawn (MapView; null: none): what the CPU tree planners ask
## through `paved`.
static var active: TownGreenMap

var rules: TownGreenRules
var ground: TownGroundMap
## World units: the north-west corner; cells per unit.
var origin := Vector2.ZERO
var per_unit := 1.0
var size := Vector2i.ZERO
var _classes := PackedByteArray()
var _zones := PackedByteArray()
var _zone_size := Vector2i.ZERO
var _places := PackedByteArray()
var _keep := PackedByteArray()
var _houses := PackedByteArray()
var _textures := {}
## What is really paved (null: nothing), and the index it reads (TownPaving.prepare_base).
var _paving: TownPaving
var _index: RoadRibbonChunks


## The green of `town` with the polygons of its areas. `paving`: {"roads": RoadGeometry, "courses":
## Array[PackedVector2Array] metres, "widths": RoadDrawnWidths, "rails": Array of [line,
## half, box]} (empty: none); `footprints` null: none. `gpu`: whether MaskSegmentPainter may use its
## device; without it only the paved ground of the towns is painted (nothing else reads the levels
## then) unless `whole`. `houses` false: the caller adds the houses (make_houses, use_houses).
static func make(
	town: TownGroundMap,
	footprints: BuildingFootprints,
	paving := {},
	gpu := false,
	whole := false,
	table: TownGreenRules = null,
	houses := true
) -> TownGreenMap:
	if town == null or town.ground == null:
		return null
	var out := TownGreenMap.new()
	out.rules = table if table != null else TownGreenRules.shipped()
	out.ground = town
	out.origin = town.origin
	out.per_unit = town.metres_per_unit / CELL_M
	out.size = town.size()
	out._classes = town.bytes()
	out._make_zones()
	out._make_places()
	out._make_keep(footprints, paving, gpu, gpu or whole)
	out._houses.resize(out.size.x * out.size.y)
	if houses:
		out.use_houses(out.make_houses(footprints, gpu, gpu or whole))
	return out


## Asks `paving` over the roads of `index` in `paved`.
func use_paving(paving: TownPaving, index: RoadRibbonChunks) -> void:
	_paving = paving
	_index = index


## Whether world point (x, z) is on a sidewalk, bay, cycle or park path or a row of a car park: no
## tree of any layer stands there. False without town ground. Any thread. The byte maps only say
## where it is worth a look (the room a street may take, hard ground); TownPaving knows what is
## drawn.
static func paved(x: float, z: float) -> bool:
	return active != null and active.on_paving(x, z)


## `paved` of this map.
func on_paving(x: float, z: float) -> bool:
	if _paving == null:
		return false
	var at := cell_of(Vector2(x, z))
	if at < 0:
		return false
	var hard := _classes[at]
	if _keep[at] < KEEP.PLANTS and (hard < HARD_FIRST or hard > HARD_LAST):
		return false
	_paving.prepare_base(_index)
	return _paving.paved_at(Vector2(x, z) * ground.metres_per_unit)


## Keeps the plants of the open country off `strips` ([from, to, half width], metres) in the
## villages (TownStreetGreen.walks). Main thread, before the first pass.
func pave(strips: Array) -> void:
	if strips.is_empty():
		return
	var painter := MaskSegmentPainter.new(Rect2(origin, Vector2(size) / per_unit), per_unit, size)
	var to_units := 1.0 / ground.metres_per_unit
	for strip: Array in strips:
		# A cell is off when its centre is within half a cell of the strip.
		var reach := (float(strip[2]) + CELL_M * 0.5) * to_units
		painter.add_segment(
			strip[0] * to_units, strip[1] * to_units, reach, KEEP.PAVED, reach, KEEP.PAVED
		)
	_keep = painter.paint(_keep, false)
	if _textures.has(&"town_keep_map"):
		(_textures[&"town_keep_map"] as ImageTexture).update(
			Image.create_from_data(size.x, size.y, false, Image.FORMAT_R8, _keep)
		)


## Index of the cell of world point `p`; -1 outside.
func cell_of(p: Vector2) -> int:
	var c := Vector2i(((p - origin) * per_unit).floor())
	if c.x < 0 or c.y < 0 or c.x >= size.x or c.y >= size.y:
		return -1
	return c.y * size.x + c.x


## TownGreenRules.Habitat at a cell (cell_of); a garden only near a house. Twin of town_habitat.
func habitat(at: int) -> int:
	var found := rules.habitat(zone(at), _classes[at], _places[at])
	var garden := found == TownGreenRules.Habitat.GARDEN
	return TownGreenRules.Habitat.NONE if garden and _houses[at] == 0 else found


## 0, NEAR_HOUSE or BY_HOUSE. Twin of town_house.
func house(at: int) -> int:
	return _houses[at]


## Whether the town's own plants take the place of the open country's at a cell: town ground
## outside the villages. Twin of town_takes.
func takes(at: int) -> bool:
	return _classes[at] != 0 and rules.open_by_zone[zone(at)] == 0


## Whether `on_field` (Callable(p) -> bool) holds at world point `p` or field_edge_m to a side of
## it: the land cover that tells a yard from a field is coarser than the drawn edge. Twin of the
## shaders' town_by_field.
func by_field(p: Vector2, on_field: Callable) -> bool:
	var edge := rules.field_edge_m / ground.metres_per_unit
	for step: Vector2 in [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		if on_field.call(p + step * edge):
			return true
	return false


func ground_class(at: int) -> int:
	return _classes[at]


func zone(at: int) -> int:
	var step := TownData.BLOCK_CELLS / TownData.BLOCK_ZONES
	@warning_ignore("integer_division")
	var row := (at / size.x) / step
	@warning_ignore("integer_division")
	return _zones[row * _zone_size.x + (at % size.x) / step]


func place(at: int) -> int:
	return _places[at]


## TownGreenRules.Keep at a cell. Twin of town_keep.
func keep(at: int) -> int:
	return _keep[at]


## The most cells that may carry each habitat (a bound for list capacities).
func habitat_bound() -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(TownGreenRules.Habitat.size())
	var town := ground.ground
	var cells_per_zone := TownData.CLASS_BYTES / (TownData.BLOCK_ZONES * TownData.BLOCK_ZONES)
	for block in town.blocks():
		var classes := town.block_classes(block)
		var zones := town.block_zones(block)
		if zones.is_empty():
			continue
		for soft in TownGreenRules.SOFT_COUNT:
			var cells := classes.count(TownGreenRules.SOFT_FIRST + soft)
			if cells == 0:
				continue
			var share := {}
			for zone_id in TownGroundRules.Zone.size():
				var n := zones.count(zone_id)
				if n > 0:
					var h := rules.habitat_by_zone[zone_id * TownGreenRules.SOFT_COUNT + soft]
					share[h] = int(share.get(h, 0)) + n
			for h: int in share:
				out[h] += mini(cells, int(share[h]) * cells_per_zone)
	for k in PLACE.size():
		var h := rules.habitat_by_place[k]
		if h != TownGreenRules.BY_ZONE:
			out[h] += _places.count(k)
	return out


func _make_zones() -> void:
	var town := ground.ground
	var side := TownData.BLOCK_ZONES
	@warning_ignore("integer_division")
	var cells_per_zone := TownData.BLOCK_CELLS / side
	_zone_size = (size + Vector2i.ONE * (cells_per_zone - 1)) / cells_per_zone
	var image := Image.create_empty(_zone_size.x, _zone_size.y, false, Image.FORMAT_R8)
	var corner := origin * ground.metres_per_unit
	for block in town.blocks():
		var zones := town.block_zones(block)
		if zones.is_empty():
			continue
		var part := Image.create_from_data(side, side, false, Image.FORMAT_R8, zones)
		var at := (town.block_rect(block).position - corner) / TownData.ZONE_M
		image.blit_rect(part, Rect2i(0, 0, side, side), Vector2i(at.round()))
	_zones = image.get_data()


## Scanline fill of the polygons by cell centre, large areas first (a playground in a park wins).
func _make_places() -> void:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	var places := rules.places()
	var found: Array = []
	for area in ground.ground.areas():
		if places[area.kind] != PLACE.DEFAULT:
			found.append([TownParking.area_m2(area), area])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var corner := origin * ground.metres_per_unit
	for entry: Array in found:
		var area: TownArea = entry[1]
		var code := Color8(places[area.kind], 0, 0)
		var box := area.bounds()
		var top := maxi(floori((box.position.y - corner.y) / CELL_M), 0)
		var end := mini(ceili((box.end.y - corner.y) / CELL_M), size.y)
		for row in range(top, end):
			var y := corner.y + (row + 0.5) * CELL_M
			var cuts := crossings(area.rings, y)
			for k in range(0, cuts.size() - 1, 2):
				var from := maxi(ceili((cuts[k] - corner.x) / CELL_M - 0.5), 0)
				var to := mini(ceili((cuts[k + 1] - corner.x) / CELL_M - 0.5), size.x)
				if to > from:
					image.fill_rect(Rect2i(from, row, to - from, 1), code)
	_places = image.get_data()


## Where the horizontal at `y` crosses the edges of `rings`, ascending (even-odd: inside between
## entries 2 k and 2 k + 1).
static func crossings(rings: Array[PackedVector2Array], y: float) -> PackedFloat32Array:
	var cuts := PackedFloat32Array()
	for ring in rings:
		var b := ring[ring.size() - 1]
		for a in ring:
			if (a.y > y) != (b.y > y):
				cuts.append(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x))
			b = a
	cuts.sort()
	return cuts


func _make_keep(footprints: BuildingFootprints, paving: Dictionary, gpu: bool, whole: bool) -> void:
	_keep.resize(size.x * size.y)
	var box := Rect2(origin, Vector2(size) / per_unit)
	var painter := MaskSegmentPainter.new(box, per_unit, size)
	if paving.has("roads"):
		_add_roads(painter, paving, whole)
	if whole:
		var to_units := 1.0 / ground.metres_per_unit
		for rail: Array in paving.get("rails", []):
			var line: PackedVector2Array = rail[0]
			for k in line.size() - 1:
				_add(painter, line[k], line[k + 1], [rail[1], KEEP.PLANTS, rules.paving_m])
		if footprints != null:
			var near := (rules.footprint_m + PAD_M) * to_units
			var far := (rules.estate_footprint_m + PAD_M) * to_units
			for i in footprints.count():
				if not box.intersects(
					Rect2(
						footprints.bounds(i).position * to_units,
						footprints.bounds(i).size * to_units
					)
				):
					continue
				var radius := footprints.point_radius_m(i) if footprints.is_point(i) else 0.0
				radius *= to_units
				for ring: PackedVector2Array in footprints.rings(i):
					var b := ring[ring.size() - 1] * to_units
					for p in ring:
						var a := p * to_units
						painter.add_segment(
							b, a, near + radius, KEEP.TREES, far + radius, KEEP.ESTATE
						)
						b = a
	_keep = painter.paint(_keep, gpu)


## The distance classes round the footprints (all 0 where no plant reads them: not `whole`).
## Any thread: reads the origin and size only.
func make_houses(footprints: BuildingFootprints, gpu: bool, whole: bool) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(size.x * size.y)
	if footprints == null or not whole:
		return bytes
	var box := Rect2(origin, Vector2(size) / per_unit)
	var painter := MaskSegmentPainter.new(box, per_unit, size)
	var to_units := 1.0 / ground.metres_per_unit
	for i in footprints.count():
		var bounds := footprints.bounds(i)
		if not box.intersects(Rect2(bounds.position * to_units, bounds.size * to_units)):
			continue
		var radius := footprints.point_radius_m(i) if footprints.is_point(i) else 0.0
		var by := (rules.thuja_house_m + radius) * to_units
		var near := (rules.garden_house_m + radius) * to_units
		var ring: PackedVector2Array = footprints.rings(i)[0]
		var b := ring[ring.size() - 1] * to_units
		for p in ring:
			var a := p * to_units
			painter.add_segment(b, a, by, BY_HOUSE, near, NEAR_HOUSE)
			b = a
	return painter.paint(bytes, gpu)


## Before the first `habitat` and `textures`.
func use_houses(bytes: PackedByteArray) -> void:
	_houses = bytes


## `numbers`: half width of what is paved (metres), its level, the trees' clearance beyond it.
func _add(painter: MaskSegmentPainter, a: Vector2, b: Vector2, numbers: Array) -> void:
	var to_units := 1.0 / ground.metres_per_unit
	var half: float = numbers[0]
	painter.add_segment(
		a * to_units,
		b * to_units,
		(half + PAD_M) * to_units,
		numbers[1],
		(half + float(numbers[2]) + PAD_M) * to_units,
		KEEP.TREES
	)


func _add_roads(painter: MaskSegmentPainter, paving: Dictionary, whole: bool) -> void:
	var roads: RoadGeometry = paving["roads"]
	var courses: Array[PackedVector2Array] = paving["courses"]
	var widths: RoadDrawnWidths = paving["widths"]
	var town := ground.ground
	var cycle := town.cycle_ways()
	var walks := TownPavingRules.shipped()
	for run in courses.size():
		var course := courses[run]
		if course.size() < 2 or roads.run_has_flag(run, RoadGeometry.FLAG_TUNNEL):
			continue
		var halves := PackedFloat32Array()
		if widths.is_tapered(run):
			var outline := widths.outline(run)
			course = outline[0]
			halves = outline[1]
		var class_id := roads.run_classes[run]
		var is_cycle := cycle.has(roads.run_way_ids[run])
		var zone_a := town.zone_at(course[0])
		for k in range(1, course.size()):
			var zone_b := town.zone_at(course[k])
			var beside := maxf(walks.reach_m(zone_a, class_id), walks.reach_m(zone_b, class_id))
			var in_town := (
				zone_a != TownGroundRules.Zone.NONE or zone_b != TownGroundRules.Zone.NONE
			)
			zone_a = zone_b
			# The width a path is painted at in a town (TownPaving._foot_look).
			var half := widths.level(run) if halves.is_empty() else maxf(halves[k - 1], halves[k])
			if in_town and is_cycle:
				half = maxf(half, walks.cycle_m * 0.5)
			elif in_town and class_id == TownPaving.FOOT_CLASS:
				half = maxf(half, walks.park_path_m * 0.5)
			var foot := class_id == TownPaving.FOOT_CLASS
			if not whole and beside <= 0.0 and not (in_town and (is_cycle or foot)):
				continue
			_add(painter, course[k - 1], course[k], [half + beside, KEEP.PLANTS, rules.paving_m])


## The byte textures by uniform name (main thread).
func textures() -> Dictionary:
	if _textures.is_empty():
		_textures = {
			&"town_classes": ground.texture(),
			&"town_zones": _texture(_zones, _zone_size),
			&"town_places": _texture(_places, size),
			&"town_keep_map": _texture(_keep, size),
			&"town_houses": _texture(_houses, size),
		}
	return _textures


static func _texture(bytes: PackedByteArray, bytes_size: Vector2i) -> ImageTexture:
	return ImageTexture.create_from_image(
		Image.create_from_data(bytes_size.x, bytes_size.y, false, Image.FORMAT_R8, bytes)
	)


## The values of BLOCK_FIELDS; `map` null: the town rules are off.
static func block_values(map: TownGreenMap) -> Dictionary:
	if map == null:
		return {&"town_on": false}
	return {
		&"town_on": true,
		&"town_origin": map.origin,
		&"town_per_unit": map.per_unit,
		&"town_habitat_by_zone": map.rules.habitat_by_zone,
		&"town_habitat_by_place": map.rules.habitat_by_place,
		&"town_open_by_zone": map.rules.open_by_zone,
		&"town_field_edge": map.rules.field_edge_m / map.ground.metres_per_unit,
	}
