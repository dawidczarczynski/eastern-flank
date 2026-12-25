class_name RegionBuildings
extends RefCounted
## The real buildings (TASK-193, ADR 0043) of a TacticalLayer cut: one BuildingGeometry in the frame
## of the cut (metres from the centre of its tile (0, 0), as `TacticalLayer.region_grid`) gathered
## from every chunk the cut and `margin_m` around it touch, like RegionWater's polygons: a building
## whose outer ring's bounds touch the area is kept whole, once (a building on a chunk border is in
## both chunks with the same id). Chunk order, then the chunk's own order. Pure and deterministic.
## Cost: the first read decodes every chunk the area touches (median ~20 ms, a dense city chunk
## ~150 ms, BuildingGeometry is thread-safe for that) and one pass over all of their vertices for
## the bounds (Kaunas: ~107 000 buildings, ~0.6 M vertices); kept buildings are copied as slices.
## Call it off the main thread (TASK-194) and keep the area to the cut plus a small margin.


static func cut(layer: TacticalLayer, region: Rect2i, margin_m: float) -> BuildingGeometry:
	return gather(layer, region, margin_m, true)


## `cut` as a Callable() -> BuildingGeometry that reads the layer no more: its chunks are looked up
## here (the thread that owns the layer), their buildings decoded by the call (any thread).
static func opened(layer: TacticalLayer, region: Rect2i, margin_m: float) -> Callable:
	var chunks := _chunks_of(layer, region, margin_m)
	return func() -> BuildingGeometry: return _gather(layer, region, margin_m, true, chunks)


## The buildings of an imported tactical map (TASK-195a: the Suwalki battle map is not a cut but
## lies inside the theatre layer) and `margin_m` around it, in the map's own frame (metres from the
## centre of its tile (0, 0)): gathered from the first layer under data/maps/ with the map's CRS and
## hex spacing that holds the map's origin; null when none does.
static func for_imported(map: ImportedMap, margin_m: float) -> BuildingGeometry:
	var home := home_of(map)
	if home.is_empty():
		return null
	var layer: TacticalLayer = home["layer"]
	var found := gather(layer, home["region"], margin_m, false)
	found.points = Transform2D(0.0, home["shift"]) * found.points
	return found


## Where an imported map lies in a theatre layer: {"layer": TacticalLayer, "region": the tiles
## around it, "shift": layer frame -> map frame (x east, z south from each one's tile (0, 0)
## centre)}; empty when no layer holds it.
static func home_of(map: ImportedMap) -> Dictionary:
	if map == null:
		return {}
	for folder in DirAccess.get_directories_at(TacticalLayer.MAPS_DIR):
		if not FileAccess.file_exists(
			TacticalLayer.MAPS_DIR + folder + "/" + TacticalLayer.INDEX_FILE
		):
			continue
		var layer := TacticalLayer.find(StringName(folder))
		if layer == null or layer.crs != map.crs:
			continue
		if not is_equal_approx(layer.hex_spacing_m, map.hex_spacing_m):
			continue
		var start := layer.projected_to_offset(map.origin_easting, map.origin_northing)
		var first := start - Vector2i(1, 2)
		first.y -= posmod(first.y, 2)
		var region := Rect2i(first, Vector2i(map.width, map.height) + Vector2i(3, 4))
		if layer.region_problem(region) != "":
			continue
		var shift := Vector2(
			layer.origin_easting - map.origin_easting, map.origin_northing - layer.origin_northing
		)
		return {"layer": layer, "region": region, "shift": shift}
	return {}


## The buildings of `region` (+ `margin_m`), in the layer's frame (`in_cut_frame` false) or the
## cut's; empty for a null layer, an invalid region or a layer without buildings.
static func gather(
	layer: TacticalLayer, region: Rect2i, margin_m: float, in_cut_frame: bool
) -> BuildingGeometry:
	return _gather(layer, region, margin_m, in_cut_frame, _chunks_of(layer, region, margin_m))


## The buildings of the layer's chunks around `region` (not checked yet: `problem` decodes them).
static func _chunks_of(
	layer: TacticalLayer, region: Rect2i, margin_m: float
) -> Array[BuildingGeometry]:
	var out: Array[BuildingGeometry] = []
	if layer == null or layer.region_problem(region) != "" or layer.chunk_size <= 0:
		return out
	var pad := ceili(margin_m / layer.hex_spacing_m) + 2
	var first := (region.position - Vector2i(pad, pad)).clamp(Vector2i.ZERO, Vector2i.MAX)
	var last := region.end + Vector2i(pad, pad)
	@warning_ignore("integer_division")
	for cy in range(
		first.y / layer.chunk_size, mini(last.y, layer.height - 1) / layer.chunk_size + 1
	):
		@warning_ignore("integer_division")
		for cx in range(
			first.x / layer.chunk_size, mini(last.x, layer.width - 1) / layer.chunk_size + 1
		):
			var chunk := layer.raw_buildings_chunk(Vector2i(cx, cy))
			if chunk != null:
				out.append(chunk)
	return out


