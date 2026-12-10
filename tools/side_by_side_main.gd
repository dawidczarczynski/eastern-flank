extends SceneTree
## tools/side_by_side.sh: puts screenshot pairs next to each other in one PNG – before on the left,
## after on the right, a light bar between them – so a visual change is judged on one picture.
## Arguments after "--": <out.png> <before.png> <after.png> [<out.png> <before.png> <after.png> ...].
## An "after" of another size is resized to the "before". Exit 0, or 2 on bad arguments / a file that
## does not load or save.

const GAP := 8
const GAP_COLOR := Color(0.92, 0.92, 0.92)


static func combine(before: Image, after: Image) -> Image:
	var left := before.duplicate() as Image
	var right := after.duplicate() as Image
	left.convert(Image.FORMAT_RGB8)
	right.convert(Image.FORMAT_RGB8)
	if right.get_size() != left.get_size():
		right.resize(left.get_width(), left.get_height(), Image.INTERPOLATE_BILINEAR)
	var size := left.get_size()
	var out := Image.create(size.x * 2 + GAP, size.y, false, Image.FORMAT_RGB8)
	out.fill(GAP_COLOR)
	out.blit_rect(left, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
	out.blit_rect(right, Rect2i(Vector2i.ZERO, size), Vector2i(size.x + GAP, 0))
	return out


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or args.size() % 3 != 0:
		printerr("Usage: tools/side_by_side.sh <out.png> <before.png> <after.png> [...]")
		quit(2)
		return
	for k in range(0, args.size(), 3):
		var before := Image.load_from_file(args[k + 1])
		var after := Image.load_from_file(args[k + 2])
		if before == null or after == null:
			printerr("could not load %s / %s" % [args[k + 1], args[k + 2]])
			quit(2)
			return
		if combine(before, after).save_png(args[k]) != OK:
			printerr("could not save %s" % args[k])
			quit(2)
			return
		print("%s  (left %s, right %s)" % [args[k], args[k + 1].get_file(), args[k + 2].get_file()])
	quit(0)
