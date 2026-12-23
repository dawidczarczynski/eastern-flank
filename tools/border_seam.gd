extends RefCounted
## The map-border seam as a number (TASK-228, TASK-204 criterion "no step at the border"): the
## outer hex edges of the playable map, chained into loops (world space, pure), and the comparison
## of the mean luminance / hue of a strip of pixels on each side of the border in a screenshot.
## tools/screenshot.gd (SCREENSHOT_BORDER=1) projects the loops with the render camera and writes
## them next to each PNG as `<name>.border.json`; tools/border_seam.sh measures them. Pure (hex
## coordinates and Images in, numbers out); tests/unit/test_border_seam.gd.

const LookStats := preload("res://tools/look_stats.gd")

## Rec. 709 luma of the stored (sRGB-coded) values, as tools/look_stats.gd.
const LUMA := Vector3(0.2126, 0.7152, 0.0722)
const STRIP_PX := 32
## A measured window ends after this many pixels of visible border.
const WINDOW_PX := 160
## A window shorter than this is dropped (a sliver at a corner or a screen edge).
const MIN_WINDOW_PX := 48
## TASK-204: the mean luminance of the two strips differs by at most this share.
const MAX_LUMA_DIFF := 0.10
## TASK-300: a view above MAX_LUMA_DIFF still passes when its step exceeds the landscape's own
## contrast (the same strips with the border moved 64 / 128 px each way) by at most this share:
## a bright field on one side and dark forest on the other is not a seam.
const MAX_EXCESS_OVER_NATURAL := 0.06
## HUD bars of a 1280 x 720 battle shot (as LookStats): strips never reach into them.
const HUD_TOP := 64
const HUD_BOTTOM := 80
## The minimap panel (with its MAP . ZOOM tab) of a 1280 x 720 battle shot, bottom right.
const MINIMAP_RECT := Rect2(950, 325, 330, 300)


## The gate of one view: the step is small, or it is no larger than the natural contrast of the
## landscape next to the border plus MAX_EXCESS_OVER_NATURAL. `natural` < 0 = not measured.
static func passes(luma_diff: float, natural: float) -> bool:
	if luma_diff <= MAX_LUMA_DIFF:
		return true
	return natural >= 0.0 and luma_diff - natural <= MAX_EXCESS_OVER_NATURAL


## The outer hex edges of the map as chains: an Array of loops, each an Array of
## {"a": Vector2, "b": Vector2, "out": Vector2} (world x / z, the outward unit normal), in walking
## order (b of one edge = a of the next). `coords` are the map's hex coordinates.
static func boundary_loops(coords: Array[Vector2i], size: float) -> Array:
	var present := {}
	for c in coords:
		present[c] = true
	var edges: Array[Dictionary] = []
	for c in coords:
		var centre := Hex.to_world(c, size)
		var centre2 := Vector2(centre.x, centre.z)
		for d in Hex.DIRECTIONS:
			if present.has(c + d):
				continue
			var other := Hex.to_world(c + d, size)
			var out := (Vector2(other.x, other.z) - centre2).normalized()
			var mid := centre2 + out * (size * Hex.SQRT3 * 0.5)
			var along := Vector2(-out.y, out.x) * (size * 0.5)
			edges.append({"a": mid - along, "b": mid + along, "out": out})
	return _chain(edges)


static func _key(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x * 1000.0), roundi(p.y * 1000.0))


static func _chain(edges: Array[Dictionary]) -> Array:
	var by_end := {}
	for i in edges.size():
		for end: Vector2 in [edges[i]["a"], edges[i]["b"]]:
			var k := _key(end)
			if not by_end.has(k):
				by_end[k] = []
			(by_end[k] as Array).append(i)
	var used := {}
	var loops: Array = []
	for start in edges.size():
		if used.has(start):
			continue
		var loop: Array = []
		var index := start
		var tail := _key(edges[start]["b"])
		used[start] = true
		loop.append(edges[start].duplicate())
		while true:
			var next := -1
			for j: int in by_end.get(tail, []):
				if not used.has(j):
					next = j
					break
			if next < 0:
				break
			used[next] = true
			var e := edges[next].duplicate()
			if _key(e["a"]) != tail:
				var swap: Vector2 = e["a"]
				e["a"] = e["b"]
				e["b"] = swap
			tail = _key(e["b"])
			loop.append(e)
			index = next
		loops.append(loop)
	return loops


## `loops` (boundary_loops) as seen by `camera`, in the format measure() reads: world points sit
## on the drawn ground (`ground` = Callable(x, z) -> height), pixels are scaled by `scale` (image
## size / viewport size); an edge with an end behind the camera becomes null.
static func project_loops(
	loops: Array, camera: Camera3D, ground: Callable, scale: Vector2
) -> Array:
	var result: Array = []
	for loop: Array in loops:
		var projected: Array = []
		for e: Dictionary in loop:
			var a: Vector2 = e["a"]
			var b: Vector2 = e["b"]
			var mid := (a + b) * 0.5
			var near: Vector2 = mid + (e["out"] as Vector2) * 0.5
			var pa: Variant = _screen(camera, a, ground)
			var pb: Variant = _screen(camera, b, ground)
			var pm: Variant = _screen(camera, mid, ground)
			var pn: Variant = _screen(camera, near, ground)
			if pa == null or pb == null or pm == null or pn == null:
				projected.append(null)
				continue
			var o: Vector2 = ((pn as Vector2) - (pm as Vector2)).normalized()
			projected.append({"a": (pa as Vector2) * scale, "b": (pb as Vector2) * scale, "o": o})
		result.append(projected)
	return result