static func _gather(
	layer: TacticalLayer,
	region: Rect2i,
	margin_m: float,
	in_cut_frame: bool,
	chunks: Array[BuildingGeometry]
) -> BuildingGeometry:
	var out := BuildingGeometry.new()
	if chunks.is_empty():
		return out
	var m := layer.metres_per_world_unit()
	var corner3 := Hex.to_world(
		MapTiles.offset_to_axial(region.position.x, region.position.y), Hex.SIZE
	)
	var corner := Vector2(corner3.x, corner3.z) * m
	var half := Hex.SQRT3 * 0.5
	var bounds := Rect2(
		Vector2(-half, -1.0) * m - Vector2(margin_m, margin_m),
		(
			Vector2(Hex.SQRT3 * region.size.x + half, 1.5 * (region.size.y - 1) + 2.0) * m
			+ Vector2(margin_m, margin_m) * 2.0
		)
	)
	bounds.position += corner
	var shift := Transform2D(0.0, -corner if in_cut_frame else Vector2.ZERO)
	var seen := {}
	var ids := PackedInt64Array()
	var out_types := PackedByteArray()
	var out_flags := PackedByteArray()
	var out_levels := PackedByteArray()
	var out_materials := PackedByteArray()
	var out_roof_shapes := PackedByteArray()
	var out_roof_materials := PackedByteArray()
	var heights := PackedInt32Array()
	var colours := PackedInt32Array()
	var counts := PackedInt32Array()
	var sizes := PackedInt32Array()
	var points := PackedVector2Array()
	for chunk in chunks:
		if chunk.problem() != "":
			continue
		var keep := _touching(chunk, bounds, seen)
		var chunk_ids := chunk.ids
		var chunk_types := chunk.types
		var chunk_flags := chunk.flags
		var chunk_levels := chunk.levels
		var chunk_materials := chunk.materials
		var chunk_roof_shapes := chunk.roof_shapes
		var chunk_roof_materials := chunk.roof_materials
		var chunk_heights := chunk.heights_dm
		var chunk_colours := chunk.roof_colours
		var chunk_counts := chunk.ring_counts
		var chunk_sizes := chunk.ring_sizes
		var chunk_points := chunk.points
		var first_ring := 0
		var first_point := 0
		var next := 0
		for i in chunk_ids.size():
			var ring_count := chunk_counts[i]
			var size := 0
			for r in range(first_ring, first_ring + ring_count):
				size += chunk_sizes[r]
			if next < keep.size() and keep[next] == i:
				next += 1
				ids.append(chunk_ids[i])
				out_types.append(chunk_types[i])
				out_flags.append(chunk_flags[i])
				out_levels.append(chunk_levels[i])
				out_materials.append(chunk_materials[i])
				out_roof_shapes.append(chunk_roof_shapes[i])
				out_roof_materials.append(chunk_roof_materials[i])
				heights.append(chunk_heights[i])
				colours.append(chunk_colours[i])
				counts.append(ring_count)
				sizes.append_array(chunk_sizes.slice(first_ring, first_ring + ring_count))
				points.append_array(shift * chunk_points.slice(first_point, first_point + size))
			first_ring += ring_count
			first_point += size
	out.ids = ids
	out.types = out_types
	out.flags = out_flags
	out.levels = out_levels
	out.materials = out_materials
	out.roof_shapes = out_roof_shapes
	out.roof_materials = out_roof_materials
	out.heights_dm = heights
	out.roof_colours = colours
	out.ring_counts = counts
	out.ring_sizes = sizes
	out.points = points
	return out


## Indices (ascending) of the buildings of `chunk` whose outer ring's bounds touch `bounds` and
## whose id is not in `seen` yet (added to it).
static func _touching(chunk: BuildingGeometry, bounds: Rect2, seen: Dictionary) -> PackedInt32Array:
	var ids := chunk.ids
	var counts := chunk.ring_counts
	var sizes := chunk.ring_sizes
	var points := chunk.points
	var keep := PackedInt32Array()
	var ring := 0
	var point := 0
	for i in ids.size():
		var lo := points[point]
		var hi := lo
		for k in range(point + 1, point + sizes[ring]):
			lo = lo.min(points[k])
			hi = hi.max(points[k])
		if not seen.has(ids[i]) and Rect2(lo, hi - lo).intersects(bounds, true):
			seen[ids[i]] = true
			keep.append(i)
		for r in range(ring, ring + counts[i]):
			point += sizes[r]
		ring += counts[i]
	return keep
