class_name HudRibbon
extends Control
## The bottom ribbon of the HUD v4 look, 88 px at 100 %, along the lower edge of its parent: tabs
## on the left, slots with the chosen slot's details beside it, the main button at the right end.
## The picture behind it is blurred when `blurred` is set (measured, see TASK-346a).

signal slot_chosen(slot: HudRibbonSlot)

const HEIGHT := 88.0
const LINE_Y := 58.0
const SIDE := 14.0
const DETAILS_LEFT := 4.0
const DETAILS_RIGHT := 16.0
const BLUR := true
const BLUR_REACH := 36.0  # px above the ribbon that the blur reads
## Fill without blur: the same colours, more opaque.
const PLAIN_ALPHA := 0.85
const SHADER := preload("res://assets/shaders/hud_ribbon.gdshader")

var blurred: bool
var _row: HBoxContainer
var _tabs: VBoxContainer
var _slots: HBoxContainer
var _scroll := ScrollContainer.new()  # only moves when the slots are wider than their room
var _end: HBoxContainer
var _earlier := HudButton.new("‹", HudButton.Kind.PLAIN, true)  # shown when slots are out of view
var _later := HudButton.new("›", HudButton.Kind.PLAIN, true)
var _group := ButtonGroup.new()
var _details: Dictionary = {}  # HudRibbonSlot -> MarginContainer shown while it is chosen
var _copy: BackBufferCopy
var _material: ShaderMaterial


func _init(with_blur := BLUR) -> void:
	blurred = with_blur
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_notify_transform(true)
	if blurred:
		_copy = BackBufferCopy.new()
		_copy.copy_mode = BackBufferCopy.COPY_MODE_RECT
		add_child(_copy)
	var fill := ColorRect.new()
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter(&"blurred", blurred)
	_material.set_shader_parameter(
		&"top_color", HudColors.RIBBON_TOP if blurred else Color(HudColors.RIBBON_TOP, PLAIN_ALPHA)
	)
	_material.set_shader_parameter(
		&"bottom_color",
		HudColors.RIBBON_BOTTOM if blurred else Color(HudColors.RIBBON_BOTTOM, PLAIN_ALPHA)
	)
	_material.set_shader_parameter(&"line_color", HudColors.LINE)
	_material.set_shader_parameter(&"line_at", LINE_Y / HEIGHT)
	fill.material = _material
	add_child(fill)
	_row = HBoxContainer.new()
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_row)
	_tabs = VBoxContainer.new()
	_tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	_tabs.hide()
	_row.add_child(_tabs)
	_slots = HBoxContainer.new()
	_slots.add_theme_constant_override(&"separation", 0)
	_slots.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.add_child(_slots)
	for arrow: HudButton in [_earlier, _later]:
		arrow.focus_mode = Control.FOCUS_NONE
		arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		arrow.modulate.a = 0.0
		arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		arrow.hide()
	_earlier.pressed.connect(func() -> void: _step(-1))
	_later.pressed.connect(func() -> void: _step(1))
	_row.add_child(_earlier)
	_row.add_child(_scroll)
	_row.add_child(_later)
	_scroll.get_h_scroll_bar().value_changed.connect(func(_at: float) -> void: _show_whole())
	_scroll.get_h_scroll_bar().changed.connect(_show_whole)
	_scroll.sort_children.connect(_show_whole)
	_slots.sort_children.connect(_show_whole)
	_end = HBoxContainer.new()
	_row.add_child(_end)
	resized.connect(_fit)
	HudSize.track(self)


func apply_hud_size() -> void:
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	offset_top = -HudSize.px(HEIGHT)
	_row.offset_left = HudSize.px(SIDE)
	_row.offset_right = -HudSize.px(SIDE)
	_end.add_theme_constant_override(&"separation", roundi(HudSize.px(12.0)))
	_tabs.add_theme_constant_override(&"separation", roundi(HudSize.px(1.0)))
	for frame: MarginContainer in _details.values():
		_fit_details(frame)
	_fit()


func _fit_details(frame: MarginContainer) -> void:
	frame.custom_minimum_size.y = HudSize.px(LINE_Y)
	frame.add_theme_constant_override(&"margin_left", roundi(HudSize.px(DETAILS_LEFT)))
	frame.add_theme_constant_override(&"margin_right", roundi(HudSize.px(DETAILS_RIGHT)))


## Adds a slot; `details` (weapons, move, range) stands beside it while it is chosen.
func add_slot(slot: HudRibbonSlot, details: Control = null) -> void:
	slot.button_group = _group
	_slots.add_child(slot)
	if details != null:
		var frame := MarginContainer.new()  # above the line, beside the drawing
		frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		frame.visible = slot.button_pressed
		frame.add_child(details)
		_slots.add_child(frame)
		_details[slot] = frame
		_fit_details(frame)
	slot.toggled.connect(_on_slot_toggled.bind(slot))


