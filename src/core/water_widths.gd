class_name WaterWidths
extends RefCounted
## The width of every WaterNetwork reach (TASK-223j, ADR 0034 decisions 1, 2, 4), after the surface
## is solved (the junction list is known). Pure and deterministic.
##
## A vertex whose width is measured (OSM tag or river area polygon) keeps it. Any other vertex
## (class default from the importer) gets a width from the upstream length of the network at that
## vertex (the reach so far plus every tributary above it, `WaterNetworkSettings.hack_width`),
## times a slow deterministic noise (+-`variation_share`) and, in a bend, up to
## `bend_widen_share` more. The centre line never moves.
## Then the mouths: a tributary ends at the bank of the reach it joins (not its centre line) and
## flares over its last `confluence_flare_widths` widths; a reach into or out of a lake flares over
## its last / first `lake_flare_widths` widths. Ditches never vary, bend or flare.

## Shortest stretch (metres) a flare gets, and the smallest piece a segment is split into.
const MIN_FLARE_M := 6.0
## Step (metres) of the search for the point where a tributary meets the bank.
const TRIM_STEP_M := 0.5
## The last metres of a tributary are kept (it keeps at least this long a last segment).
const KEEP_M := 1.0


static func shape(net: WaterNetwork, s: WaterNetworkSettings) -> void:
	var links := _links(net, s)
	var memo := {}
	for r in net.reaches.size():
		_computed_widths(net, r, links, memo, s)
	for j in net.junctions:
		var reach := net.reaches[j.reach]
		if reach.reach_class == WaterGeometry.ReachClass.DITCH:
			continue
		if j.kind == WaterNetwork.JunctionKind.CONFLUENCE and not j.at_start:
			if not links["continues"].has(j.reach):
				_flare_confluence(net, j, s)
		elif j.kind != WaterNetwork.JunctionKind.CONFLUENCE and _still(net, j.other):
			_flare_lake(reach, j.at_start, s)


## Smooth value noise -1..1 along a reach: the same reach id and distance always give the same
## value; neighbouring lattice points `wavelength_m` apart are blended with a smoothstep.
static func noise(reach_id: int, along_m: float, wavelength_m: float) -> float:
	var x := maxf(along_m, 0.0) / wavelength_m
	var k := floori(x)
	var t := smoothstep(0.0, 1.0, x - k)
	return lerpf(_lattice(reach_id, k), _lattice(reach_id, k + 1), t)


static func _lattice(reach_id: int, k: int) -> float:
	var h := ((absi(reach_id) * 73856093) ^ (k * 19349663) ^ 0x5BD1E995) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 32767.5 - 1.0


## Upstream length (metres) at each vertex of reach `r`.
static func upstream_lengths(
	net: WaterNetwork, r: int, links: Dictionary, memo: Dictionary, s: WaterNetworkSettings
) -> PackedFloat32Array:
	var reach := net.reaches[r]
	var out := PackedFloat32Array()
	var base := _start_upstream(net, r, links, memo, s)
	var joins: Array = links["tributaries"].get(r, [])
	for i in reach.points.size():
		var total := base + reach.along[i]
		for join: Dictionary in joins:
			var t := clampf((reach.along[i] - float(join["along"])) / s.confluence_ramp_m, 0.0, 1.0)
			total += (
				_end_upstream(net, int(join["reach"]), links, memo, s) * smoothstep(0.0, 1.0, t)
			)
		out.append(total)
	return out


