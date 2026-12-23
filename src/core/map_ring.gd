class_name MapRing
extends RefCounted
## The real land and water around an authored map (TASK-226a, ADR 0034, ADR 0035): the theatre's
## tactical layer (TacticalLayer) that holds the map plus `margin` world units on every side, cut
## once around it (`region`) with the frame shift (`shift`, map world = cut world + shift; both
## are the same projected metres, only the origins differ) – the same cut and the same DEM as the
## view's TheatreMargin / RingSurface (TASK-204), so the water model over the ring and the drawn
## ring ground read one height. Gives the off-map tiles' real heights (`tile_heights`) and the
## water of the map plus the ring (`water`) for `WaterTerrain.for_grid_ring`. View-only data: no
## rule reads it (off-map water has no gameplay effect). Pure; everything is read from the layer
## when it is made (`for_imported` / `for_cut`), so the result never touches the layer again.

## Polygon / reach filter slack against rounding, metres.
const _SLACK_M := 0.5

## Neighbour offsets of a hex (world units), in Hex.DIRECTIONS order.
static var _offsets: Array[Vector2] = []

## The layer, the cut around the map (offset tiles, even first row) and the frame shift.
var layer: TacticalLayer
var region: Rect2i
var shift := Vector2.ZERO
## World units around the map the ring covers.
var margin := 0.0
## Metres of one world unit (the layer's and the map's: the same hex spacing).
var metres_per_unit := 1.0
## Off-map axial tile (map frame) -> real height in metres (the layer's DEM at its centre).
var heights: Dictionary = {}
## The water of the map plus the ring in the map frame (metres), see `water`.
var water: WaterGeometry
## The cut as a HexGrid (cut-local axial tiles, real metres), made by `around` so `metres_at` only
## reads (a worker may call it once the ring is made).
var _cut: HexGrid


## The ring of `map` (an imported map) `margin` world units wide on every side, or null when no
## tactical layer in TacticalLayer.MAPS_DIR holds it. Its water is the map's own (the import keeps
## the reaches up to TRIM_MARGIN_M past the map and every polygon touching it) plus the layer's
## water polygons that touch neither the map nor one of the map's own polygons. `grid` is the
## map's own grid (ImportedMap.to_grid passes it, so the grid is not built twice); null builds one.
static func for_imported(map: ImportedMap, margin_units: float, grid: HexGrid = null) -> MapRing:
	if map == null:
		return null
	if grid == null:
		grid = map.to_grid()
	if grid == null:
		return null
	var rect := playable_rect(grid, map.metres_per_world_unit())
	for folder in DirAccess.get_directories_at(TacticalLayer.MAPS_DIR):
		if not FileAccess.file_exists(
			TacticalLayer.MAPS_DIR + folder + "/" + TacticalLayer.INDEX_FILE
		):
			continue
		var found := TacticalLayer.find(StringName(folder))
		if found == null or found.crs != map.crs:
			continue
		if not is_equal_approx(found.hex_spacing_m, map.hex_spacing_m):
			continue
		var ring := around(
			found,
			Vector2(map.origin_easting, map.origin_northing),
			Vector2i(map.width, map.height),
			margin_units
		)
		if ring == null:
			continue
		ring.heights = ring.tile_heights(grid)
		var outer := RegionWater.cut(found, ring.region, 0.0)
		var lakes := ring.shifted(outer)
		ring.water = crossing_only(merged(map.water, lakes, rect), rect)
		fill_cut_starts(ring.water, rect.grow(Scenario.WATER_MARGIN_M))
		return ring
	return null


## The ring of the cut `cut` (offset tiles) of `layer` itself (a contact battle), or null when the
## layer does not hold it: the water is the layer's, gathered over the cut and the ring.
static func for_cut(layer: TacticalLayer, cut: Rect2i, margin_units: float) -> MapRing:
	if layer == null or layer.region_problem(cut) != "":
		return null
	var ring := around(layer, layer.offset_to_projected(cut.position), cut.size, margin_units)
	if ring == null:
		return null
	var grid := layer.region_grid(cut)
	if grid == null:
		return null
	ring.heights = ring.tile_heights(grid)
	var rect := playable_rect(grid, ring.metres_per_unit)
	var gathered := RegionWater.cut(layer, cut, margin_units * ring.metres_per_unit)
	ring.water = crossing_only(gathered, rect)
	fill_cut_starts(ring.water, rect.grow(Scenario.WATER_MARGIN_M))
	# Bridges and fords only where the roads are (gathered Scenario.WATER_MARGIN_M around the cut).
	_keep_crossings(ring.water, rect.grow(Scenario.WATER_MARGIN_M))
	return ring


