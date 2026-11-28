class_name WaterBanks
extends RefCounted
## Bed depth, banks and current of every WaterNetwork reach once its surface is solved (TASK-223c,
## ADR 0034 decision 2). Bed depth from the width (WaterNetworkSettings table); bank height = the
## DEM `bank_probe_m` beyond the water edge above the surface; where the line bends sharper than
## `cut_bank_curvature` the outer bank is a cut bank (at least `cut_bank_min_m` high, steep) and
## the inner bank a low bank (at most `low_bank_max_m`, gentle). Current by Manning from the depth
## and the surface gradient over `smoothing_m`. Pure.


static func shape(net: WaterNetwork, dem: Callable, s: WaterNetworkSettings) -> void:
	for reach in net.reaches:
		_shape(reach, dem, s)


static func _shape(reach: WaterNetwork.Reach, dem: Callable, s: WaterNetworkSettings) -> void:
	var n := reach.points.size()
	reach.bed_depth.resize(n)
	reach.bank_height_left.resize(n)
	reach.bank_height_right.resize(n)
	reach.bank_steepness_left.resize(n)
	reach.bank_steepness_right.resize(n)
	reach.current.resize(n)
	reach.cut_bank_left.resize(n)
	reach.cut_bank_right.resize(n)
	for i in n:
		var p := reach.points[i]
		var depth := s.bed_depth(reach.width[i])
		reach.bed_depth[i] = depth
		var normal := WaterGeom.vertex_normal(reach.points, i)
		var reach_m := reach.width[i] * 0.5 + s.bank_probe_m
		var left := _bank(dem, p + normal * reach_m, reach.surface[i])
		var right := _bank(dem, p - normal * reach_m, reach.surface[i])
		var bend := curvature(reach, i, s.curvature_window_m)
		# Positive = turning right (x east, z south): the left bank is the outer one.
		var outer_left := bend > s.cut_bank_curvature
		var outer_right := bend < -s.cut_bank_curvature
		_set_bank(reach, i, true, left, outer_left, outer_right, s)
		_set_bank(reach, i, false, right, outer_right, outer_left, s)
		var grad := _gradient(reach, i, s.smoothing_m * 0.5)
		var v := pow(depth, 2.0 / 3.0) * sqrt(grad) / s.manning_n
		reach.current[i] = clampf(v, s.min_current, s.max_current)


static func _bank(dem: Callable, at: Vector2, surface: float) -> float:
	if not dem.is_valid():
		return 0.0
	return maxf(float(dem.call(at)) - surface, 0.0)


static func _set_bank(
	reach: WaterNetwork.Reach,
	i: int,
	left: bool,
	height: float,
	outer: bool,
	inner: bool,
	s: WaterNetworkSettings
) -> void:
	var steep := clampf(height / s.bank_probe_m, s.low_bank_steepness, s.cut_bank_steepness)
	if outer:
		height = maxf(height, s.cut_bank_min_m)
		steep = s.cut_bank_steepness
	elif inner:
		height = minf(height, s.low_bank_max_m)
		steep = s.low_bank_steepness
	if left:
		reach.bank_height_left[i] = height
		reach.bank_steepness_left[i] = steep
		reach.cut_bank_left[i] = 1 if outer else 0
	else:
		reach.bank_height_right[i] = height
		reach.bank_steepness_right[i] = steep
		reach.cut_bank_right[i] = 1 if outer else 0


## Signed curvature (1/m) at vertex `i` between the points `window_m` / 2 up and down the line:
## positive when the flow turns right (x east, z south), negative when it turns left.
static func curvature(reach: WaterNetwork.Reach, i: int, window_m: float) -> float:
	var p := reach.points[i]
	var half := window_m * 0.5
	var a := WaterGeom.point_along(reach.points, reach.along, reach.along[i] - half)
	var b := WaterGeom.point_along(reach.points, reach.along, reach.along[i] + half)
	var run_in := p.distance_to(a)
	var run_out := b.distance_to(p)
	if run_in < 1e-3 or run_out < 1e-3:
		return 0.0
	var d_in := (p - a) / run_in
	var d_out := (b - p) / run_out
	var angle := atan2(d_in.cross(d_out), d_in.dot(d_out))
	return angle / ((run_in + run_out) * 0.5)


## Surface drop per metre over `half_m` either side of vertex `i` (0 on a flat surface).
static func _gradient(reach: WaterNetwork.Reach, i: int, half_m: float) -> float:
	var d := reach.along[i]
	var a := maxf(d - half_m, 0.0)
	var b := minf(d + half_m, reach.length())
	if b - a < 1e-3:
		return 0.0
	return maxf(_surface_along(reach, a) - _surface_along(reach, b), 0.0) / (b - a)


static func _surface_along(reach: WaterNetwork.Reach, s: float) -> float:
	var n := reach.points.size()
	if s <= 0.0:
		return reach.surface[0]
	if s >= reach.along[n - 1]:
		return reach.surface[n - 1]
	var i := clampi(reach.along.bsearch(s) - 1, 0, n - 2)
	var span := reach.along[i + 1] - reach.along[i]
	var t := 0.0 if span <= 0.0 else (s - reach.along[i]) / span
	return lerpf(reach.surface[i], reach.surface[i + 1], t)
