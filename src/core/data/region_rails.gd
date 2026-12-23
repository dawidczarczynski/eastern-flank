class_name RegionRails
extends RefCounted
## The real railway lines (TASK-305) of a TacticalLayer cut: one RailGeometry in the frame of the
## cut (metres from the centre of its tile (0, 0)), like RegionRoads for the roads. The runs of
## neighbouring chunks are joined by line id and vertex index and cut off exactly at the cut's
## rectangle grown by MARGIN_M (a straight track has a kilometre between two vertices). Sorted by
## (line id, vertex index); pure and deterministic.

const MARGIN_M := 20.0


static func cut(layer: TacticalLayer, region: Rect2i) -> RailGeometry:
	var out := RailGeometry.new()
	if layer == null or layer.region_problem(region) != "" or layer.chunk_size <= 0:
		return out
	var m := layer.metres_per_world_unit()
	var corner3 := Hex.to_world(
		MapTiles.offset_to_axial(region.position.x, region.position.y), Hex.SIZE
	)
	var corner := Vector2(corner3.x, corner3.z) * m
	var half := Hex.SQRT3 * 0.5
	var bounds := (
		Rect2(
			Vector2(-half, -1.0) * m,
			Vector2(Hex.SQRT3 * region.size.x + half, 1.5 * (region.size.y - 1) + 2.0) * m
		)
		. grow(MARGIN_M)
	)
	# A chunk stores every segment that comes within a hex of its own hexes, so those of the cut do.
	var last := region.end - Vector2i.ONE
	# Line id -> {index of a segment's first vertex: [from, to, chunk geometry, its run]}.
	var segments := {}
	@warning_ignore("integer_division")
	for cy in range(region.position.y / layer.chunk_size, last.y / layer.chunk_size + 1):
		@warning_ignore("integer_division")
		for cx in range(region.position.x / layer.chunk_size, last.x / layer.chunk_size + 1):
			var rails := layer.rails_chunk(Vector2i(cx, cy))
			if rails != null and rails.problem() == "":
				_collect(rails, corner, bounds, segments)
	var ids := segments.keys()
	ids.sort()
	for id: int in ids:
		_append_line(out, id, segments[id])
	return out


static func _collect(
	rails: RailGeometry, corner: Vector2, bounds: Rect2, segments: Dictionary
) -> void:
	var first := 0
	for i in rails.run_count():
		var size := rails.run_sizes[i]
		for k in range(1, size):
			var a := rails.run_points[first + k - 1] - corner
			var b := rails.run_points[first + k] - corner
			var part := clipped(a, b, bounds)
			if part.x >= part.y:
				continue
			var by_index: Dictionary = segments.get_or_add(rails.run_ids[i], {})
			by_index[rails.run_starts[i] + k - 1] = [
				a if part.x <= 0.0 else a.lerp(b, part.x),
				b if part.y >= 1.0 else a.lerp(b, part.y),
				rails,
				i
			]
		first += size


## The runs of one line: a new one where a segment is missing, was cut off or has other attributes.
static func _append_line(out: RailGeometry, id: int, by_index: Dictionary) -> void:
	var order := by_index.keys()
	order.sort()
	var run := PackedVector2Array()
	var start := -1
	var before: Array = []
	var previous := -2
	for index: int in order:
		var segment: Array = by_index[index]
		var joined: bool = (
			index == previous + 1
			and before[1] == segment[0]
			and _alike(before[2], before[3], segment[2], segment[3])
		)
		if not joined:
			if run.size() >= 2:
				out.add_run(before[2], before[3], id, start, run)
			run = PackedVector2Array([segment[0]])
			start = index
		run.append(segment[1])
		before = segment
		previous = index
	if run.size() >= 2:
		out.add_run(before[2], before[3], id, start, run)


static func _alike(a: RailGeometry, i: int, b: RailGeometry, j: int) -> bool:
	return (
		a.run_classes[i] == b.run_classes[j]
		and a.run_tracks[i] == b.run_tracks[j]
		and a.run_flags[i] == b.run_flags[j]
		and a.run_layers[i] == b.run_layers[j]
	)


## The part of the segment a -> b inside `bounds` as shares (from, to) of it; from >= to: none.
static func clipped(a: Vector2, b: Vector2, bounds: Rect2) -> Vector2:
	var span := Vector2(0.0, 1.0)
	for axis in 2:
		var d := b[axis] - a[axis]
		var low := bounds.position[axis] - a[axis]
		var high := bounds.end[axis] - a[axis]
		if absf(d) < 1e-9:
			if low > 0.0 or high < 0.0:
				return Vector2(1.0, 0.0)
			continue
		span.x = maxf(span.x, minf(low / d, high / d))
		span.y = minf(span.y, maxf(low / d, high / d))
	return span
