extends RefCounted
## Before / after screenshot comparison by tiles (TASK-235): two pictures of the same view are
## "the same" when the mean luminance of every TILE x TILE pixel tile differs by less than
## THRESHOLD (a share of full white) – a bake or a level of detail may blur a texel, but must not
## shift the brightness of a region. Pure (Images in, numbers out); tests/unit/test_tile_compare.gd
## checks it on synthetic images, tools/tile_compare.sh runs it on two PNGs.

const TILE := 64
const THRESHOLD := 0.02
## Rec. 709 luma of the stored (sRGB-coded) values.
const LUMA := Vector3(0.2126, 0.7152, 0.0722)


## Mean luma of each tile of `image`, row-major ({"columns", "rows", "means": PackedFloat32Array});
## the last row / column of tiles may be smaller.
static func tile_means(image: Image, tile := TILE) -> Dictionary:
	var columns := ceili(float(image.get_width()) / tile)
	var rows := ceili(float(image.get_height()) / tile)
	var sums := PackedFloat64Array()
	sums.resize(columns * rows)
	var counts := PackedInt32Array()
	counts.resize(columns * rows)
	var rgb := image.duplicate() as Image
	if rgb.get_format() != Image.FORMAT_RGB8:
		rgb.convert(Image.FORMAT_RGB8)
	var data := rgb.get_data()
	var width := rgb.get_width()
	for y in rgb.get_height():
		var row := (y / tile) * columns
		for x in width:
			var o := (y * width + x) * 3
			var luma := (data[o] * LUMA.x + data[o + 1] * LUMA.y + data[o + 2] * LUMA.z) / 255.0
			var k := row + x / tile
			sums[k] += luma
			counts[k] += 1
	var means := PackedFloat32Array()
	means.resize(columns * rows)
	for k in means.size():
		means[k] = sums[k] / maxi(counts[k], 1)
	return {"columns": columns, "rows": rows, "means": means}


## Compares two pictures of one size: {"ok": bool, "max": largest tile difference, "mean": mean
## tile difference, "over": tiles at or above `threshold`, "tiles": tile count, "worst":
## Vector2i tile of the largest difference, "error": "" or why nothing was compared}.
static func compare(
	before: Image, after: Image, tile := TILE, threshold := THRESHOLD
) -> Dictionary:
	if before.get_size() != after.get_size():
		return {
			"ok": false,
			"error": "sizes differ: %s vs %s" % [before.get_size(), after.get_size()],
		}
	var a := tile_means(before, tile)
	var b := tile_means(after, tile)
	var means_a: PackedFloat32Array = a["means"]
	var means_b: PackedFloat32Array = b["means"]
	var worst := 0.0
	var worst_at := Vector2i.ZERO
	var total := 0.0
	var over := 0
	for k in means_a.size():
		var difference := absf(means_a[k] - means_b[k])
		total += difference
		if difference >= threshold:
			over += 1
		if difference > worst:
			worst = difference
			worst_at = Vector2i(k % int(a["columns"]), k / int(a["columns"]))
	return {
		"ok": over == 0,
		"max": worst,
		"mean": total / maxi(means_a.size(), 1),
		"over": over,
		"tiles": means_a.size(),
		"worst": worst_at,
		"error": "",
	}


## One line for the log.
static func describe(result: Dictionary) -> String:
	if result["error"] != "":
		return "error: %s" % result["error"]
	return (
		"%s: max tile difference %.2f %% at tile %s, mean %.2f %%, %d of %d tiles >= %.0f %%"
		% [
			"ok" if result["ok"] else "DIFFERS",
			float(result["max"]) * 100.0,
			result["worst"],
			float(result["mean"]) * 100.0,
			result["over"],
			result["tiles"],
			THRESHOLD * 100.0,
		]
	)
