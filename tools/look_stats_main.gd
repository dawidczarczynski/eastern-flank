extends SceneTree
## tools/look_stats.sh: prints the look numbers (tools/look_stats.gd) of each PNG given after "--".
## Exit 0, or 2 on bad arguments / a file that does not load.

const LookStats := preload("res://tools/look_stats.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("Usage: tools/look_stats.sh <shot.png> [<shot.png> ...]")
		quit(2)
		return
	for path in args:
		var image := Image.load_from_file(path)
		if image == null:
			printerr("could not load %s" % path)
			quit(2)
			return
		print("%s: %s" % [path.get_file(), LookStats.describe(LookStats.shot(image))])
	quit(0)
