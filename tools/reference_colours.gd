extends RefCounted
## Colour statistics of reference photo regions (TASK-250a): the HSV percentiles of the pixels
## inside a rectangle (fractions of the image) and the per-kind ranges that the crop palette is
## checked against (tests/unit/test_crop_palette.gd). Pure (Images in, numbers out);
## tests/unit/test_reference_colours.gd checks it on synthetic images,
## tools/reference_colours.sh measures docs/design/reference/regions.json.

## Pixels below this saturation have no meaningful hue and are left out of the hue statistics.
const HUE_MIN_SATURATION := 0.08
const PERCENTILES := {"p10": 0.1, "p50": 0.5, "p90": 0.9}


## {"pixels", "mean": Color (sRGB), "h"/"s"/"v": {"p10", "p50", "p90"}} of the pixels of `image`
## inside `rect` (x, y, width, height as fractions of the image size). Hue percentiles are taken
## around the circular mean hue, so reds next to 0 / 1 do not split.
static func region_stats(image: Image, rect: Rect2) -> Dictionary:
	var rgb := image.duplicate() as Image
	if rgb.get_format() != Image.FORMAT_RGB8:
		rgb.convert(Image.FORMAT_RGB8)
	var size := Vector2(rgb.get_width(), rgb.get_height())
	var from := Vector2i((rect.position * size).floor())
	var to := Vector2i((rect.end * size).floor())
	from = from.clamp(Vector2i.ZERO, Vector2i(size))
	to = to.clamp(Vector2i.ZERO, Vector2i(size))
	var hues := PackedFloat32Array()
	var sats := PackedFloat32Array()
	var vals := PackedFloat32Array()
	var sum := Vector3.ZERO
	var data := rgb.get_data()
	var width := rgb.get_width()
	var hue_vector := Vector2.ZERO
	for y in range(from.y, to.y):
		for x in range(from.x, to.x):
			var at := (y * width + x) * 3
			var c := Color8(data[at], data[at + 1], data[at + 2])
			sum += Vector3(c.r, c.g, c.b)
			sats.append(c.s)
			vals.append(c.v)
			if c.s >= HUE_MIN_SATURATION:
				hues.append(c.h)
				hue_vector += Vector2.from_angle(c.h * TAU)
	var count := sats.size()
	var mean := sum / maxf(count, 1.0)
	var centre := fposmod(hue_vector.angle() / TAU, 1.0)
	var offsets := PackedFloat32Array()
	for h in hues:
		offsets.append(_wrap(h - centre))
	var hue_stats := _percentiles(offsets)
	for key: String in hue_stats:
		hue_stats[key] = fposmod(centre + float(hue_stats[key]), 1.0)
	return {
		"pixels": count,
		"mean": Color(mean.x, mean.y, mean.z),
		"h": hue_stats,
		"s": _percentiles(sats),
		"v": _percentiles(vals),
	}


## Per kind: {"h_min", "h_max", "s_min", "s_max", "v_min", "v_max", "regions"} over the regions
## of that kind (each region a Dictionary with "kind" and the "h"/"s"/"v" percentiles): the
## lowest p10 and the highest p90. Hue bounds are unwrapped around the kind's first region, so
## h_min may be negative or h_max above 1 next to red (hue_in_range handles both).
static func kind_ranges(regions: Array) -> Dictionary:
	var out := {}
	for region: Dictionary in regions:
		var kind := str(region["kind"])
		var h: Dictionary = region["h"]
		var s: Dictionary = region["s"]
		var v: Dictionary = region["v"]
		if not out.has(kind):
			var centre: float = h["p50"]
			out[kind] = {
				"centre": centre,
				"h_min": INF,
				"h_max": -INF,
				"s_min": INF,
				"s_max": -INF,
				"v_min": INF,
				"v_max": -INF,
				"regions": 0,
			}
		var r: Dictionary = out[kind]
		var centre: float = r["centre"]
		r["h_min"] = minf(r["h_min"], centre + _wrap(float(h["p10"]) - centre))
		r["h_max"] = maxf(r["h_max"], centre + _wrap(float(h["p90"]) - centre))
		r["s_min"] = minf(r["s_min"], s["p10"])
		r["s_max"] = maxf(r["s_max"], s["p90"])
		r["v_min"] = minf(r["v_min"], v["p10"])
		r["v_max"] = maxf(r["v_max"], v["p90"])
		r["regions"] = int(r["regions"]) + 1
	for kind: String in out:
		(out[kind] as Dictionary).erase("centre")
	return out


## True when hue `h` (0..1) lies between `from` and `to` going up the hue circle (bounds may be
## unwrapped below 0 or above 1).
static func hue_in_range(h: float, from: float, to: float) -> bool:
	var span := to - from
	if span >= 1.0:
		return true
	return fposmod(h - from, 1.0) <= fposmod(span, 1.0)


## Shortest distance between two hues on the circle (0..0.5).
static func hue_distance(a: float, b: float) -> float:
	return absf(_wrap(a - b))


static func _wrap(d: float) -> float:
	return fposmod(d + 0.5, 1.0) - 0.5


static func _percentiles(values: PackedFloat32Array) -> Dictionary:
	var out := {}
	if values.is_empty():
		for key: String in PERCENTILES:
			out[key] = 0.0
		return out
	var sorted := values.duplicate()
	sorted.sort()
	for key: String in PERCENTILES:
		var at := clampi(
			int(floor(float(PERCENTILES[key]) * (sorted.size() - 1) + 0.5)), 0, sorted.size() - 1
		)
		out[key] = sorted[at]
	return out