## Takes every slot, detail and divider out (another list follows).
func clear_slots() -> void:
	_details.clear()
	for child in _slots.get_children():
		_slots.remove_child(child)
		child.queue_free()


## Scrolls so that `slot` and its details are in view, once the new widths are known.
func reveal(slot: HudRibbonSlot) -> void:
	if not is_inside_tree():
		return
	for _frame in 2:  # the slots are sorted, then the scroll range follows
		await get_tree().process_frame
	if not is_instance_valid(slot) or slot.is_queued_for_deletion():
		return
	var left := slot.position.x
	var right := left + slot.size.x
	if _details.has(slot) and (_details[slot] as Control).visible:
		right = (_details[slot] as Control).get_rect().end.x
	var at := float(_scroll.scroll_horizontal)
	_scroll.scroll_horizontal = ceili(minf(maxf(at, right - _scroll.size.x), left))


## Brings the next slot on that side into view.
func _step(direction: int) -> void:
	var from := float(_scroll.scroll_horizontal)
	var to := from + _scroll.size.x
	var all := slots()
	if direction < 0:
		all.reverse()
	for slot in all:
		var out := (
			slot.get_rect().end.x > to + 1.0 if direction > 0 else slot.position.x < from - 1.0
		)
		if out:
			reveal(slot)
			return


## A slot that does not fit whole is not drawn (no cut names); the arrows say there are more.
func _show_whole() -> void:
	var from := float(_scroll.scroll_horizontal)
	var to := from + _scroll.size.x
	# the arrows take room themselves: counted as if they were hidden, so they do not flicker
	var arrows := _earlier.size.x + _later.size.x + 8.0 if _later.visible else 0.0
	var overflow := _slots.get_combined_minimum_size().x > _scroll.size.x + arrows + 1.0
	var before := false
	var after := false
	for slot in slots():
		var starts := slot.position.x >= from - 1.0
		var ends := slot.get_rect().end.x <= to + 1.0
		slot.modulate.a = 1.0 if (starts and ends) or slot.button_pressed else 0.0
		before = before or not starts
		after = after or not ends
	if overflow != _later.visible:
		_earlier.visible = overflow
		_later.visible = overflow
	_light_arrow(_earlier, before)
	_light_arrow(_later, after)


func _light_arrow(arrow: HudButton, on: bool) -> void:
	arrow.modulate.a = 1.0 if on else 0.0
	arrow.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE


## A thin upright line between two groups of slots.
func add_divider() -> void:
	_slots.add_child(Divider.new())


func slots() -> Array[HudRibbonSlot]:
	var result: Array[HudRibbonSlot] = []
	for child in _slots.get_children():
		if child is HudRibbonSlot:
			result.append(child)
	return result


func chosen_slot() -> HudRibbonSlot:
	return _group.get_pressed_button() as HudRibbonSlot


## The frame around the details of `slot`; null when it has none.
func details_of(slot: HudRibbonSlot) -> Control:
	return _details.get(slot)


## Adds a control (note, End turn) at the right end.
func add_to_end(control: Control) -> void:
	_end.add_child(control)


## Adds a tab (Forces, Strikes, Politics) at the left end, or a box of tabs.
func add_tab(tab: Control) -> void:
	_tabs.add_child(tab)
	_tabs.show()


## Width the ribbon cannot do without: sides, tabs, arrows and the right end, but no slot.
func needed_width() -> float:
	return _row.get_combined_minimum_size().x + HudSize.px(SIDE) * 2.0


func _on_slot_toggled(on: bool, slot: HudRibbonSlot) -> void:
	if _details.has(slot):
		(_details[slot] as Control).visible = on
	if on:
		slot_chosen.emit(slot)


func _fit() -> void:
	_material.set_shader_parameter(&"height_px", size.y)
	_material.set_shader_parameter(&"spread", HudSize.factor())
	_place_copy()


## BackBufferCopy.rect counts in the canvas, not from its parent (Godot 4.5).
func _place_copy() -> void:
	if _copy != null and is_inside_tree():
		var reach := HudSize.px(BLUR_REACH)
		_copy.rect = get_global_rect().grow_individual(0.0, reach, 0.0, 0.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED or what == NOTIFICATION_ENTER_TREE:
		_place_copy()


class Divider:
	extends Control

	const ROOM := Vector2(21, 60)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		HudSize.track(self)

	func apply_hud_size() -> void:
		custom_minimum_size = ROOM * HudSize.factor()
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(roundf(size.x * 0.5), 0.0, 1.0, size.y), HudColors.LINE)
