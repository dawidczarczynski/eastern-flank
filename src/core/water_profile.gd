class_name WaterProfile
extends RefCounted
## The water surface of a WaterNetwork (TASK-223c, ADR 0034 decision 2): finds how the reaches,
## lakes and each other meet, then solves the surface of every reach. Pure and deterministic.
##
## Order: lakes first (levels from the data, adjusted where a reach links two lakes whose levels
## would make it rise or fall faster than `max_gradient`), then reaches, each after the reach it
## flows into and the reach it leaves (so a main river before its tributaries), the roots by class,
## width and length. Per reach: the DEM along the line averaged over `smoothing_m`, pinned to the
## lake level inside a lake and at an inflow / outflow, to the other reach's surface at a
## confluence; the solution follows the smoothed DEM as close as it can while never rising
## downstream and never falling faster than `max_gradient` (faster only where two pins force it).
## Where pins disagree uphill, the upstream pin is raised, so the downstream end (the one
## WaterValidator checks) always holds.

## Rounds of solve + raising drained lakes (each round raises at least one lake).
const MAX_RAISE_ROUNDS := 8
## A start this far above its lake (metres) counts as forced above it.
const RAISE_EPS_M := 0.01


## Per reach of `net`: where it ends and starts, which lake each vertex lies in. Fills
## `net.reaches[*].surface`, adjusts lake levels where needed and lists `net.junctions`.
static func solve(net: WaterNetwork, dem: Callable, s: WaterNetworkSettings) -> void:
	var topology: Array[Dictionary] = []
	for r in net.reaches.size():
		topology.append(_topology(net, r, s))
	_settle_lakes(net, topology, s)
	var roots := _roots(net)
	var raised := {}
	for round in MAX_RAISE_ROUNDS + 1:
		var state := PackedByteArray()
		state.resize(net.reaches.size())
		for r in roots:
			_visit(net, r, topology, state, dem, s)
		if round == MAX_RAISE_ROUNDS or not _raise_drained_lakes(net, topology, s, raised):
			break
	net.adjusted_lakes += raised.size()
	_junctions(net, topology)


## A lake whose outflow the solve had to start above the lake's level (the water downstream lies
## higher) is raised to that start, by at most `max_lake_raise_m`; whether any lake rose (then the
## surface is solved again, so its inflows meet the new level). Lakes only rise, so this ends.
static func _raise_drained_lakes(
	net: WaterNetwork, topology: Array[Dictionary], s: WaterNetworkSettings, raised: Dictionary
) -> bool:
	var any := false
	for r in topology.size():
		var lake: int = topology[r]["start_lake"]
		if lake < 0 or topology[r]["start_reach"] >= 0:
			continue
		var body := net.bodies[lake]
		var start := net.reaches[r].surface[0]
		var original: float = raised.get(lake, body.level)
		if start > body.level + RAISE_EPS_M and start - original <= s.max_lake_raise_m:
			raised[lake] = original
			body.level = start
			any = true
	return any


static func _topology(net: WaterNetwork, r: int, s: WaterNetworkSettings) -> Dictionary:
	var reach := net.reaches[r]
	var n := reach.points.size()
	var start := reach.points[0]
	var end := reach.points[n - 1]
	var lakes := PackedInt32Array()
	for p in reach.points:
		lakes.append(net.body_at(p, true))
	var top := {
		"end_reach": -1,
		"end_segment": 0,
		"end_t": 0.0,
		"end_lake": -1,
		"start_reach": -1,
		"start_segment": 0,
		"start_t": 0.0,
		"start_lake": -1,
		"lakes": lakes,
	}
	var box := Rect2(end, Vector2.ZERO).grow(s.join_m)
	# A continuation (a reach starting where this one ends) first, else the nearest reach.
	var best_d := INF
	for other in net.reaches_in(box):
		var d := net.reaches[other].points[0].distance_to(end)
		if other != r and d <= s.join_m and d < best_d:
			best_d = d
			top["end_reach"] = other
	if top["end_reach"] < 0:
		var near := net.nearest_reach(end, s.join_m, r)
		if not near.is_empty():
			top["end_reach"] = near["reach"]
			top["end_segment"] = near["segment"]
			top["end_t"] = near["t"]
	if top["end_reach"] < 0:
		var ahead := (end - reach.points[n - 2]).normalized() * s.lake_probe_m
		top["end_lake"] = _lake_near(net, end, ahead)
	_start_source(net, r, s, top)
	if top["start_reach"] < 0:
		var behind := (reach.points[1] - start).normalized() * -s.lake_probe_m
		top["start_lake"] = _lake_near(net, start, behind)
	return top


