extends SceneTree
## Colours of hand-marked regions (TASK-317a): ground, sunlit wall, shaded wall, vegetation, far
## distance ... of the reference stills and of our renders, side by side.
## godot --headless --path . --script res://tools/look_colours_main.gd -- <regions.json> <out.json>
## <set>=<dir> [...] The regions file lists {"set", "image", "kind", "rect": [x0, y0, x1, y1] as
## fractions}; a region is measured for every <set>=<dir> given with its set name (several
## directories: one per look). The output holds per directory, kind and region the mean colour,
## luminance, saturation and hue.

const ReferenceColours := preload("res://tools/reference_colours.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		printerr("Usage: -- <regions.json> <out.json> <set>=<dir> [<set>=<dir> ...]")
		quit(2)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not parsed is Array:
		printerr("ERROR: %s holds no list of regions" % args[0])
		quit(1)
		return
	var regions: Array = parsed
	var measured: Array = []
	var failed := false
	for source in args.slice(2):
		var set_name := source.get_slice("=", 0)
		var directory := source.get_slice("=", 1)
		for region: Dictionary in regions:
			if region["set"] != set_name:
				continue
			var image := Image.load_from_file(directory.path_join(region["image"]))
			if image == null:
				printerr("ERROR: no picture %s in %s" % [region["image"], directory])
				failed = true
				continue
			var r: Array = region["rect"]
			var rect := Rect2(r[0], r[1], float(r[2]) - float(r[0]), float(r[3]) - float(r[1]))
			var mean: Color = ReferenceColours.region_stats(image, rect)["mean"]
			var luma := 0.2126 * mean.r + 0.7152 * mean.g + 0.0722 * mean.b
			var row := {
				"source": directory.get_file(),
				"image": region["image"],
				"kind": region["kind"],
				"mean": "#" + mean.to_html(false),
				"luminance": snappedf(luma, 0.001),
				"saturation": snappedf(mean.s, 0.001),
				"hue_deg": roundi(mean.h * 360.0),
			}
			measured.append(row)
			print(
				(
					"%-12s %-10s %-34s %s  L %.2f  S %.2f  H %3d"
					% [
						row["source"],
						row["kind"],
						row["image"],
						row["mean"],
						row["luminance"],
						row["saturation"],
						row["hue_deg"],
					]
				)
			)
	if failed:
		quit(1)
		return
	var file := FileAccess.open(args[1], FileAccess.WRITE)
	if file == null:
		printerr(
			"ERROR: cannot write %s (%s)" % [args[1], error_string(FileAccess.get_open_error())]
		)
		quit(1)
		return
	file.store_string(JSON.stringify(measured, "\t") + "\n")
	quit(0)