static func _computed_widths(
	net: WaterNetwork, r: int, links: Dictionary, memo: Dictionary, s: WaterNetworkSettings
) -> void:
	var reach := net.reaches[r]
	var upstream := upstream_lengths(net, r, links, memo, s)
	var ditch := reach.reach_class == WaterGeometry.ReachClass.DITCH
	var chain := _chain_position(net, r, links)
	var c := clampi(reach.reach_class, 0, WaterNetworkSettings.CLASS_COUNT - 1)
	for i in reach.points.size():
		if reach.width_source[i] != WaterGeometry.WidthSource.CLASS_DEFAULT:
			continue
		var width := s.hack_width(upstream[i], reach.reach_class)
		if not ditch:
			var wave := noise(
				chain["id"], chain["offset"] + reach.along[i], s.variation_wavelength_m
			)
			var bend := absf(WaterBanks.curvature(reach, i, s.curvature_window_m))
			var bulge := smoothstep(0.0, 1.0, bend / s.cut_bank_curvature)
			width *= (1.0 + s.variation_share * wave) * (1.0 + s.bend_widen_share * bulge)
			width = clampf(width, s.class_min_width_m[c], s.class_max_width_m[c])
		reach.width[i] = width


## Where reach `r` lies in its chain of continuations: {id: the first reach's id, offset: metres
## before `r` starts}, so the noise runs on across the joins instead of restarting.
static func _chain_position(net: WaterNetwork, r: int, links: Dictionary) -> Dictionary:
	var offset := 0.0
	var first := r
	var seen := {r: true}
	while links["continued"].has(first):
		var before: int = links["continued"][first]
		if seen.has(before):
			break
		seen[before] = true
		offset += net.reaches[before].length()
		first = before
	return {"id": net.reaches[first].id, "offset": offset}


## What flows into whom: {"continues": {reach: next reach} (a reach that ends where another starts),
## "continued": {reach: the reach before it}, "tributaries": {reach: [{reach, along}]} (reaches
## that end on its side), "outflow": {reach: true} (starts at a lake)}.
static func _links(net: WaterNetwork, s: WaterNetworkSettings) -> Dictionary:
	var continues := {}
	var continued := {}
	var tributaries := {}
	var outflow := {}
	for j in net.junctions:
		if j.kind == WaterNetwork.JunctionKind.OUTFLOW and j.at_start:
			outflow[j.reach] = true
		elif j.kind == WaterNetwork.JunctionKind.CONFLUENCE and not j.at_start:
			var other := net.reaches[j.other]
			# A reach ending at the start of an already continued reach is a tributary of it.
			if other.points[0].distance_to(j.position) <= s.join_m and not continued.has(j.other):
				continues[j.reach] = j.other
				continued[j.other] = j.reach
				continue
			var near := _nearest_on(other, j.position)
			var list: Array = tributaries.get(j.other, [])
			list.append({"reach": j.reach, "along": near["along"]})
			tributaries[j.other] = list
	return {
		"continues": continues,
		"continued": continued,
		"tributaries": tributaries,
		"outflow": outflow
	}


static func _start_upstream(
	net: WaterNetwork, r: int, links: Dictionary, memo: Dictionary, s: WaterNetworkSettings
) -> float:
	if links["continued"].has(r):
		return _end_upstream(net, links["continued"][r], links, memo, s)
	if links["outflow"].has(r):
		return s.lake_outflow_upstream_m
	return 0.0


## Upstream length at the end of reach `r`; a reach that depends on itself counts for 0 there.
static func _end_upstream(
	net: WaterNetwork, r: int, links: Dictionary, memo: Dictionary, s: WaterNetworkSettings
) -> float:
	if memo.has(r):
		return memo[r]
	memo[r] = 0.0  # in progress: a loop in the network adds nothing
	var total := _start_upstream(net, r, links, memo, s) + net.reaches[r].length()
	for join: Dictionary in links["tributaries"].get(r, []):
		total += _end_upstream(net, int(join["reach"]), links, memo, s)
	memo[r] = total
	return total


## The point of `reach`'s line nearest to `p`: {distance, width, along, point}.
static func _nearest_on(reach: WaterNetwork.Reach, p: Vector2) -> Dictionary:
	var best := {"distance": INF, "width": 0.0, "along": 0.0, "point": p}
	for i in reach.points.size() - 1:
		var t := WaterGeom.project(p, reach.points[i], reach.points[i + 1])
		var q := reach.points[i].lerp(reach.points[i + 1], t)
		var d := q.distance_to(p)
		if d < float(best["distance"]):
			best = {
				"distance": d,
				"width": lerpf(reach.width[i], reach.width[i + 1], t),
				"along": lerpf(reach.along[i], reach.along[i + 1], t),
				"point": q,
			}
	return best


