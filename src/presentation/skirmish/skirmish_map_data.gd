class_name SkirmishMapData
extends RefCounted
## The land of one skirmish place as the setup page draws it (TASK-345d): the land-cover raster,
## the picture of roads and rivers over it and the two goals, all in the world units of the cut the
## battle plays on. Reads the tactical layer and draws nothing; `of` may run on a worker thread
## (it reads one place at a time: the layer's chunk cache takes no lock).

## Longest side of the roads and rivers picture, pixels.
const FEATURES_LONGEST := 860.0

static var _cache: Dictionary = {}  # place id -> SkirmishMapData
static var _mutex := Mutex.new()  # guards _cache
static var _reading := Mutex.new()  # held while a place is read

## The cut, world units.
var bounds := Rect2()
## R8, one LandCover.Kind per texel, cropped to `bounds`.
var cover: Image
## RGBA8 roads and rivers over it.
var features: Image
## North goal, then south, world units.
var goals: Array[Vector2] = []
## World units of one metre.
var units_per_metre := 0.0


## The data of `place`; null when the map or its layer is missing. Kept per place.
static func of(place: SkirmishPlace, settings: SkirmishSettings) -> SkirmishMapData:
	_reading.lock()
	var result := cached(place.id)
	if result == null:
		result = _read(place, settings)
		_mutex.lock()
		_cache[place.id] = result
		_mutex.unlock()
	_reading.unlock()
	return result


## The data of `place` when it was already read, else null.
static func cached(place_id: StringName) -> SkirmishMapData:
	_mutex.lock()
	var result: SkirmishMapData = _cache.get(place_id)
	_mutex.unlock()
	return result


static func _read(place: SkirmishPlace, settings: SkirmishSettings) -> SkirmishMapData:
	var contact := ContactSettings.shipped()
	var theatre := ImportedMap.find(settings.theatre)
	var layer := TacticalLayer.find(contact.layer_for(settings.theatre))
	if theatre == null or layer == null:
		return null
	var cut := Vector2i(contact.width, contact.height)
	var centre := ContactMap.centre_tile(place.west_hex, place.east_hex, theatre, layer)
	var region := ContactMap.region_around(centre, Vector2i(layer.width, layer.height), cut)
	var grid := layer.region_grid(region) if region.size != Vector2i.ZERO else null
	if grid == null:
		return null
	var metres_per_unit := layer.metres_per_world_unit()
	var data := SkirmishMapData.new()
	data.units_per_metre = 1.0 / metres_per_unit
	var centres: Array[Vector3] = []
	for tile in grid.coords():
		centres.append(Hex.to_world(tile, Hex.SIZE))
	data.bounds = CameraMath.map_bounds(centres, Hex.SIZE)
	var map := TacticalMap.from_grid(grid, null, metres_per_unit)
	for goal in Skirmish.goal_points(map, cut, settings):
		data.goals.append(goal * data.units_per_metre)
	data.cover = _cover_image(LandCover.for_map(layer.id, region, grid), data.bounds)
	var size := Vector2i(
		(data.bounds.size * FEATURES_LONGEST / maxf(data.bounds.size.x, data.bounds.size.y)).round()
	)
	var roads := RegionRoads.cut(layer, region, 0.0)
	var water := RegionWater.cut(layer, region, 0.0)
	var pixels := BattleMinimapBake.draw(roads, null, water, data.bounds, size)
	data.features = Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, pixels)
	data.features.fix_alpha_edges()
	data.features.generate_mipmaps()
	return data


## The raster cut to `bounds`; one open-ground texel for a cover without a raster.
static func _cover_image(land: LandCover, rect: Rect2) -> Image:
	if not land.has_raster():
		return Image.create_from_data(1, 1, false, Image.FORMAT_R8, PackedByteArray([0]))
	var image := Image.create_from_data(
		land.width, land.height, false, Image.FORMAT_R8, land.cells()
	)
	var last := Vector2i(land.width, land.height)
	var from := Vector2i(
		((rect.position - land.origin) / land.cell_size + Vector2(0.5, 0.5)).floor()
	)
	var to := Vector2i(((rect.end - land.origin) / land.cell_size + Vector2(0.5, 0.5)).ceil())
	from = from.clamp(Vector2i.ZERO, last)
	to = to.clamp(Vector2i.ZERO, last)
	return image.get_region(Rect2i(from, to - from))