## The cut of `found` around a map whose tile (0, 0) is centred on the projected point `origin`
## (easting, northing) and that has `size` offset columns and rows, `margin_units` world units
## around it; null when the layer does not hold all of it (as TheatreMargin.around).
static func around(
	found: TacticalLayer, origin: Vector2, size: Vector2i, margin_units: float
) -> MapRing:
	var m := found.metres_per_world_unit()
	var start := found.projected_to_offset(origin.x, origin.y)
	var pad := Vector2i(ceili(margin_units / Hex.SQRT3) + 2, ceili(margin_units / 1.5) + 2)
	var first := start - pad
	first.y -= posmod(first.y, 2)  # a cut starts on an even row
	var cut := Rect2i(first, size + 2 * pad + Vector2i(1, 2))
	if found.region_problem(cut) != "":
		return null
	var result := MapRing.new()
	result.layer = found
	result.region = cut
	result.margin = margin_units
	result.metres_per_unit = m
	result._cut = found.region_grid(cut)
	if result._cut == null:
		result._cut = HexGrid.new()
	var corner := Hex.to_world(MapTiles.offset_to_axial(cut.position.x, cut.position.y), Hex.SIZE)
	result.shift = Vector2(
		(found.origin_easting - origin.x) / m + corner.x,
		(origin.y - found.origin_northing) / m + corner.z
	)
	return result


## A ring that only reads the DEM of the cut `region` of `found` with the frame shift `shift`
## (TASK-226b: TheatreMargin.metres_at delegates to it, so the drawn ring and the water read one
## DEM sum): no heights, no water. Reads the layer once, here.
static func over_cut(found: TacticalLayer, region: Rect2i, shift: Vector2) -> MapRing:
	var result := MapRing.new()
	result.layer = found
	result.region = region
	result.shift = shift
	result.metres_per_unit = found.metres_per_world_unit()
	result._cut = found.region_grid(region)
	if result._cut == null:
		result._cut = HexGrid.new()
	return result


## The rectangle (metres, the map's frame) the hexes of `grid` cover.
static func playable_rect(grid: HexGrid, metres_per_unit: float) -> Rect2:
	var box := Rect2()
	var first := true
	for c in grid.coords():
		var w := Hex.to_world(c, Hex.SIZE)
		var p := Vector2(w.x, w.z)
		box = Rect2(p, Vector2.ZERO) if first else box.expand(p)
		first = false
	var half := Vector2(Hex.SQRT3 * 0.5, 1.0) * Hex.SIZE
	return Rect2((box.position - half) * metres_per_unit, (box.size + half * 2.0) * metres_per_unit)


## Real height (metres) at map world (x, z) from the layer's DEM: the tile means interpolated
## linearly between the three tile centres around the point (`corners`), NAN off the cut. The same
## sum in the same order as TheatreMargin.metres_at, so the two agree bit for bit.
func metres_at(x: float, z: float) -> float:
	var around_point := corners(x - shift.x, z - shift.y)
	var total := 0.0
	for k in 3:
		var c: Vector2i = around_point[k]
		if not _cut.has_elevation_m(c):
			return NAN
		total += _cut.elevation_m(c) * float(around_point[k + 3])
	return total


## Every off-map tile (axial, map frame) whose centre lies within the hexes of `grid` grown by
## `margin` + 2 world units, with its real height in metres (`metres_at`; tiles the cut does not
## hold are left out – RenderHeightfield fills them from their neighbours).
func tile_heights(grid: HexGrid) -> Dictionary:
	var result := {}
	var rect := playable_rect(grid, 1.0).grow(margin + 2.0)
	var r0 := floori(rect.position.y / 1.5)
	var r1 := ceili(rect.end.y / 1.5)
	for r in range(r0, r1 + 1):
		var q0 := floori(rect.position.x / Hex.SQRT3 - r / 2.0)
		var q1 := ceili(rect.end.x / Hex.SQRT3 - r / 2.0)
		for q in range(q0, q1 + 1):
			var c := Vector2i(q, r)
			if grid.has_tile(c):
				continue
			var w := Hex.to_world(c, Hex.SIZE)
			var metres := metres_at(w.x, w.z)
			if not is_nan(metres):
				result[c] = metres
	return result


## `found` (water in the frame of the cut `region`) moved into the map's frame.
func shifted(found: WaterGeometry) -> WaterGeometry:
	var out := copy(found)
	var by := shift * metres_per_unit
	var move := Transform2D(0.0, by)
	out.reach_points = move * found.reach_points
	out.ring_points = move * found.ring_points
	out.bridge_positions = move * found.bridge_positions
	out.ford_positions = move * found.ford_positions
	return out


