extends SceneTree
## tools/border_seam.sh: measures the border seam of each PNG given after "--" from its
## `<name>.border.json` (written by tools/screenshot.gd with SCREENSHOT_BORDER=1). Prints one line
## per shot and the worst window. Exit 0 = every measured shot passes, 1 = a shot fails the
## TASK-204 criterion (strip luminance differs more than 10 %), 2 = bad arguments / unreadable file.

const BorderSeam := preload("res://tools/border_seam.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("Usage: tools/border_seam.sh --measure <shot.png> [<shot.png> ...]")
		quit(2)
		return
	var failed := false
	for path in args:
		var image := Image.load_from_file(path)
		var json_path := path.get_basename() + ".border.json"
		if image == null or not FileAccess.file_exists(json_path):
			printerr("could not load %s or %s" % [path, json_path.get_file()])
			quit(2)
			return
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
		if not data is Dictionary:
			printerr("bad json %s" % json_path)
			quit(2)
			return
		var loops := _loops(data as Dictionary)
		var result := BorderSeam.measure(image, loops)
		_overlay(image, loops, path.get_basename() + ".overlay.png")
		print("%s: %s" % [path.get_file(), describe(result)])
		if bool(result["measured"]) and not bool(result["pass"]):
			failed = true
	quit(1 if failed else 0)


static func _loops(data: Dictionary) -> Array:
	var loops: Array = []
	for loop: Array in data["loops"]:
		var edges: Array = []
		for e: Variant in loop:
			if e == null:
				edges.append(null)
			else:
				edges.append({"a": _v(e["a"]), "b": _v(e["b"]), "o": _v(e["o"])})
		loops.append(edges)
	return loops


static func _v(pair: Array) -> Vector2:
	return Vector2(float(pair[0]), float(pair[1]))


static func describe(result: Dictionary) -> String:
	if not bool(result["measured"]):
		return "n/a (border visible over %d px, too short)" % int(result["length_px"])
	var worst: Dictionary = result["worst"]
	if worst.is_empty():
		return (
			"%s  luma in %.3f out %.3f diff %.1f %%  hue diff %.1f deg  over %d px (no window long enough)"
			% [
				"PASS" if bool(result["pass"]) else "FAIL",
				result["in_luma"],
				result["out_luma"],
				float(result["luma_diff"]) * 100.0,
				result["hue_diff_deg"],
				int(result["length_px"])
			]
		)
	return (
		"%s  luma in %.3f out %.3f diff %.1f %%  hue diff %.1f deg  over %d px; "
		+ (
			"worst window at (%d, %d) %d px: in %.3f out %.3f diff %.1f %%"
			% [
				"PASS" if bool(result["pass"]) else "FAIL",
				result["in_luma"],
				result["out_luma"],
				float(result["luma_diff"]) * 100.0,
				result["hue_diff_deg"],
				int(result["length_px"]),
				int(worst["at"].x),
				int(worst["at"].y),
				int(worst["length"]),
				worst["in_luma"],
				worst["out_luma"],
				float(worst["luma_diff"]) * 100.0,
			]
		)
	)


## The shot with the projected border (red) and the strips' outer limits (yellow), to check it.
static func _overlay(image: Image, loops: Array, path: String) -> void:
	var copy := image.duplicate() as Image
	for loop: Array in loops:
		for e: Variant in loop:
			if e == null:
				continue
			var a: Vector2 = e["a"]
			var b: Vector2 = e["b"]
			for t in maxi(1, ceili(a.distance_to(b))):
				var p := a.lerp(b, t / maxf(a.distance_to(b), 1.0))
				for k in [0, BorderSeam.STRIP_PX]:
					var q: Vector2 = p + (e["o"] as Vector2) * float(k)
					var x := int(q.x)
					var y := int(q.y)
					if x >= 0 and y >= 0 and x < copy.get_width() and y < copy.get_height():
						copy.set_pixel(x, y, Color.RED if k == 0 else Color.YELLOW)
	copy.save_png(path)
