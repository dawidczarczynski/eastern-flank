extends SceneTree
## tools/reference_colours.sh (TASK-250a): measures the regions of
## docs/design/reference/regions.json with tools/reference_colours.gd, prints one line per region
## and the per-kind ranges, writes docs/design/reference/measured.json and an overlay PNG per
## photo (the measured rectangles outlined) into .screenshots/reference/. A region whose photo is
## only linked (share-alike licence, not committed) is read from the directory given after "--"
## (its "cache" file name); without it that region is skipped and its old values are kept.

const ReferenceColours := preload("res://tools/reference_colours.gd")
const DIR := "res://docs/design/reference/"
const OUT := "res://docs/design/reference/measured.json"
const OVERLAY_DIR := "res://.screenshots/reference/"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var extra := args[0] if not args.is_empty() else ""
	var regions: Array = JSON.parse_string(FileAccess.get_file_as_string(DIR + "regions.json"))
	var old := {}
	if FileAccess.file_exists(OUT):
		var previous: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OUT))
		for r: Dictionary in previous.get("regions", []):
			old[r["label"]] = r
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OVERLAY_DIR))
	var measured: Array = []
	var overlays := {}
	for region: Dictionary in regions:
		var path := ""
		if region.has("image"):
			path = ProjectSettings.globalize_path(DIR + str(region["image"]))
		elif extra != "":
			path = extra.path_join(str(region["cache"]))
		var image: Image = (
			Image.load_from_file(path) if path != "" and FileAccess.file_exists(path) else null
		)
		if image == null:
			if old.has(region["label"]):
				measured.append(old[region["label"]])
				print("%-28s kept (photo not available)" % region["label"])
			else:
				printerr("%s: no photo at '%s'" % [region["label"], path])
			continue
		var r: Array = region["rect"]
		var rect := Rect2(r[0], r[1], float(r[2]) - float(r[0]), float(r[3]) - float(r[1]))
		var stats := ReferenceColours.region_stats(image, rect)
		var h: Dictionary = stats["h"]
		var s: Dictionary = stats["s"]
		var v: Dictionary = stats["v"]
		var mean: Color = stats["mean"]
		(
			measured
			. append(
				{
					"label": region["label"],
					"kind": region["kind"],
					"photo": region.get("image", region.get("url", "")),
					"pixels": stats["pixels"],
					"mean": "#" + mean.to_html(false),
					"h": _round(h),
					"s": _round(s),
					"v": _round(v),
				}
			)
		)
		print(
			(
				"%-28s %-9s mean #%s  h %.3f/%.3f/%.3f  s %.2f/%.2f/%.2f  v %.2f/%.2f/%.2f"
				% [
					region["label"],
					region["kind"],
					mean.to_html(false),
					h["p10"],
					h["p50"],
					h["p90"],
					s["p10"],
					s["p50"],
					s["p90"],
					v["p10"],
					v["p50"],
					v["p90"]
				]
			)
		)
		var key := path.get_file().get_basename()
		if not overlays.has(key):
			overlays[key] = image
		_outline(overlays[key], rect)
	for key: String in overlays:
		(overlays[key] as Image).save_png(
			ProjectSettings.globalize_path(OVERLAY_DIR + key + ".png")
		)
	var ranges := ReferenceColours.kind_ranges(measured)
	print("\nkind       regions   hue           saturation   value")
	for kind: String in ranges:
		var k: Dictionary = ranges[kind]
		print(
			(
				"%-10s %d         %.3f-%.3f   %.2f-%.2f    %.2f-%.2f"
				% [
					kind,
					k["regions"],
					k["h_min"],
					k["h_max"],
					k["s_min"],
					k["s_max"],
					k["v_min"],
					k["v_max"]
				]
			)
		)
		for key: String in k:
			if key != "regions":
				k[key] = snappedf(k[key], 0.001)
	var file := FileAccess.open(OUT, FileAccess.WRITE)
	file.store_string(JSON.stringify({"regions": measured, "kinds": ranges}, "\t", false) + "\n")
	quit(0)


func _round(d: Dictionary) -> Dictionary:
	var out := {}
	for key: String in d:
		out[key] = snappedf(d[key], 0.001)
	return out


func _outline(image: Image, rect: Rect2) -> void:
	var size := Vector2(image.get_width(), image.get_height())
	var r := Rect2i(Vector2i(rect.position * size), Vector2i(rect.size * size))
	var w := maxi(2, image.get_width() / 400)
	for c in [Color.MAGENTA]:
		image.fill_rect(Rect2i(r.position, Vector2i(r.size.x, w)), c)
		image.fill_rect(Rect2i(r.position + Vector2i(0, r.size.y - w), Vector2i(r.size.x, w)), c)
		image.fill_rect(Rect2i(r.position, Vector2i(w, r.size.y)), c)
		image.fill_rect(Rect2i(r.position + Vector2i(r.size.x - w, 0), Vector2i(w, r.size.y)), c)
