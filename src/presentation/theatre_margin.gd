class_name TheatreMargin
extends RefCounted
## The real land beyond an imported battle map (TASK-204): the theatre's tactical layer (TASK-094b,
## TacticalLayer) that holds the map's area continues its land cover (TASK-108g), satellite colour
## (TASK-192a) and DEM past the map's own rasters, so the off-map margin and the backdrop ring show
## the real landscape instead of repeating the border. The layer is found by its CRS and hex
## spacing and must hold the map's tiles plus the margin; it is cut once around the map (`region`)
## and its world frame is shifted onto the map's (`shift`, map world = cut world + shift: both are
## the same projected metres, only the origins differ). View-only data: no rule reads it.

const MAPS_DIR := "res://data/maps/"
## Pixel size (metres) the layer's colour is read at for the margin.
const COLOUR_STEP_M := 120.0

## The layer, the cut around the map (offset tiles, even first row) and the frame shift.
var layer: TacticalLayer
var region: Rect2i
var shift := Vector2.ZERO
## Whether `land_cover` / `colour` continue the map's rasters (an imported map; a tactical cut has
## its margin from its own layer already).
var continues_rasters := true
## What the margin lies around: an imported map, or the cut (offset tiles) of `layer` itself.
var imported: ImportedMap
var inner_cut := Rect2i()
var margin_m := 0.0
## The DEM of the cut (MapRing.over_cut), made on first use by `metres_at` (TASK-226b: the drawn
## ring and the water read one MapRing sum).
var _dem: MapRing


## The margin of `map` (an imported map) `margin` world units wide on every side, or null when no
## tactical layer in MAPS_DIR holds it.
static func for_imported(map: ImportedMap, margin: float) -> TheatreMargin:
	if map == null:
		return null
	for found in _layers():
		if found.crs != map.crs or not is_equal_approx(found.hex_spacing_m, map.hex_spacing_m):
			continue
		var result := around(
			found,
			Vector2(map.origin_easting, map.origin_northing),
			Vector2i(map.width, map.height),
			margin
		)
		if result != null:
			result.imported = map
			return result
	return null


## The margin of the cut `cut` (offset tiles) of `layer` itself (a contact battle).
static func for_cut(layer: TacticalLayer, cut: Rect2i, margin: float) -> TheatreMargin:
	if layer == null or layer.region_problem(cut) != "":
		return null
	var result := around(layer, layer.offset_to_projected(cut.position), cut.size, margin)
	if result != null:
		result.continues_rasters = false
		result.inner_cut = cut
	return result


## The cut of `found` around a map whose tile (0, 0) is centred on the projected point `origin`
## (easting, northing) and that has `size` offset columns and rows, `margin` world units around
## it; null when the layer does not hold all of it.
static func around(
	found: TacticalLayer, origin: Vector2, size: Vector2i, margin: float
) -> TheatreMargin:
	var m := found.metres_per_world_unit()
	var start := found.projected_to_offset(origin.x, origin.y)
	var pad := Vector2i(ceili(margin / Hex.SQRT3) + 2, ceili(margin / 1.5) + 2)
	var first := start - pad
	first.y -= posmod(first.y, 2)  # a cut starts on an even row
	var cut := Rect2i(first, size + 2 * pad + Vector2i(1, 2))
	if found.region_problem(cut) != "":
		return null
	var result := TheatreMargin.new()
	result.layer = found
	result.region = cut
	result.margin_m = margin * m
	var corner := Hex.to_world(MapTiles.offset_to_axial(cut.position.x, cut.position.y), Hex.SIZE)
	result.shift = Vector2(
		(found.origin_easting - origin.x) / m + corner.x,
		(origin.y - found.origin_northing) / m + corner.z
	)
	return result


## Everything the view needs beyond the map (pure, for a worker thread; reads only this margin's
## layer): {"cover": the continued land cover, "colour": the continued satellite colour}.
func extend(inner_cover: LandCover, inner_colour: SatelliteColour) -> Dictionary:
	if not continues_rasters:
		return {"cover": inner_cover, "colour": inner_colour}
	return {"cover": land_cover(inner_cover), "colour": colour(inner_colour)}


## The town ground (TASK-274a) of the map and this margin, in the map's own metres (exact, unlike
## `shift`, whose projected origin is rounded to half a metre). Reads the layer.
func town_ground() -> TownGround:
	if imported != null:
		return TownGround.for_imported(imported, margin_m)
	return TownGround.cut(layer, inner_cut, margin_m)


## Every tactical layer of MAPS_DIR (folders with a layer index).
static func _layers() -> Array[TacticalLayer]:
	var result: Array[TacticalLayer] = []
	for folder in DirAccess.get_directories_at(MAPS_DIR):
		if not FileAccess.file_exists(MAPS_DIR + folder + "/" + TacticalLayer.INDEX_FILE):
			continue
		var found := TacticalLayer.find(StringName(folder))
		if found != null:
			result.append(found)
	return result


