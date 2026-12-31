class_name StaffMapScrollWindow
extends StaffMapWindow
## A glass window at the left of the staff map whose lines scroll when they would reach the ribbon
## (support from abroad, journal, goals). Subclasses fill `_column`; what they add to `_head`
## before it stays above the scrolled lines.

const BAR_GAP := 6.0
const LEAST_ROOM := 60.0

## Pixels the lines may be high; the rest is scrolled.
var room := INF
var _head := VBoxContainer.new()
var _column := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _inset := MarginContainer.new()  # keeps the words off the scroll bar
var _docked_to := 0.0


func _init(design_width: float) -> void:
	super()
	var parts := VBoxContainer.new()
	for box: VBoxContainer in [parts, _head, _column]:
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parts.add_theme_constant_override(&"separation", 0)
	_column.add_theme_constant_override(&"separation", 1)
	_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inset.add_child(_column)
	_scroll.add_child(_inset)
	parts.add_child(_head)
	parts.add_child(_scroll)
	add_child(parts)
	_column.minimum_size_changed.connect(_fit)
	_head.minimum_size_changed.connect(_on_head_changed)
	use_glass(design_width)


func scroll() -> ScrollContainer:
	return _scroll


## Height of all the scrolled lines.
func content_height() -> float:
	return _column.get_combined_minimum_size().y


## Between the buttons at the top and the ribbon.
func dock(viewport_width: float) -> void:
	_docked_to = viewport_width
	_measure()
	super(viewport_width)


## The HUD size changed: the open window takes its new place.
func apply_hud_size() -> void:
	super()
	if _docked_to > 0.0 and visible:
		dock(_docked_to)


## Every text of the window (tests).
func texts() -> Array[String]:
	var found: Array[String] = []
	for label: Label in _head.find_children("*", "Label", true, false):
		found.append(label.text)
	for label: Label in _column.find_children("*", "Label", true, false):
		found.append(label.text)
	return found


## The buttons above the lines wrapped into more rows: less is left for the lines.
func _on_head_changed() -> void:
	if _docked_to > 0.0:
		_measure()
	else:
		_fit()


func _measure() -> void:
	if is_visible_in_tree():
		HudScreen.lay_out(self)  # buttons that wrap know their height only once they have a width
	var parent := get_parent_control()
	var height := parent.size.y if parent != null else get_viewport_rect().size.y
	var top := (GLASS_CORNER * HudSize.factor()).y
	var frame := get_theme_constant(&"margin_top") + get_theme_constant(&"margin_bottom")
	frame += roundi(_head.get_combined_minimum_size().y)
	room = maxf(
		height - HudSize.px(HudRibbon.HEIGHT) - MARGIN - top - frame, HudSize.px(LEAST_ROOM)
	)
	_fit()


func _fit() -> void:
	var height := content_height()
	_scroll.custom_minimum_size.y = minf(height, room)
	var gap := roundi(HudSize.px(BAR_GAP)) if height > room else 0
	_inset.add_theme_constant_override(&"margin_right", gap)
	reset_size()


func _clear_lines() -> void:
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()


func _reveal(row: Control) -> void:
	if is_instance_valid(row) and row.is_inside_tree():
		_scroll.ensure_control_visible(row)


func _gap(height := 6.0) -> void:
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gap.custom_minimum_size.y = HudSize.px(height)
	_column.add_child(gap)
