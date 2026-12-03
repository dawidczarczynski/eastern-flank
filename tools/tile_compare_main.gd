extends SceneTree
## tools/tile_compare.sh: compares pairs of PNGs by tile luminance (tools/tile_compare.gd).
## Arguments after "--": <before.png> <after.png> [<before.png> <after.png> ...]. Prints one line
## per pair; exit 0 when every pair is within the threshold, 1 otherwise, 2 on bad arguments.

const TileCompare := preload("res://tools/tile_compare.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or args.size() % 2 != 0:
		printerr("Usage: tools/tile_compare.sh <before.png> <after.png> [<before> <after> ...]")
		quit(2)
		return
	var ok := true
	for k in range(0, args.size(), 2):
		var before := Image.load_from_file(args[k])
		var after := Image.load_from_file(args[k + 1])
		if before == null or after == null:
			printerr("could not load %s / %s" % [args[k], args[k + 1]])
			quit(2)
			return
		var result := TileCompare.compare(before, after)
		ok = ok and bool(result["ok"])
		print(
			(
				"%s vs %s: %s"
				% [args[k].get_file(), args[k + 1].get_file(), TileCompare.describe(result)]
			)
		)
	quit(0 if ok else 1)
