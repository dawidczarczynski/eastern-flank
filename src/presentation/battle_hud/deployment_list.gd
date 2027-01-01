class_name DeploymentList
extends Control
## The column at the left while the units are placed (TASK-359, docs/design/hud_v4/deployment.html),
## 270 px at 100 %, from the top down to the DeploymentBar: what to do now, then a slot per platoon
## under the name of its type. Scrolls when it is too long. Shows DeploymentModel.hud_view and only
## reports what the mouse does.

signal slot_grabbed(key: String)
signal slot_dragged(at: Vector2)
signal slot_dropped(at: Vector2)
signal slot_pointed_at(key: String, on: bool)

const WIDTH := 270.0
const PAD := 14.0
const TOP := 46.0  # under the buttons at the top left
const SLOT_GAP := 6.0
const HINT_LINES := 3

var _title := HudLabel.plain("", 14, Color.WHITE, true)
var _hint := HudLabel.plain("", 12, Color("#cfe4f7"), false, WIDTH - PAD * 2.0)
var _frame := MarginContainer.new()
var _column := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _groups := VBoxContainer.new()
var _headings: Array[HBoxContainer] = []
var _grids: Array[GridContainer] = []
var _slots := {}  # key -> DeploymentSlot
var _shown: Array = []


func _init() -> void:
	name = "DeploymentList"
	mouse_filter = Control.MOUSE_FILTER_STOP
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_frame)
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_column)
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_hint.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN  # the column is wider: a scroll bar
	_column.add_child(_title)
	_column.add_child(_hint)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_column.add_child(_scroll)
	_groups.mouse_filter = Control.MOUSE_FILTER_PASS
	_scroll.add_child(_groups)
	resized.connect(queue_redraw)
	HudSize.track(self)


func apply_hud_size() -> void:
	set_anchors_preset(Control.PRESET_LEFT_WIDE)
	offset_left = 0.0
	offset_top = 0.0
	offset_right = HudSize.px(WIDTH)
	offset_bottom = -HudSize.px(DeploymentBar.HEIGHT)
	_frame.add_theme_constant_override(&"margin_left", roundi(HudSize.px(PAD)))
	_frame.add_theme_constant_override(&"margin_right", 0)  # the scroll bar stands in the margin
	_frame.add_theme_constant_override(&"margin_top", roundi(HudSize.px(TOP)))
	_column.add_theme_constant_override(&"separation", roundi(HudSize.px(2.0)))
	_hint.custom_minimum_size.y = ceilf(
		HudPaint.font(false).get_height(HudSize.font_px(12)) * HINT_LINES
	)
	_groups.add_theme_constant_override(&"separation", roundi(HudSize.px(4.0)))
	for grid in _grids:
		for way: StringName in [&"h_separation", &"v_separation"]:
			grid.add_theme_constant_override(way, roundi(HudSize.px(SLOT_GAP)))
	for heading in _headings:
		heading.custom_minimum_size.y = HudSize.px(22.0)
		heading.add_theme_constant_override(&"separation", roundi(HudSize.px(5.0)))
	queue_redraw()


## `view` = DeploymentModel.hud_view.
func show_view(view: Dictionary) -> void:
	_title.text = tr("Your platoons") if view["platoons"] else tr("Your units")
	_hint.text = DeploymentModel.hint(view)
	var list: Array = view["slots"]
	var shape := list.map(
		func(s: Dictionary) -> Array: return [s["key"], s["type"], s["short"], s["parts"]]
	)
	if shape != _shown:
		_shown = shape
		_build(list, view["nato"], view["platoons"])
	for data: Dictionary in list:
		var slot: DeploymentSlot = _slots[data["key"]]
		var words: String = data["short"]
		var total := (data["ids"] as Array).size()
		var state := DeploymentSlot.State.TO_PLACE
		if data["key"] == view["hand"]:
			state = DeploymentSlot.State.IN_HAND
		elif data["placed"] == total:
			state = DeploymentSlot.State.PLACED
		elif data["placed"] > 0:
			words = "%s %d/%d" % [words, data["placed"], total]
		if state == DeploymentSlot.State.IN_HAND and slot.state != state:
			_reveal(slot)
		slot.show_state(words, state)


func slot(key: String) -> DeploymentSlot:
	return _slots.get(key)


func hint_text() -> String:
	return _hint.text


func _reveal(wanted: DeploymentSlot) -> void:
	if is_inside_tree():
		_scroll.ensure_control_visible.call_deferred(wanted)


func _build(list: Array, nato: bool, platoons: bool) -> void:
	for child in _groups.get_children():
		_groups.remove_child(child)
		child.queue_free()
	_slots.clear()
	_grids.clear()
	_headings.clear()
	var group: StringName = &""
	for data: Dictionary in list:
		if _grids.is_empty() or data["group"] != group:
			group = data["group"]
			if platoons:
				_add_heading(data)
			var grid := GridContainer.new()
			grid.columns = 2
			grid.mouse_filter = Control.MOUSE_FILTER_PASS
			_groups.add_child(grid)
			_grids.append(grid)
		var made := DeploymentSlot.new(data["key"], data["type"], nato)
		made.grabbed.connect(func(key: String) -> void: slot_grabbed.emit(key))
		made.dragged.connect(func(at: Vector2) -> void: slot_dragged.emit(at))
		made.dropped.connect(func(at: Vector2) -> void: slot_dropped.emit(at))
		made.pointed_at.connect(func(key: String, on: bool) -> void: slot_pointed_at.emit(key, on))
		_grids[-1].add_child(made)
		_slots[data["key"]] = made
	apply_hud_size()


## "Rosomak 3 carriers, 3 squads": the make-up of its first platoon.
func _add_heading(data: Dictionary) -> void:
	var heading := HBoxContainer.new()
	heading.mouse_filter = Control.MOUSE_FILTER_PASS
	heading.alignment = BoxContainer.ALIGNMENT_BEGIN
	var words := DeploymentModel.parts_text(data["parts"])
	for part: HudLabel in [
		HudLabel.plain(UnitDrawings.short_name(data["group"]), 11, Color.WHITE, true),
		HudLabel.plain(words, 11, HudColors.WARN_TEXT),
	]:
		part.size_flags_vertical = Control.SIZE_SHRINK_END
		heading.add_child(part)
	_groups.add_child(heading)
	_headings.append(heading)


func _draw() -> void:
	DeploymentBar.paint_plate(self)
	draw_rect(Rect2(size.x - 1.0, 0.0, 1.0, size.y), HudColors.LINE)