## A deep copy of `water` (Resource.duplicate shares the packed arrays: appending to the copy's
## would change the map's own geometry).
static func copy(water: WaterGeometry) -> WaterGeometry:
	var out := WaterGeometry.new()
	for property in water.get_property_list():
		var name: String = property["name"]
		if property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE == 0 or name == "packed":
			continue
		var value: Variant = water.get(name)
		if value is PackedInt32Array:
			value = (value as PackedInt32Array).duplicate()
		elif value is PackedInt64Array:
			value = (value as PackedInt64Array).duplicate()
		elif value is PackedFloat32Array:
			value = (value as PackedFloat32Array).duplicate()
		elif value is PackedVector2Array:
			value = (value as PackedVector2Array).duplicate()
		elif value is PackedByteArray:
			value = (value as PackedByteArray).duplicate()
		elif value is PackedStringArray:
			value = (value as PackedStringArray).duplicate()
		else:
			continue
		out.set(name, value)
	return out


## The three tile centres around (x, z) (world units) and their barycentric weights: [own tile,
## neighbour a, neighbour b, weight own, weight a, weight b] – RingSurface.corners in core.
static func corners(x: float, z: float) -> Array:
	if _offsets.is_empty():
		for d in Hex.DIRECTIONS:
			var w := Hex.to_world(d, Hex.SIZE)
			_offsets.append(Vector2(w.x, w.z))
	var c := Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE)
	var center := Hex.to_world(c, Hex.SIZE)
	var p := Vector2(x - center.x, z - center.z)
	for k in 6:
		var a := _offsets[k]
		var b := _offsets[(k + 1) % 6]
		var det := a.x * b.y - a.y * b.x
		var u := (p.x * b.y - p.y * b.x) / det
		var v := (a.x * p.y - a.y * p.x) / det
		if u < -1e-9 or v < -1e-9:
			continue
		u = maxf(u, 0.0)
		v = maxf(v, 0.0)
		return [
			c, c + Hex.DIRECTIONS[k], c + Hex.DIRECTIONS[(k + 1) % 6], maxf(1.0 - u - v, 0.0), u, v
		]
	return [c, c, c, 1.0, 0.0, 0.0]


## `inner` (a map's own water) plus every polygon of `outer` (the same frame) whose bounds touch
## neither `rect` (the map) nor the bounds of one of inner's polygons: the two imports keep
## different ids and filters, so a lake is taken from one source only. Reaches, bridges and fords
## are inner's.
static func merged(inner: WaterGeometry, outer: WaterGeometry, rect: Rect2) -> WaterGeometry:
	var out := copy(inner) if inner != null else WaterGeometry.new()
	if outer == null:
		return out
	var taken: Array[Rect2] = [rect.grow(_SLACK_M)]
	for i in out.polygon_count():
		taken.append(_box(out.polygon_rings(i)[0]).grow(_SLACK_M))
	for i in outer.polygon_count():
		var rings := outer.polygon_rings(i)
		var box := _box(rings[0])
		var clash := false
		for other in taken:
			if box.intersects(other, true):
				clash = true
				break
		if clash:
			continue
		_add_polygon(out, outer, i, rings)
	return out


## `water` without the reaches that never cross `rect` (the playable map): a river wholly beyond
## the map gets no reach (TASK-226a assumption 5) – every run of a reach id that crosses is kept.
## River-area polygons stay only where a kept reach runs through their bounds, or where they touch
## the map; still water (lakes, ponds) is kept everywhere.
static func crossing_only(water: WaterGeometry, rect: Rect2) -> WaterGeometry:
	var out := WaterGeometry.new()
	if water == null:
		return out
	var crossing := {}
	var first := 0
	for i in water.reach_count():
		var n := water.reach_sizes[i]
		for k in n:
			if rect.has_point(water.reach_points[first + k]):
				crossing[water.reach_ids[i]] = true
				break
		if not crossing.has(water.reach_ids[i]):
			for k in n - 1:
				if _segment_hits(
					water.reach_points[first + k], water.reach_points[first + k + 1], rect
				):
					crossing[water.reach_ids[i]] = true
					break
		first += n
	first = 0
	var kept_points := PackedVector2Array()
	var kept_sizes := PackedInt32Array()
	for i in water.reach_count():
		var n := water.reach_sizes[i]
		if crossing.has(water.reach_ids[i]):
			out.reach_ids.append(water.reach_ids[i])
			out.reach_starts.append(water.reach_starts[i])
			out.reach_sizes.append(n)
			out.reach_classes.append(water.reach_classes[i])
			out.reach_flags.append(water.reach_flags[i])
			out.reach_names.append(water.reach_names[i])
			kept_sizes.append(n)
			for k in n:
				out.reach_points.append(water.reach_points[first + k])
				out.reach_widths.append(water.reach_widths[first + k])
				out.reach_width_sources.append(water.reach_width_sources[first + k])
				kept_points.append(water.reach_points[first + k])
		first += n
	for i in water.polygon_count():
		var rings := water.polygon_rings(i)
		if water.polygon_kinds[i] == WaterGeometry.PolygonKind.RIVER:
			var box := _box(rings[0]).grow(_SLACK_M)
			var keep := box.intersects(rect, true)
			var at := 0
			for n: int in kept_sizes:
				if keep:
					break
				for k in n - 1:
					var a := kept_points[at + k]
					var b := kept_points[at + k + 1]
					keep = box.has_point(a) or box.has_point(b) or _segment_hits(a, b, box)
					if keep:
						break
				at += n
			if not keep:
				continue
		_add_polygon(out, water, i, rings)
	out.bridge_way_ids = water.bridge_way_ids
	out.bridge_kinds = water.bridge_kinds
	out.bridge_positions = water.bridge_positions
	out.bridge_lengths = water.bridge_lengths
	out.ford_way_ids = water.ford_way_ids
	out.ford_positions = water.ford_positions
	out.ford_lengths = water.ford_lengths
	return out