## `inner` (the map's own raster) continued by the layer's land cover over the whole cut, on
## inner's cell lattice (nearest layer cell, at most half a cell off; the same 16 m source).
## `inner` itself when the layer has no raster or the cell sizes differ.
func land_cover(inner: LandCover) -> LandCover:
	var outer := layer.region_land_cover(region)
	if outer == null or inner == null or not inner.has_raster():
		return inner
	if not is_equal_approx(outer.cell_size, inner.cell_size):
		return inner
	var cell := inner.cell_size
	var outer_origin := outer.origin + shift
	# Inner's lattice grown to cover the outer raster.
	var lead := Vector2i(((inner.origin - outer_origin) / cell).ceil()).max(Vector2i.ZERO)
	var origin := inner.origin - Vector2(lead) * cell
	var tail := (outer_origin + Vector2(outer.width, outer.height) * cell - origin) / cell
	var size := Vector2i(tail.floor()).max(lead + Vector2i(inner.width, inner.height))
	var combined := Image.create(size.x, size.y, false, Image.FORMAT_L8)
	var outer_image := Image.create_from_data(
		outer.width, outer.height, false, Image.FORMAT_L8, outer.cells()
	)
	var offset := Vector2i(((outer_origin - origin) / cell).round())
	combined.blit_rect(outer_image, Rect2i(Vector2i.ZERO, outer_image.get_size()), offset)
	var inner_image := Image.create_from_data(
		inner.width, inner.height, false, Image.FORMAT_L8, inner.cells()
	)
	combined.blit_rect(inner_image, Rect2i(Vector2i.ZERO, inner_image.get_size()), lead)
	return LandCover.from_cells(combined.get_data(), size.x, size.y, origin, cell)


## `inner` (the map's own colour raster) continued by the layer's colour over the cut, at inner's
## pixel size; inner is feathered into the layer over FEATHER_PIXELS so the two sources (another
## scene mix, a coarser pixel) do not meet at a line. `inner` when the layer has no colour.
func colour(inner: SatelliteColour, feather_pixels := 12) -> SatelliteColour:
	if inner == null:
		return null
	var outer := layer_colour()
	if outer == null:
		return inner
	var pixel := inner.rect.size.x / inner.image.get_width()
	var size := Vector2i((outer.rect.size / pixel).round())
	var image := outer.image.duplicate() as Image
	image.convert(Image.FORMAT_RGBA8)
	image.resize(size.x, size.y, Image.INTERPOLATE_BILINEAR)
	var at := Vector2i(((inner.rect.position - outer.rect.position) / pixel).round())
	var top := inner.image.duplicate() as Image
	top.convert(Image.FORMAT_RGBA8)
	var mask := feather_mask(top.get_size(), feather_pixels)
	image.blend_rect_mask(top, mask, Rect2i(Vector2i.ZERO, top.get_size()), at)
	image.convert(Image.FORMAT_RGB8)
	var result := SatelliteColour.new()
	result.image = image
	result.rect = Rect2(outer.rect.position, Vector2(size) * pixel)
	return result


## The layer's colour over the cut in the map's frame, sampled every COLOUR_STEP_M (the margin is
## seen from far away only; the layer's own 40 m pixels cost ~10 µs each to read in GDScript, so
## the full resolution took 1.3 s); null without a colour layer.
func layer_colour() -> SatelliteColour:
	if not layer.has_colour_layer():
		return null
	var m := layer.metres_per_world_unit()
	var corner := Hex.to_world(
		MapTiles.offset_to_axial(region.position.x, region.position.y), Hex.SIZE
	)
	var world := Rect2(
		-Hex.SQRT3 * 0.5, -1.0, Hex.SQRT3 * (region.size.x + 0.5), 1.5 * (region.size.y - 1) + 2.0
	)
	var size := Vector2i((world.size * m / COLOUR_STEP_M).ceil())
	var pixels := Image.create(size.x, size.y, false, Image.FORMAT_RGB8)
	for j in size.y:
		var z_m := (corner.z + world.position.y) * m + (j + 0.5) * COLOUR_STEP_M
		for i in size.x:
			var x_m := (corner.x + world.position.x) * m + (i + 0.5) * COLOUR_STEP_M
			pixels.set_pixel(i, j, layer.sample(x_m, z_m))
	var result := SatelliteColour.new()
	result.image = pixels
	result.rect = Rect2(world.position + shift, Vector2(size) * COLOUR_STEP_M / m)
	return result


## RGBA8 mask of `size` whose alpha rises from 0 at the border to 1 `feather` pixels inside
## (smooth, made small and scaled up).
static func feather_mask(size: Vector2i, feather: int) -> Image:
	var down := maxi(1, feather / 4)
	var small := Vector2i(maxi(2, size.x / down), maxi(2, size.y / down))
	var mask := Image.create(small.x, small.y, false, Image.FORMAT_RGBA8)
	var band := maxf(1.0, float(feather) / down)
	for j in small.y:
		for i in small.x:
			var edge := minf(minf(i, small.x - 1 - i), minf(j, small.y - 1 - j))
			var a := clampf(edge / band, 0.0, 1.0)
			mask.set_pixel(i, j, Color(1.0, 1.0, 1.0, a * a * (3.0 - 2.0 * a)))
	mask.resize(size.x, size.y, Image.INTERPOLATE_BILINEAR)
	return mask


## Real height (metres) at map world (x, z) from the layer's DEM: the tile means interpolated
## linearly between the three tile centres around the point (MapRing.metres_at, the same sum the
## water's ring reads), NAN off the cut.
func metres_at(x: float, z: float) -> float:
	if _dem == null:
		_dem = MapRing.over_cut(layer, region, shift)
	return _dem.metres_at(x, z)