## The lake at `p`, on whose shore `p` lies (WaterJoins puts ends there), else at `p + offset`.
static func _lake_near(net: WaterNetwork, p: Vector2, offset: Vector2) -> int:
	var here := net.nearest_body(p, WaterJoins.ON_SHORE_M)
	return int(here["body"]) if not here.is_empty() else net.body_at(p + offset, true)


## The reach this one leaves (its start lies on it), not one that flows into this one; none when
## a reach ends at the start (this one continues it, TASK-223h).
static func _start_source(
	net: WaterNetwork, r: int, s: WaterNetworkSettings, top: Dictionary
) -> void:
	var start := net.reaches[r].points[0]
	var near := net.reaches_in(Rect2(start, Vector2.ZERO).grow(s.join_m))
	for other in near:
		var reach := net.reaches[other]
		if other != r and reach.points[reach.points.size() - 1].distance_to(start) <= s.join_m:
			return
	var best_d := INF
	for other in near:
		var reach := net.reaches[other]
		if other == r:
			continue
		for i in reach.points.size() - 1:
			var t := WaterGeom.project(start, reach.points[i], reach.points[i + 1])
			var d := reach.points[i].lerp(reach.points[i + 1], t).distance_to(start)
			if d <= s.join_m and d < best_d:
				best_d = d
				top["start_reach"] = other
				top["start_segment"] = i
				top["start_t"] = t


## The lakes each reach passes, in flow order, must not make it rise or fall faster than
## `max_gradient` between them: a lower lake that lies higher than the one above it is lowered to
## it, one that lies too far below the gap allows is raised (the DEM's shore levels of a chain of
## lakes a few metres apart are rough). Repeated until nothing changes.
static func _settle_lakes(
	net: WaterNetwork, topology: Array[Dictionary], s: WaterNetworkSettings
) -> void:
	var edges := PackedInt32Array()
	var gaps := PackedFloat32Array()
	for r in topology.size():
		var top := topology[r]
		var along := net.reaches[r].along
		var n := along.size()
		var lakes: PackedInt32Array = (top["lakes"] as PackedInt32Array).duplicate()
		if top["start_lake"] >= 0:
			lakes[0] = top["start_lake"]
		if top["end_lake"] >= 0:
			lakes[n - 1] = top["end_lake"]
		var previous := -1
		var left_at := 0.0
		for i in n:
			var lake := lakes[i]
			if lake < 0:
				continue
			if previous >= 0 and lake != previous:
				edges.append(previous)
				edges.append(lake)
				gaps.append(along[i] - left_at)
			previous = lake
			left_at = along[i]
	var changed_lakes := {}
	for _pass in net.bodies.size() + 1:
		var changed := false
		for k in gaps.size():
			var up := net.bodies[edges[2 * k]].level
			var down := net.bodies[edges[2 * k + 1]]
			var level := clampf(down.level, up - s.max_gradient * gaps[k], up)
			if absf(level - down.level) > 1e-4:
				down.level = level
				changed_lakes[edges[2 * k + 1]] = true
				changed = true
		if not changed:
			break
	net.adjusted_lakes = changed_lakes.size()


