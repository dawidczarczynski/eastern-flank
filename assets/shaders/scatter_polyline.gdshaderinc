// Items placed along a polyline (TASK-236, GPU_SCATTER_PATTERNS section 8): the twin of
// ScatterPolyline (src/presentation/scatter_polyline.gd). A line is a run of vec4 (x, z, distance
// from its first vertex, 0) in a storage buffer of the layer (`count` vertices from `first`); the
// "cell" of an item is its slot along the line (slot k covers [k, k + 1) x spacing), hashed with the
// line's id as (k, id), so an item is a pure function of (seed, slot, line, salt) like a grid cell.
// Needs a `scatter_line_vertex(int n)` that returns vertex n of the layer's line buffer, and
// vegetation_hash.gdshaderinc.

// ScatterPolyline.point_at: x, z of the point at distance s (clamped to the line), x, z of the
// unit tangent of its segment. Binary search for the last vertex at or before s.
vec4 scatter_polyline_at(int first, int count, float s) {
	if (count <= 0) {
		return vec4(0.0);
	}
	vec4 a = scatter_line_vertex(first);
	if (count == 1) {
		return vec4(a.x, a.y, 1.0, 0.0);
	}
	float d = clamp(s, 0.0, scatter_line_vertex(first + count - 1).z);
	int lo = 0;
	int hi = count - 2;
	while (lo < hi) {
		int mid = (lo + hi + 1) >> 1;
		if (scatter_line_vertex(first + mid).z <= d) {
			lo = mid;
		} else {
			hi = mid - 1;
		}
	}
	a = scatter_line_vertex(first + lo);
	vec4 b = scatter_line_vertex(first + lo + 1);
	float length_ab = b.z - a.z;
	float t = length_ab <= 0.0 ? 0.0 : (d - a.z) / length_ab;
	vec2 dir = b.xy - a.xy;
	dir = dir / max(length(dir), 1.0e-9);
	return vec4(mix(a.x, b.x, t), mix(a.y, b.y, t), dir.x, dir.y);
}

// ScatterPolyline.slot_point: the point of slot `cell` of line `line_id` for a layer of `spacing`,
// `jitter` (share of the spacing along the line) and `offset` to the left (+) or right (-) of the
// direction of travel; x, z of the point, x, z of the tangent.
vec4 scatter_polyline_slot(
	int first, int count, int line_id, int cell, float spacing, float jitter, float offset,
	uint seed_value, uint salt
) {
	uint h = veg_cell_hash(seed_value, ivec2(cell, line_id), salt);
	float s = (float(cell) + 0.5 + jitter * (veg_unit(h, 0) - 0.5)) * spacing;
	vec4 at = scatter_polyline_at(first, count, s);
	return vec4(at.x + at.w * offset, at.y - at.z * offset, at.z, at.w);
}
