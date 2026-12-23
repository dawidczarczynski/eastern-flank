class_name RailProfile
extends RefCounted
## The height profile of a railway line (TASK-219b), pure: the terrain along the line smoothed,
## then made no steeper than the class allows, within a band around the terrain (the deepest cut
## and the highest fill, or a pinned height at a level crossing, a turnout or a bridge).
##
## The gradient is met exactly where the band allows it at all: the band's lower limit widened by
## the gradient (the highest cone standing on any limit) and its upper limit narrowed the same way
## both obey the gradient, and so does a height limited to them. Where the terrain is so steep that
## no such height exists the band wins (the track is steeper there, never buried or floating).

## Reach of the running maximum before the average: a railway rather stands on a low bank than in
## a shallow cut (drainage).
const CREST_M := 15.0


## Heights at the samples `along` (metres, ascending) over `ground`. `grade`: rise over run per
## sample, `lo` / `hi`: the band per sample (lo > hi: lo counts), `window`: averaging length.
static func solve(
	along: PackedFloat32Array,
	ground: PackedFloat32Array,
	grade: PackedFloat32Array,
	lo: PackedFloat32Array,
	hi: PackedFloat32Array,
	window: float
) -> PackedFloat32Array:
	var n := along.size()
	var crest := PackedFloat32Array()
	crest.resize(n)
	for k in n:
		var top := ground[k]
		var j := k - 1
		while j >= 0 and along[k] - along[j] <= CREST_M:
			top = maxf(top, ground[j])
			j -= 1
		j = k + 1
		while j < n and along[j] - along[k] <= CREST_M:
			top = maxf(top, ground[j])
			j += 1
		crest[k] = top
	var smooth := average(along, crest, window)
	var under := limited(along, smooth, grade, false)
	var over := limited(along, smooth, grade, true)
	var top_band := PackedFloat32Array()
	for k in n:
		top_band.append(maxf(lo[k], hi[k]))
	var least := limited(along, lo, grade, true)
	var most := limited(along, top_band, grade, false)
	var out := PackedFloat32Array()
	out.resize(n)
	for k in n:
		out[k] = clampf((under[k] + over[k]) * 0.5, minf(least[k], most[k]), most[k])
	# The average rounds the kinks where a limit starts and keeps the gradient; then the limits.
	out = average(along, out, window * 0.5)
	for k in n:
		out[k] = clampf(out[k], minf(least[k], most[k]), most[k])
		out[k] = clampf(out[k], lo[k], top_band[k])
	return out


## `values` limited to `grade`: the highest curve under them (`up` false) or the lowest over them.
static func limited(
	along: PackedFloat32Array, values: PackedFloat32Array, grade: PackedFloat32Array, up: bool
) -> PackedFloat32Array:
	var out := values.duplicate()
	var n := out.size()
	for k in range(1, n):
		var step := (along[k] - along[k - 1]) * minf(grade[k], grade[k - 1])
		out[k] = maxf(out[k], out[k - 1] - step) if up else minf(out[k], out[k - 1] + step)
	for k in range(n - 2, -1, -1):
		var step := (along[k + 1] - along[k]) * minf(grade[k], grade[k + 1])
		out[k] = maxf(out[k], out[k + 1] - step) if up else minf(out[k], out[k + 1] + step)
	return out


## Running average over `window` metres of the polyline (along, values); narrower near the ends,
## the same on both sides, so a slope stays a slope.
static func average(
	along: PackedFloat32Array, values: PackedFloat32Array, window: float
) -> PackedFloat32Array:
	var n := along.size()
	if n < 3:
		return values.duplicate()
	var area := PackedFloat64Array()
	area.resize(n)
	for k in range(1, n):
		area[k] = (area[k - 1] + 0.5 * (values[k] + values[k - 1]) * (along[k] - along[k - 1]))
	var out := PackedFloat32Array()
	out.resize(n)
	for k in n:
		var reach := minf(window * 0.5, minf(along[k] - along[0], along[n - 1] - along[k]))
		if reach < 0.01:
			out[k] = values[k]
			continue
		var a := _area_at(along, values, area, along[k] - reach)
		var b := _area_at(along, values, area, along[k] + reach)
		out[k] = (b - a) / (2.0 * reach)
	return out


static func _area_at(
	along: PackedFloat32Array, values: PackedFloat32Array, area: PackedFloat64Array, s: float
) -> float:
	var j := clampi(along.bsearch(s), 1, along.size() - 1)
	var span := along[j] - along[j - 1]
	var d := clampf(s - along[j - 1], 0.0, span)
	var v := lerpf(values[j - 1], values[j], d / maxf(span, 1e-6))
	return area[j - 1] + 0.5 * (values[j - 1] + v) * d
