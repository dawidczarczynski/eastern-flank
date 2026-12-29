class_name RangeSight
extends RefCounted
## What direct fire can see around a point, as a polar shape (TASK-211): for `AZIMUTHS` directions
## and steps of about `STEP_M` out to the maximum range, the answer of a real ray (SightLines, the
## same line of sight the fire rules use). Traced on a worker thread (`advance`, MapOverlays) so a
## long range costs no frame; points off the map are not traced, so a range far beyond the map
## costs no more than the map. `image` is what assets/shaders/range_circles.gdshader samples,
## `sees` its reference.

const AZIMUTHS := 192
const STEP_M := 64.0
const MIN_STEPS := 8
const MAX_STEPS := 64

var from := Vector2.ZERO
var reach_m := 0.0
## Samples per direction.
var steps := 0
## AZIMUTHS rows of `steps` bytes: 255 seen, 0 blocked.
var data := PackedByteArray()
## Rays traced so far.
var traces := 0
## Set by another thread: `advance` returns soon and can go on later.
var stop := false

var _lines: SightLines
var _bounds := Rect2()
var _next := 0


## Rays from `p_from` out to `max_m` metres; `bounds_m` = the map (TacticalMap.bounds_m).
func _init(lines: SightLines, p_from: Vector2, max_m: float, bounds_m: Rect2) -> void:
	_lines = lines
	from = p_from
	_bounds = bounds_m
	# No sample needs to lie beyond the map's far corner.
	var far := 0.0
	for corner: Vector2 in [
		bounds_m.position,
		bounds_m.end,
		Vector2(bounds_m.position.x, bounds_m.end.y),
		Vector2(bounds_m.end.x, bounds_m.position.y)
	]:
		far = maxf(far, p_from.distance_to(corner))
	reach_m = minf(max_m, far)
	steps = clampi(ceili(reach_m / STEP_M), MIN_STEPS, MAX_STEPS)
	data.resize(AZIMUTHS * steps)
	data.fill(255)


func is_done() -> bool:
	return _next >= data.size()


## Traces on until all is done or `stop` is set. True when complete.
func advance() -> bool:
	var total := data.size()
	while _next < total and not stop:
		var p := sample_point(_next / steps, _next % steps)
		if _bounds.has_point(p):
			traces += 1
			if not _lines.trace(from, p):
				data[_next] = 0
		_next += 1
	return is_done()


## The metre point of sample `step` of direction `azimuth` (bearing TAU * azimuth / AZIMUTHS from
## the x axis towards y).
func sample_point(azimuth: int, step: int) -> Vector2:
	var along := (step + 0.5) * reach_m / steps
	return from + Vector2.from_angle(TAU * azimuth / AZIMUTHS) * along


## Whether the nearest sample of metre point `p` is seen.
func sees(p: Vector2) -> bool:
	var to := p - from
	var azimuth := posmod(roundi(to.angle() / TAU * AZIMUTHS), AZIMUTHS)
	var step := clampi(floori(to.length() / reach_m * steps), 0, steps - 1)
	return data[azimuth * steps + step] > 0


func image() -> Image:
	return Image.create_from_data(steps, AZIMUTHS, false, Image.FORMAT_R8, data)