## Reach indices in root order: rivers and canals before streams and ditches, then wider, then
## longer, then by index.
static func _roots(net: WaterNetwork) -> Array[int]:
	var order: Array[int] = []
	for r in net.reaches.size():
		order.append(r)
	var rank := func(r: int) -> Array:
		var reach := net.reaches[r]
		var minor := (
			reach.reach_class == WaterGeometry.ReachClass.STREAM
			or reach.reach_class == WaterGeometry.ReachClass.DITCH
		)
		var widest := 0.0
		for w in reach.width:
			widest = maxf(widest, w)
		return [1 if minor else 0, -widest, -reach.length(), r]
	order.sort_custom(func(a: int, b: int) -> bool: return _less(rank.call(a), rank.call(b)))
	return order


static func _less(a: Array, b: Array) -> bool:
	for k in a.size():
		if a[k] != b[k]:
			return a[k] < b[k]
	return false


## Solves `r` after the reaches it depends on (0 = not visited, 1 = in progress, 2 = solved).
static func _visit(
	net: WaterNetwork,
	r: int,
	topology: Array[Dictionary],
	state: PackedByteArray,
	dem: Callable,
	s: WaterNetworkSettings
) -> void:
	if state[r] != 0:
		return
	state[r] = 1
	var top := topology[r]
	for dep: int in [top["end_reach"], top["start_reach"]]:
		if dep >= 0:
			_visit(net, dep, topology, state, dem, s)
	var reach := net.reaches[r]
	var n := reach.points.size()
	var pins := PackedFloat32Array()
	pins.resize(n)
	pins.fill(NAN)
	var lakes: PackedInt32Array = top["lakes"]
	for i in n:
		if lakes[i] >= 0:
			pins[i] = net.bodies[lakes[i]].level
	if top["start_reach"] >= 0 and state[top["start_reach"]] == 2:
		pins[0] = _level_on(net, top["start_reach"], top["start_segment"], top["start_t"])
	elif top["start_lake"] >= 0:
		pins[0] = net.bodies[top["start_lake"]].level
	if top["end_reach"] >= 0:
		if state[top["end_reach"]] == 2:
			pins[n - 1] = _level_on(net, top["end_reach"], top["end_segment"], top["end_t"])
	elif top["end_lake"] >= 0:
		pins[n - 1] = net.bodies[top["end_lake"]].level
	if (
		top["start_reach"] >= 0
		and top["end_reach"] >= 0
		and not is_nan(pins[0])
		and not is_nan(pins[n - 1])
		and pins[0] < pins[n - 1]
	):
		# A link between two reaches that would have to rise (DEM noise between them): its end
		# gives way by up to `link_step_m`, the rest of the step stays at its start (TASK-223h).
		pins[n - 1] = maxf(pins[n - 1] - s.link_step_m, pins[0])
		pins[0] = pins[n - 1]
	reach.surface = profile(reach.along, smoothed_dem(reach, dem, s), pins, s.max_gradient)
	state[r] = 2


static func _level_on(net: WaterNetwork, r: int, segment: int, t: float) -> float:
	var surface := net.reaches[r].surface
	return lerpf(surface[segment], surface[segment + 1], t)


## The DEM under every vertex, averaged over `smoothing_m` of the line (samples every
## `sample_step_m`).
static func smoothed_dem(
	reach: WaterNetwork.Reach, dem: Callable, s: WaterNetworkSettings
) -> PackedFloat32Array:
	var n := reach.points.size()
	var out := PackedFloat32Array()
	out.resize(n)
	if not dem.is_valid():
		return out
	var total := reach.length()
	var count := maxi(1, ceili(total / s.sample_step_m))
	var ds := total / count
	var prefix := PackedFloat64Array([0.0])
	for j in count + 1:
		var h := float(dem.call(WaterGeom.point_along(reach.points, reach.along, ds * j)))
		prefix.append(prefix[j] + h)
	var half := s.smoothing_m * 0.5
	for i in n:
		var d := reach.along[i]
		var j0 := clampi(ceili((d - half) / ds), 0, count)
		var j1 := clampi(floori((d + half) / ds), 0, count)
		if j1 < j0:
			j0 = clampi(roundi(d / ds), 0, count)
			j1 = j0
		out[i] = (prefix[j1 + 1] - prefix[j0]) / (j1 - j0 + 1)
	return out


