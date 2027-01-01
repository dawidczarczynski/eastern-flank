class_name StaffMapWindow
extends HudPanel
## The one window of the staff map at the left edge under the buttons (docs/design/hud_v4/
## map_windows.html): a HudPanel with a heading and the X in the top-right corner. The height
## follows the content. Subclasses only fill the content; the owner (StaffMap) keeps one window at a
## time and closes them all on a click on the map.

signal close_requested

const MARGIN := 16.0  # room kept over the ribbon, px
const CORNER := Vector2(14, 78)  # under the buttons, design px

var _close: StaffMapCloseButton


func _init(title := " ") -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_STOP
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	tab_text = title
	_close = StaffMapCloseButton.attach(self)
	_close.pressed.connect(func() -> void: close_requested.emit())
	hide()


func close_button() -> StaffMapCloseButton:
	return _close


func is_open() -> bool:
	return visible


## Hides the window; true when it was open.
func close() -> bool:
	var was_open := visible
	hide()
	return was_open


## Sizes the window to its content and puts it at the left edge, clear of the ribbon.
func dock() -> void:
	reset_size()
	position = (CORNER * HudSize.factor()).round()
	var parent := get_parent_control()
	if parent != null:
		var floor_y := parent.size.y - StaffMapInsets.bottom - MARGIN
		position.y = clampf(position.y, 8.0, maxf(floor_y - size.y, 8.0))


## Shows the window at its place.
func open() -> void:
	show()
	dock()


## Shows the window in the middle of a viewport of size `viewport`.
func open_in_the_middle(viewport: Vector2) -> void:
	show()
	reset_size()
	position = ((viewport - size) / 2.0).floor()
	queue_redraw()
