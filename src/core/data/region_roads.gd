class_name RegionRoads
extends RefCounted
## The real roads (TASK-202) of a TacticalLayer cut: one RoadGeometry in the frame of the cut
## (metres from the centre of its tile (0, 0), as `TacticalLayer.region_grid`) gathered from every
## chunk the cut and `margin_m` around it touch, like RegionWater. Runs of neighbouring chunks are
## joined by their vertex index; only the vertices inside the cut + margin are kept, so a way that
## leaves and re-enters it becomes several runs (each with its `run_starts`). Pure and
## deterministic.


static func cut(layer: TacticalLayer, region: Rect2i, margin_m: float) -> RoadGeometry:
	var out := RoadGeometry.new()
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
	var chunks: Array[RoadGeometry] = []
	@warning_ignore("integer_division")
	for cy in range(
		first.y / layer.chunk_size, mini(last.y, layer.height - 1) / layer.chunk_size + 1
	):
		@warning_ignore("integer_division")
		for cx in range(
			first.x / layer.chunk_size, mini(last.x, layer.width - 1) / layer.chunk_size + 1
		):
			var roads := layer.roads_chunk(Vector2i(cx, cy))
			if roads != null and roads.problem() == "":
				chunks.append(roads)
	_runs(chunks, corner, bounds, out)
	return out


static func _runs(
	chunks: Array[RoadGeometry], corner: Vector2, bounds: Rect2, out: RoadGeometry
) -> void:
	# way id -> {vertex index: point}, plus the way's attributes.
	var vertices := {}
	var info := {}
	for roads in chunks:
		var first := 0
		for i in roads.run_count():
			var id := roads.run_way_ids[i]
			if not vertices.has(id):
				vertices[id] = {}
				info[id] = [
					roads.run_classes[i],
					roads.run_surfaces[i],
					roads.run_widths[i],
					roads.run_width_sources[i],
					roads.run_flags[i],
					roads.run_layers[i],
				]
			var by_index: Dictionary = vertices[id]
			for k in roads.run_sizes[i]:
				by_index[roads.run_starts[i] + k] = roads.run_points[first + k] - corner
			first += roads.run_sizes[i]
	var ids := vertices.keys()
	ids.sort()
	for id: int in ids:
		var by_index: Dictionary = vertices[id]
		var order := by_index.keys()
		order.sort()
		var run := PackedVector2Array()
		var run_start := -1
		var previous := -2
		for index: int in order:
			var point: Vector2 = by_index[index]
			var inside := bounds.has_point(point)
			if not inside or index != previous + 1:
				_emit_run(out, id, info[id], run_start, run)
				run = PackedVector2Array()
			if inside:
				if run.is_empty():
					run_start = index
				run.append(point)
			previous = index
		_emit_run(out, id, info[id], run_start, run)


static func _emit_run(
	out: RoadGeometry, id: int, info: Array, start: int, run: PackedVector2Array
) -> void:
	if run.size() < 2:
		return
	out.run_way_ids.append(id)
	out.run_starts.append(start)
	out.run_sizes.append(run.size())
	out.run_classes.append(info[0])
	out.run_surfaces.append(info[1])
	out.run_widths.append(info[2])
	out.run_width_sources.append(info[3])
	out.run_flags.append(info[4])
	out.run_layers.append(info[5])
	out.run_points.append_array(run)
