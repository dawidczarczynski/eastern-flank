class_name WaterDrawn
extends RefCounted
## The drawn ground of WaterTerrain beside its single query (TASK-278): the carving of a near mesh
## vertex beside a river (`WaterTerrain.drawn_height_at`) and the batched drawn height of many
## points. Pure, static, thread-safe (reads the built terrain only).


## `t.drawn_height_at(xs[k], zs[k], step_units)` at every point, bit for bit, in one call: the
## dry-cell test inline and the DEM cells' heights as one RenderHeightfield.heights_m batch; a
## point's value does not depend on the others.
static func heights(
	t: WaterTerrain, xs: PackedFloat64Array, zs: PackedFloat64Array, step_units: float
) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(xs.size())
	var dem := PackedVector2Array()
	var at := PackedInt32Array()
	var mpu := t.metres_per_unit
	var shortcut := t.settings.carve_fade_steps * (step_units * mpu) <= t._carve_margin
	var origin := t.area.position
	var dims := t._dry_dims
	for k in xs.size():
		var p := Vector2(xs[k], zs[k]) * mpu
		var i := floori((p.x - origin.x) / WaterTerrain.DRY_CELL_M)
		var j := floori((p.y - origin.y) / WaterTerrain.DRY_CELL_M)
		var inside := i >= 0 and j >= 0 and i < dims.x and j < dims.y
		if shortcut and inside and t._dry_cells[j * dims.x + i] == WaterTerrain.DEM_CELL:
			dem.append(p)
			at.append(k)
		else:
			out[k] = t.drawn_height_at(xs[k], zs[k], step_units)
	var found := t.heightfield.heights_m(dem)
	for m in at.size():
		out[at[m]] = t.to_world_y(Vector2(found[m], 0.0).x)
	return out


## `drawn_height_at`'s carving of the ground height `h` (metres) at `p` (metres): a vertex beside a
## river lowered towards its surface, one in a narrow channel lifted to it.
static func carved(t: WaterTerrain, p: Vector2, h: float, step_units: float) -> float:
	var s := t.settings
	var cell := t._cell_index(p, s.index_cell_m, t._seg_dims)
	if cell < 0:
		return t.to_world_y(h)
	var seg := t._seg
	var end := WaterTerrain._END
	var step_m := step_units * t.metres_per_unit
	var full := s.carve_full_steps * step_m
	var fade := s.carve_fade_steps * step_m
	var narrow := s.bed_min_steps * step_m
	var lowered := h
	var lifted := -INF
	for k in range(t._seg_start[cell], t._seg_start[cell + 1]):
		var o := t._seg_list[k] * WaterTerrain.STRIDE
		var a := Vector2(seg[o], seg[o + 1])
		var b := Vector2(seg[o + 2], seg[o + 3])
		var u := WaterGeom.project(p, a, b)
		var d := a.lerp(b, u).distance_to(p)
		var e := o + 4
		var hw := lerpf(seg[e + 1], seg[e + 1 + end], u)
		var run := d - hw
		if run >= fade:
			continue
		var surface := lerpf(seg[e], seg[e + end], u)
		if h <= surface:
			if run < 0.0 and 2.0 * hw < narrow:
				lifted = maxf(lifted, surface)
			continue
		var cut := minf(h - surface, s.carve_max_m)
		lowered = minf(lowered, h - cut * (1.0 - WaterTerrain._smooth(full, fade, run)))
	if lifted > -INF:
		# In a mouth's bay (WaterMouths) the water is the lake's: never lifted above its level.
		var still := t.network.body_at(p, true)
		if still >= 0:
			lifted = minf(lifted, t.network.bodies[still].level)
	return t.to_world_y(maxf(lowered, lifted))
