extends RefCounted
## Look numbers of a battle screenshot (TASK-253a): contrast, saturation and hue of bands of the
## picture, so a light / haze pass is judged on numbers and not only by eye (the agent cannot see
## the game window). Pure (Images in, numbers out); tests/unit/test_look_stats.gd checks it on
## synthetic images, tools/look_stats.sh prints the numbers of PNGs.
##
## Bands of a shot (rows, top to bottom): HUD_TOP rows of top bar, the sky down to `horizon`, the
## terrain from `horizon` to the bottom bar (HUD_BOTTOM rows). The far band is the top third of the
## terrain, the near band its bottom third.

## Rec. 709 luma of the stored (sRGB-coded) values, as tools/tile_compare.gd.
const LUMA := Vector3(0.2126, 0.7152, 0.0722)
## HUD bars of a 1280 x 720 battle shot (top: side panel, bottom: tile info / end turn).
const HUD_TOP := 64
const HUD_BOTTOM := 80
## A row is sky while at least this share of its pixels is sky-like (sky_like()).
const SKY_ROW_SHARE := 0.6


## Per-pixel values of `image` inside `rect` (clipped): {"luma", "sat", "hue_x", "hue_y", "n"} as
## PackedFloat32Arrays (hue as a unit vector weighted by saturation, for a circular mean).
static func _pixels(image: Image, rect: Rect2i) -> Dictionary:
	var rgb := image.duplicate() as Image
	if rgb.get_format() != Image.FORMAT_RGB8:
		rgb.convert(Image.FORMAT_RGB8)
	var area := rect.intersection(Rect2i(Vector2i.ZERO, rgb.get_size()))
	var data := rgb.get_data()
	var width := rgb.get_width()
	var luma := PackedFloat32Array()
	var sat := PackedFloat32Array()
	var hue_x := PackedFloat32Array()
	var hue_y := PackedFloat32Array()
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var o := (y * width + x) * 3
			var c := Color8(data[o], data[o + 1], data[o + 2])
			luma.append(c.r * LUMA.x + c.g * LUMA.y + c.b * LUMA.z)
			sat.append(c.s)
			hue_x.append(cos(c.h * TAU) * c.s)
			hue_y.append(sin(c.h * TAU) * c.s)
	return {"luma": luma, "sat": sat, "hue_x": hue_x, "hue_y": hue_y, "n": luma.size()}


static func _mean(values: PackedFloat32Array) -> float:
	var total := 0.0
	for v in values:
		total += v
	return total / maxi(values.size(), 1)


## Standard deviation of the luma inside `rect` (0 = flat; half black / half white = 0.5).
static func luma_std(image: Image, rect: Rect2i) -> float:
	var luma: PackedFloat32Array = _pixels(image, rect)["luma"]
	var mean := _mean(luma)
	var total := 0.0
	for v in luma:
		total += (v - mean) * (v - mean)
	return sqrt(total / maxi(luma.size(), 1))


## Summary of `rect`: mean / std-dev / 5th and 95th percentile of luma, mean HSV saturation and the
## saturation-weighted mean hue in degrees (0..360; -1 when the area is grey).
static func band(image: Image, rect: Rect2i) -> Dictionary:
	var p := _pixels(image, rect)
	var luma: PackedFloat32Array = p["luma"]
	if luma.is_empty():
		return {"luma": 0.0, "std": 0.0, "p05": 0.0, "p95": 0.0, "sat": 0.0, "hue": -1.0}
	var mean := _mean(luma)
	var total := 0.0
	for v in luma:
		total += (v - mean) * (v - mean)
	var sorted := luma.duplicate()
	sorted.sort()
	var hx := _mean(p["hue_x"])
	var hy := _mean(p["hue_y"])
	var hue := -1.0
	if Vector2(hx, hy).length() > 0.005:
		hue = fposmod(rad_to_deg(atan2(hy, hx)), 360.0)
	return {
		"luma": mean,
		"std": sqrt(total / luma.size()),
		"p05": sorted[int(0.05 * (sorted.size() - 1))],
		"p95": sorted[int(0.95 * (sorted.size() - 1))],
		"sat": _mean(p["sat"]),
		"hue": hue,
	}


## Whether a pixel reads as sky: bright, blue the largest channel (clear sky and the light haze).
static func sky_like(c: Color) -> bool:
	return c.b >= c.g and c.b >= c.r and c.get_luminance() > 0.45


## First row below the HUD top bar that is no longer sky (SKY_ROW_SHARE of its pixels sky-like);
## HUD_TOP when the shot shows no sky.
static func horizon_row(image: Image) -> int:
	var bottom := image.get_height() - HUD_BOTTOM
	for y in range(HUD_TOP, bottom):
		var sky := 0
		var w := image.get_width()
		for x in range(0, w, 4):
			if sky_like(image.get_pixel(x, y)):
				sky += 1
		if float(sky) < SKY_ROW_SHARE * ceilf(w / 4.0):
			return y
	return bottom


## All bands of a battle shot: {"horizon", "view", "sky", "terrain", "far", "near"} (band() of
## each; "view" is the whole picture between the HUD bars, fixed for before / after compares even
## when the haze moves the detected horizon; "sky" is empty when the shot shows none).
static func shot(image: Image) -> Dictionary:
	var w := image.get_width()
	var bottom := image.get_height() - HUD_BOTTOM
	var horizon := horizon_row(image)
	var third := maxi((bottom - horizon) / 3, 1)
	return {
		"horizon": horizon,
		"view": band(image, Rect2i(0, HUD_TOP, w, bottom - HUD_TOP)),
		"sky": band(image, Rect2i(0, HUD_TOP, w, horizon - HUD_TOP)),
		"terrain": band(image, Rect2i(0, horizon, w, bottom - horizon)),
		"far": band(image, Rect2i(0, horizon, w, third)),
		"near": band(image, Rect2i(0, bottom - third, w, third)),
	}


## One line per band for the log.
static func describe(result: Dictionary) -> String:
	var lines := PackedStringArray(["horizon row %d" % int(result["horizon"])])
	for key: String in ["view", "sky", "terrain", "far", "near"]:
		var b: Dictionary = result[key]
		lines.append(
			(
				"  %-7s luma %.3f  std %.3f  p05 %.3f  p95 %.3f  sat %.3f  hue %.0f"
				% [key, b["luma"], b["std"], b["p05"], b["p95"], b["sat"], b["hue"]]
			)
		)
	return "\n".join(lines)
