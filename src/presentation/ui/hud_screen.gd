class_name HudScreen
extends Control
## A full screen of the HUD v4 look over the blurred map: a centred column that scrolls when the
## window is too low, and a footer with the buttons that always stays in view. It takes every
## click, and does not hear an answer for a moment after it appeared, so a double click made for
## the map cannot answer a question the player has not read.

const DEAF_MSEC := 500
const SIDE_EDGE := 16.0
const BOTTOM_EDGE := 12.0
const GAP := 8.0
const CENTRE := 0.46  # of the free height
const BAR_ROOM := 10.0

## Milliseconds now (tests replace it).
var clock: Callable = Time.get_ticks_msec
var body := VBoxContainer.new()
var footer := VBoxContainer.new()
## Free space kept at the top for the time line, the Menu button and a short message, design px.
var top_edge := 88.0
var _width: float
var _scroll := ScrollContainer.new()
var _inset := MarginContainer.new()
var _since := 0


func _init(width: float, brightness := HudBackdrop.BRIGHTNESS) -> void:
	_width = width
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(HudBackdrop.new(brightness))
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_inset)
	for box: VBoxContainer in [body, footer]:
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inset.add_child(body)
	add_child(footer)
	hide()
	resized.connect(place)
	body.minimum_size_changed.connect(place)
	footer.minimum_size_changed.connect(place)
	visibility_changed.connect(func() -> void: set_process_internal(visible))


## `minimum_size_changed` stays silent when the height swings and comes back within a frame, so
## the open screen also compares it itself.
func _notification(what: int) -> void:
	if what == NOTIFICATION_INTERNAL_PROCESS and size.x > 0.0:
		var wanted := minf(body.get_combined_minimum_size().y, room())
		if absf(wanted - _scroll.size.y) > 0.5:
			place()


## Shows the screen; the moment without answers starts when it was hidden or `anew`.
func appear(anew := false) -> void:
	if anew or not visible:
		_since = clock.call()
		_scroll.scroll_vertical = 0
	show()
	place()


## Whether a button or key may answer already.
func hears() -> bool:
	return visible and int(clock.call()) - _since >= DEAF_MSEC


func scroll() -> ScrollContainer:
	return _scroll


## Height the body may take, px.
func room() -> float:
	var used := HudSize.px(top_edge + BOTTOM_EDGE + GAP) + footer.get_combined_minimum_size().y
	return maxf(size.y - used, HudSize.px(60.0))


## Gives the words the width of the screen; wrapped words know their height only then.
func settle() -> void:
	var width := minf(_width * HudSize.factor(), size.x - 2.0 * SIDE_EDGE)
	_scroll.size.x = width
	footer.size.x = width
	lay_out(_scroll)
	lay_out(footer)


func place() -> void:
	if size.x <= 0.0 or not visible:
		return
	var k := HudSize.factor()
	settle()
	var width := _scroll.size.x
	var free := room()
	var wanted := body.get_combined_minimum_size().y
	var tall := minf(wanted, free)
	var bar := roundi(BAR_ROOM * k) if wanted > free else 0
	if bar != _inset.get_theme_constant(&"margin_right"):
		_inset.add_theme_constant_override(&"margin_right", bar)
	var foot := footer.get_combined_minimum_size().y
	var sum := tall + GAP * k + foot
	var top := top_edge * k
	var at := clampf(
		top + (size.y - top) * CENTRE - sum * 0.5, top, maxf(top, size.y - BOTTOM_EDGE * k - sum)
	)
	_scroll.position = Vector2((size.x - width) * 0.5, at).round()
	_scroll.size = Vector2(width, tall)
	footer.position = Vector2(_scroll.position.x, roundf(at + tall + GAP * k))
	footer.size = Vector2(width, foot)


## Gives the containers under `node` their sizes now instead of at the end of the frame.
static func lay_out(node: Control) -> void:
	if node is Container:
		node.notification(Container.NOTIFICATION_SORT_CHILDREN)
	for child in node.get_children():
		if child is Control and (child as Control).visible:
			lay_out(child)
	node.update_minimum_size()  # the height at the new width, up to the root


## Every visible text (tests).
func texts() -> Array[String]:
	var found: Array[String] = []
	for label: Label in find_children("*", "Label", true, false):
		if label.visible and label.text != "":
			found.append(label.text)
	return found


## Two controls at the two ends of a line; mirrored for the enemy's side.
static func line(first: Control, last: Control, mirrored := false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for part: Control in [last, gap, first] if mirrored else [first, gap, last]:
		row.add_child(part)
	return row
