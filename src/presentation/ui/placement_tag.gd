class_name PlacementTag
extends FramedPanel
## The verdict on the place under the cursor in the deployment phase (HUD v3 README §10), beside the
## cursor. Keeps the earlier look until TASK-346f. Ignores the mouse.

const OFFSET := Vector2(22, 18)
const EDGE := 8.0

var _grid: GridContainer


func _init() -> void:
	super()
	name = "PlacementTag"
	chamfers = Vector4(8, 0, 8, 0)
	fill = UiPalette.PANEL_STRONG
	line_color = UiPalette.AMBER_BORDER
	padding = Vector2(9, 6)
	_grid = GridContainer.new()
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid.columns = 1
	_grid.add_theme_constant_override(&"v_separation", 2)
	add_child(_grid)
	hide()


## Top-left of a `tag` sized tag for the cursor at `mouse`: below-right of it, flipped left / up
## when it would leave the viewport.
static func placement(mouse: Vector2, viewport: Vector2, tag: Vector2) -> Vector2:
	var x := mouse.x + OFFSET.x
	if x + tag.x > viewport.x - EDGE:
		x = mouse.x - OFFSET.x - tag.x
	var y := mouse.y + OFFSET.y
	if y + tag.y > viewport.y - EDGE:
		y = mouse.y - OFFSET.y - tag.y
	return Vector2(maxf(x, EDGE), maxf(y, EDGE))


## `title` with a tick or a cross in the ok / bad colour over a muted `detail`; both already
## translated.
func show_status(ok: bool, title: String, detail: String) -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	var colour := UiPalette.HP_HIGH if ok else UiPalette.HP_LOW
	line_color = Color(colour, 0.6)
	var head := _label(HudTheme.mono(600), 12, colour)
	head.text = "%s %s" % ["✓" if ok else "✕", title.to_upper()]
	_grid.add_child(head)
	if detail != "":
		var line := _label(HudTheme.mono(500), 11, UiPalette.HUD_MUTED)
		line.text = detail
		_grid.add_child(line)
	reset_size()


func tag_size() -> Vector2:
	return get_combined_minimum_size()


func _label(font: Font, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override(&"font", font)
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label