static func _screen(camera: Camera3D, p: Vector2, ground: Callable) -> Variant:
	var world := Vector3(p.x, float(ground.call(p.x, p.y)), p.y)
	if camera.is_position_behind(world):
		return null
	return camera.unproject_position(world)


## Luminance and hue of `strip` pixels on each side of the projected border `loops` (an Array of
## loops, each an Array of {"a": Vector2, "b": Vector2, "o": Vector2} in image pixels, "o" the
## unit pixel direction of the outside, or null for an edge that is not visible).
## Returns {"windows": [...], "worst": {...}, "in_luma", "out_luma", "luma_diff", "hue_diff_deg",
## "length_px", "pass"}. A window is ~WINDOW_PX of visible border: {"at": Vector2 (its first
## pixel), "length", "in_luma", "out_luma", "luma_diff", "in_hue", "out_hue", "hue_diff_deg"}.
## Samples whose strips leave the picture, reach into the HUD bars,
## the minimap or the sky (rows above
## LookStats.horizon_row; hazy ground below it still counts) are skipped.
## `pass` is the whole-view criterion; "worst" is the window with the largest luminance step.
static func measure(
	image: Image, loops: Array, strip: int = STRIP_PX, window_px: int = WINDOW_PX
) -> Dictionary:
	var windows: Array[Dictionary] = []
	var horizon := LookStats.horizon_row(image)
	var total := _Acc.new()
	for loop: Array in loops:
		var acc := _Acc.new()
		for edge: Variant in loop:
			if edge == null:
				_flush(acc, windows)
				acc = _Acc.new()
				continue
			var a: Vector2 = edge["a"]
			var b: Vector2 = edge["b"]
			var o: Vector2 = edge["o"]
			var steps := maxi(1, ceili(a.distance_to(b)))
			for s in steps:
				var p := a.lerp(b, (s + 0.5) / steps)
				var pair := _strips(image, p, o, strip, horizon)
				if pair.is_empty():
					_flush(acc, windows)
					acc = _Acc.new()
					continue
				acc.add(p, pair)
				total.add(p, pair)
				if acc.n >= window_px:
					_flush(acc, windows)
					acc = _Acc.new()
		_flush(acc, windows)
	var result: Dictionary = {
		"windows": windows,
		"length_px": total.n,
		"in_luma": total.mean(0),
		"out_luma": total.mean(1),
		"worst": {},
		"luma_diff": 0.0,
		"hue_diff_deg": 0.0,
		"pass": false,
	}
	if total.n < MIN_WINDOW_PX:
		result["measured"] = false
		return result
	result["measured"] = true
	result["luma_diff"] = _rel_diff(total.mean(0), total.mean(1))
	result["hue_diff_deg"] = absf(rad_to_deg(angle_difference(total.hue(0), total.hue(1))))
	result["pass"] = float(result["luma_diff"]) <= MAX_LUMA_DIFF
	var worst: Dictionary = {}
	for w in windows:
		if worst.is_empty() or float(w["luma_diff"]) > float(worst["luma_diff"]):
			worst = w
	result["worst"] = worst
	return result


static func _rel_diff(a: float, b: float) -> float:
	return absf(a - b) / maxf(maxf(a, b), 1.0e-6)


static func _flush(acc: _Acc, windows: Array[Dictionary]) -> void:
	if acc.n < MIN_WINDOW_PX:
		return
	(
		windows
		. append(
			{
				"at": acc.first,
				"length": acc.n,
				"in_luma": acc.mean(0),
				"out_luma": acc.mean(1),
				"luma_diff": _rel_diff(acc.mean(0), acc.mean(1)),
				"in_hue": rad_to_deg(acc.hue(0)),
				"out_hue": rad_to_deg(acc.hue(1)),
				"hue_diff_deg": absf(rad_to_deg(angle_difference(acc.hue(0), acc.hue(1)))),
			}
		)
	)


## Per-side {luma sum, hue x, hue y, count} of the two strips at `p`, or [] when the sample is
## unusable. Side 0 = inside the map (against `o`), side 1 = outside.
static func _strips(image: Image, p: Vector2, o: Vector2, strip: int, horizon: int) -> Array:
	var w := image.get_width()
	var h := image.get_height()
	var top := maxi(HUD_TOP if h >= 400 else 0, horizon)
	var bottom := h - (HUD_BOTTOM if h >= 400 else 0)
	var minimap := Rect2(MINIMAP_RECT.position * (w / 1280.0), MINIMAP_RECT.size * (w / 1280.0))
	var out: Array = []
	for side: float in [-1.0, 1.0]:
		var luma := 0.0
		var hx := 0.0
		var hy := 0.0
		for k in range(1, strip + 1):
			var q: Vector2 = p + o * (float(side) * k)
			var x := int(floorf(q.x))
			var y := int(floorf(q.y))
			if x < 0 or x >= w or y < top or y >= bottom or minimap.has_point(Vector2(x, y)):
				return []
			var c := image.get_pixel(x, y)
			luma += c.r * LUMA.x + c.g * LUMA.y + c.b * LUMA.z
			hx += cos(c.h * TAU) * c.s
			hy += sin(c.h * TAU) * c.s
		out.append([luma / strip, hx / strip, hy / strip])
	return out


class _Acc:
	extends RefCounted
	var n := 0
	var first := Vector2.ZERO
	var sums: Array = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]

	func add(p: Vector2, pair: Array) -> void:
		if n == 0:
			first = p
		n += 1
		for side in 2:
			for i in 3:
				sums[side][i] += float(pair[side][i])

	func mean(side: int) -> float:
		return float(sums[side][0]) / maxf(n, 1)

	func hue(side: int) -> float:
		return atan2(float(sums[side][2]), float(sums[side][1]))