## The surface along a line (cumulative distances `along`) nearest to `raw` that holds every pin
## (non-NAN entries), never rises and falls at most `gradient` per metre (more only between two pins
## that need it). Pins that rise downstream are first raised to the one below them.
static func profile(
	along: PackedFloat32Array, raw: PackedFloat32Array, pins_in: PackedFloat32Array, gradient: float
) -> PackedFloat32Array:
	var n := along.size()
	var pins := pins_in.duplicate()
	var pinned := PackedInt32Array()
	for i in n:
		if not is_nan(pins[i]):
			pinned.append(i)
	for k in range(pinned.size() - 2, -1, -1):
		pins[pinned[k]] = maxf(pins[pinned[k]], pins[pinned[k + 1]])
	var g := PackedFloat32Array()
	g.resize(maxi(n - 1, 0))
	g.fill(gradient)
	for k in pinned.size() - 1:
		var a := pinned[k]
		var b := pinned[k + 1]
		var run := along[b] - along[a]
		var need := (pins[a] - pins[b]) / run if run > 0.0 else 0.0
		if need > gradient:
			for i in range(a, b):
				g[i] = need * 1.0001
	var lo := PackedFloat32Array()
	var hi := PackedFloat32Array()
	lo.resize(n)
	hi.resize(n)
	lo.fill(-INF)
	hi.fill(INF)
	var last := NAN
	var slack := 0.0
	for i in n:
		if i > 0:
			slack += g[i - 1] * (along[i] - along[i - 1])
		if not is_nan(pins[i]):
			last = pins[i]
			slack = 0.0
		if not is_nan(last):
			hi[i] = last
			lo[i] = last - slack
	last = NAN
	slack = 0.0
	for i in range(n - 1, -1, -1):
		if i < n - 1:
			slack += g[i] * (along[i + 1] - along[i])
		if not is_nan(pins[i]):
			last = pins[i]
			slack = 0.0
		if not is_nan(last):
			lo[i] = maxf(lo[i], last)
			hi[i] = minf(hi[i], last + slack)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var low := lo[i]
		var high := hi[i]
		if i > 0:
			low = maxf(low, out[i - 1] - g[i - 1] * (along[i] - along[i - 1]))
			high = minf(high, out[i - 1])
		out[i] = high if low > high else clampf(raw[i], low, high)
	return out


static func _junctions(net: WaterNetwork, topology: Array[Dictionary]) -> void:
	for r in net.reaches.size():
		var top := topology[r]
		if top["start_reach"] >= 0:
			_junction(net, WaterNetwork.JunctionKind.CONFLUENCE, r, top["start_reach"], true)
		elif top["start_lake"] >= 0:
			_junction(net, WaterNetwork.JunctionKind.OUTFLOW, r, top["start_lake"], true)
		if top["end_reach"] >= 0:
			_junction(net, WaterNetwork.JunctionKind.CONFLUENCE, r, top["end_reach"], false)
		elif top["end_lake"] >= 0:
			_junction(net, WaterNetwork.JunctionKind.INFLOW, r, top["end_lake"], false)


static func _junction(
	net: WaterNetwork, kind: WaterNetwork.JunctionKind, r: int, other: int, at_start: bool
) -> void:
	var reach := net.reaches[r]
	var i := 0 if at_start else reach.points.size() - 1
	var junction := WaterNetwork.Junction.new()
	junction.kind = kind
	junction.position = reach.points[i]
	junction.level = reach.surface[i]
	junction.reach = r
	junction.other = other
	junction.at_start = at_start
	net.junctions.append(junction)
