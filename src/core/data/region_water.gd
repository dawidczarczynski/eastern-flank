class_name RegionWater
extends RefCounted
## The real water (TASK-223b) of a TacticalLayer cut (TASK-223c): one WaterGeometry in the frame of
## the cut (metres from the centre of its tile (0, 0), as `TacticalLayer.region_grid`) gathered
## from every chunk the cut and `margin_m` around it touch. Reach runs of neighbouring chunks are
## joined by their vertex index; only the vertices inside the cut + margin are kept, so a reach that
## leaves and re-enters it becomes several runs (each with its `reach_starts`). Polygons whose
## bounds touch the area are kept whole; bridges and fords inside it. Pure and deterministic.


static func cut(layer: TacticalLayer, region: Rect2i, margin_m: float) -> WaterGeometry:
	var out := WaterGeometry.new()
	if layer == null or layer.region_problem(region) != "" or layer.chunk_size <= 0:
		return out
	var m := layer.metres_per_world_unit()
	var corner3 := Hex.to_world(
		MapGenerator.offset_to_axial(region.position.x, region.position.y), TerrainField.HEX_SIZE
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
	var pad := ceili(margin_m / layer.hex_spacing_m) + 2
	var first := (region.position - Vector2i(pad, pad)).clamp(Vector2i.ZERO, Vector2i.MAX)
	var last := region.end + Vector2i(pad, pad)
	var chunks: Array[WaterGeometry] = []
	@warning_ignore("integer_division")
	for cy in range(
		first.y / layer.chunk_size, mini(last.y, layer.height - 1) / layer.chunk_size + 1
	):
		@warning_ignore("integer_division")
		for cx in range(
			first.x / layer.chunk_size, mini(last.x, layer.width - 1) / layer.chunk_size + 1
		):
			var water := layer.water_chunk(Vector2i(cx, cy))
			if water != null and water.problem() == "":
				chunks.append(water)
	_reaches(chunks, corner, bounds, out)
	_polygons(chunks, corner, bounds, out)
	_crossings(chunks, corner, bounds, out)
	return out


static func _reaches(
	chunks: Array[WaterGeometry], corner: Vector2, bounds: Rect2, out: WaterGeometry
) -> void:
	# reach id -> {index: [point, width, source]}, plus its class, flags and name.
	var vertices := {}
	var info := {}
	for water in chunks:
		var first := 0
		for i in water.reach_count():
			var id := water.reach_ids[i]
			if not vertices.has(id):
				vertices[id] = {}
				info[id] = [water.reach_classes[i], water.reach_flags[i], water.reach_names[i]]
			var by_index: Dictionary = vertices[id]
			for k in water.reach_sizes[i]:
				var v := first + k
				by_index[water.reach_starts[i] + k] = [
					water.reach_points[v] - corner,
					water.reach_widths[v],
					water.reach_width_sources[v],
				]
			first += water.reach_sizes[i]
	var ids := vertices.keys()
	ids.sort()
	for id: int in ids:
		var by_index: Dictionary = vertices[id]
		var order := by_index.keys()
		order.sort()
		var run: Array = []
		var run_start := -1
		var previous := -2
		for index: int in order:
			var entry: Array = by_index[index]
			var inside := bounds.has_point(entry[0])
			if not inside or index != previous + 1:
				_emit_run(out, id, info[id], run_start, run)
				run = []
			if inside:
				if run.is_empty():
					run_start = index
				run.append(entry)
			previous = index
		_emit_run(out, id, info[id], run_start, run)


static func _emit_run(out: WaterGeometry, id: int, info: Array, start: int, run: Array) -> void:
	if run.size() < 2:
		return
	out.reach_ids.append(id)
	out.reach_starts.append(start)
	out.reach_sizes.append(run.size())
	out.reach_classes.append(info[0])
	out.reach_flags.append(info[1])
	out.reach_names.append(info[2])
	for entry: Array in run:
		out.reach_points.append(entry[0])
		out.reach_widths.append(entry[1])
		out.reach_width_sources.append(entry[2])


static func _polygons(
	chunks: Array[WaterGeometry], corner: Vector2, bounds: Rect2, out: WaterGeometry
) -> void:
	var seen := {}
	for water in chunks:
		for i in water.polygon_count():
			var id := water.polygon_ids[i]
			if seen.has(id):
				continue
			seen[id] = true
			var rings := water.polygon_rings(i)
			var box := Rect2(rings[0][0] - corner, Vector2.ZERO)
			for p in rings[0]:
				box = box.expand(p - corner)
			if not box.intersects(bounds, true):
				continue
			out.polygon_ids.append(id)
			out.polygon_kinds.append(water.polygon_kinds[i])
			out.polygon_levels.append(water.polygon_levels[i])
			out.polygon_level_sources.append(water.polygon_level_sources[i])
			out.polygon_ring_counts.append(rings.size())
			for ring in rings:
				out.ring_sizes.append(ring.size())
				for p in ring:
					out.ring_points.append(p - corner)


static func _crossings(
	chunks: Array[WaterGeometry], corner: Vector2, bounds: Rect2, out: WaterGeometry
) -> void:
	var seen := {}
	for water in chunks:
		for i in water.bridge_count():
			var p := water.bridge_positions[i] - corner
			var key := [water.bridge_way_ids[i], p]
			if seen.has(key) or not bounds.has_point(p):
				continue
			seen[key] = true
			out.bridge_way_ids.append(water.bridge_way_ids[i])
			out.bridge_kinds.append(water.bridge_kinds[i])
			out.bridge_positions.append(p)
			out.bridge_lengths.append(water.bridge_lengths[i])
		for i in water.ford_count():
			var p := water.ford_positions[i] - corner
			var key := [-1 - water.ford_way_ids[i], p]
			if seen.has(key) or not bounds.has_point(p):
				continue
			seen[key] = true
			out.ford_way_ids.append(water.ford_way_ids[i])
			out.ford_positions.append(p)
			out.ford_lengths.append(water.ford_lengths[i])