static func _still(net: WaterNetwork, body: int) -> bool:
	return (
		body >= 0
		and body < net.bodies.size()
		and net.bodies[body].kind == WaterGeometry.PolygonKind.STILL
	)


## A tributary: its end moves back to the bank of the reach it joins (the flared end cross-section
## clear of that reach's water, never more than `join_m` from its line), then it flares.
static func _flare_confluence(
	net: WaterNetwork, j: WaterNetwork.Junction, s: WaterNetworkSettings
) -> void:
	var reach := net.reaches[j.reach]
	var main := net.reaches[j.other]
	var n := reach.points.size()
	var flared := 1.0 + s.confluence_flare_share
	var end_half := reach.width[n - 1] * 0.5 * flared
	var q := reach.points[n - 2]
	var e := reach.points[n - 1]
	var seg := q.distance_to(e)
	var dir := (e - q) / seg
	var side := dir.orthogonal() * end_half
	var back_max := minf(seg - KEEP_M, s.join_m - 0.5)
	var back := 0.0
	var best := 0.0
	while back <= back_max:
		var c := e - dir * back
		if _nearest_on(main, c)["distance"] > s.join_m - 0.5:
			break
		best = back
		if _clear_of(main, c, side):
			break
		back += TRIM_STEP_M
	if best > 0.0:
		var c := e - dir * best
		reach.points[n - 1] = c
		reach.along[n - 1] = reach.along[n - 2] + q.distance_to(c)
		j.position = c
	_flare_end(reach, false, s.confluence_flare_widths, s.confluence_flare_share)


## True when the cross-section through `c` (half extent `side`) lies outside `main`'s water.
static func _clear_of(main: WaterNetwork.Reach, c: Vector2, side: Vector2) -> bool:
	for p in [c, c + side, c - side]:
		var near := _nearest_on(main, p)
		if float(near["distance"]) < float(near["width"]) * 0.5:
			return false
	return true


static func _flare_lake(reach: WaterNetwork.Reach, at_start: bool, s: WaterNetworkSettings) -> void:
	_flare_end(reach, at_start, s.lake_flare_widths, s.lake_flare_share)


## Widens the last (`at_start` false) or first stretch of `reach`, `widths` times its width there,
## linearly from 1 to 1 + `share` at the end; the stretch gets a vertex at its start.
static func _flare_end(
	reach: WaterNetwork.Reach, at_start: bool, widths: float, share: float
) -> void:
	var total := reach.length()
	var end_i := 0 if at_start else reach.points.size() - 1
	var length := minf(maxf(widths * reach.width[end_i], MIN_FLARE_M), total * 0.5)
	if length <= 0.0:
		return
	_insert_vertex(reach, length if at_start else total - length)
	total = reach.length()
	for i in reach.points.size():
		var away := reach.along[i] if at_start else total - reach.along[i]
		if away < length:
			reach.width[i] *= 1.0 + share * (1.0 - away / length)


## Splits the segment holding distance `d` along the reach with a vertex there (every per-vertex
## array interpolated) unless one lies within 1 m of it already.
static func _insert_vertex(reach: WaterNetwork.Reach, d: float) -> void:
	for i in reach.points.size() - 1:
		var a := reach.along[i]
		var b := reach.along[i + 1]
		if d <= a + 1.0 or d >= b - 1.0:
			continue
		var t := (d - a) / (b - a)
		reach.points.insert(i + 1, reach.points[i].lerp(reach.points[i + 1], t))
		reach.along.insert(i + 1, d)
		reach.width.insert(i + 1, lerpf(reach.width[i], reach.width[i + 1], t))
		reach.width_source.insert(i + 1, reach.width_source[i])
		reach.surface.insert(i + 1, lerpf(reach.surface[i], reach.surface[i + 1], t))
		return
