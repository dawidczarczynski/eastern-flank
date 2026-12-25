extends SceneTree
## Repetition score R (TASK-317a, tools/repetition_score.gd) of a 256 x 256 px crop of screenshots.
## godot --headless --path . --script res://tools/repetition_score_main.gd -- <x> <y>
## [--flat=<png>] <png> ... Prints per picture the score of the crop as it is: R, the lag in px
## where the pattern comes back and the contrast. --flat names the same view without any ground
## pattern (EF_LOOK_STUDY=off_all): a second line then gives the score of the crop divided by it,
## the ground pattern left after removing field shapes and shading. A missing picture or a crop
## outside it exits with 1.

const RepetitionScore := preload("res://tools/repetition_score.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var flat_path := ""
	if args.size() > 2 and args[2].begins_with("--flat="):
		flat_path = args[2].trim_prefix("--flat=")
		args.remove_at(2)
	if args.size() < 3 or not args[0].is_valid_int() or not args[1].is_valid_int():
		printerr("Usage: -- <x> <y> [--flat=<png>] <png> [<png> ...]")
		quit(2)
		return
	var at := Vector2i(args[0].to_int(), args[1].to_int())
	var flat := PackedFloat32Array()
	if flat_path != "":
		flat = _load_crop(flat_path, at)
		if flat.is_empty():
			quit(1)
			return
	var failed := false
	for path in args.slice(2):
		var luma := _load_crop(path, at)
		if luma.is_empty():
			failed = true
			continue
		_print_score("raw    ", luma, path)
		if not flat.is_empty():
			_print_score("divided", RepetitionScore.without_field_shapes(luma, flat), path)
	quit(1 if failed else 0)


## The crop's luminance, empty (with an error) without a picture the crop fits in.
func _load_crop(path: String, at: Vector2i) -> PackedFloat32Array:
	var image := Image.load_from_file(path)
	var rect := Rect2i(at, Vector2i.ONE * RepetitionScore.SIZE)
	if image == null or not Rect2i(Vector2i.ZERO, image.get_size()).encloses(rect):
		printerr("ERROR: %s: no picture, or the crop does not fit" % path)
		return PackedFloat32Array()
	return RepetitionScore.crop(image, at)


func _print_score(label: String, luma: PackedFloat32Array, path: String) -> void:
	var s := RepetitionScore.score(luma)
	print(
		(
			"%s R %.3f  lag %s  shoulder %.3f  rms %.4f  %s"
			% [label, s["r"], s["lag"], s["shoulder"], s["rms"], path]
		)
	)