## Where the ring's box cuts a reach (a run that starts past its first vertex, `reach_starts` > 0,
## beyond `inner`), the run's leading class-default widths take the run's first measured width:
## WaterWidths would give them the width of a river with no upstream length (a few metres widening
## to the measured width within metres – a width jump of the cut, not of the river). Water within
## `inner` (the map and the old gathering margin) is left as it is.
static func fill_cut_starts(water: WaterGeometry, inner: Rect2) -> void:
	var first := 0
	for i in water.reach_count():
		var n := water.reach_sizes[i]
		if water.reach_starts[i] > 0 and not inner.has_point(water.reach_points[first]):
			var measured := -1
			for k in n:
				if water.reach_width_sources[first + k] != WaterGeometry.WidthSource.CLASS_DEFAULT:
					measured = k
					break
			for k in maxi(measured, 0):
				if inner.has_point(water.reach_points[first + k]):
					break
				water.reach_widths[first + k] = water.reach_widths[first + measured]
				water.reach_width_sources[first + k] = water.reach_width_sources[first + measured]
		first += n


## Drops the bridges and fords of `water` outside `box`.
static func _keep_crossings(water: WaterGeometry, box: Rect2) -> void:
	var ids := PackedInt64Array()
	var kinds := PackedInt32Array()
	var positions := PackedVector2Array()
	var lengths := PackedFloat32Array()
	for i in water.bridge_count():
		if box.has_point(water.bridge_positions[i]):
			ids.append(water.bridge_way_ids[i])
			kinds.append(water.bridge_kinds[i])
			positions.append(water.bridge_positions[i])
			lengths.append(water.bridge_lengths[i])
	water.bridge_way_ids = ids
	water.bridge_kinds = kinds
	water.bridge_positions = positions
	water.bridge_lengths = lengths
	var ford_ids := PackedInt64Array()
	var ford_positions := PackedVector2Array()
	var ford_lengths := PackedFloat32Array()
	for i in water.ford_count():
		if box.has_point(water.ford_positions[i]):
			ford_ids.append(water.ford_way_ids[i])
			ford_positions.append(water.ford_positions[i])
			ford_lengths.append(water.ford_lengths[i])
	water.ford_way_ids = ford_ids
	water.ford_positions = ford_positions
	water.ford_lengths = ford_lengths


static func _add_polygon(
	out: WaterGeometry, from: WaterGeometry, i: int, rings: Array[PackedVector2Array]
) -> void:
	out.polygon_ids.append(from.polygon_ids[i])
	out.polygon_kinds.append(from.polygon_kinds[i])
	out.polygon_levels.append(from.polygon_levels[i])
	out.polygon_level_sources.append(from.polygon_level_sources[i])
	out.polygon_ring_counts.append(rings.size())
	for ring in rings:
		out.ring_sizes.append(ring.size())
		out.ring_points.append_array(ring)


static func _box(points: PackedVector2Array) -> Rect2:
	var box := Rect2(points[0], Vector2.ZERO)
	for p in points:
		box = box.expand(p)
	return box


## Whether segment a-b crosses `rect` (both ends outside it).
static func _segment_hits(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	if not _box(PackedVector2Array([a, b])).intersects(rect, true):
		return false
	var rect_corners := [
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	]
	for k in 4:
		var c: Vector2 = rect_corners[k]
		var d: Vector2 = rect_corners[(k + 1) % 4]
		if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
			return true
	return false
