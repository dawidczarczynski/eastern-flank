class_name SkirmishBrigadePicker
extends Control
## The choice of a brigade on the Skirmish page (docs/design/hud_v4/skirmish-setup.html), the same
## for the player's and the enemy's: on the left the list (SkirmishBrigadeList) with a search field,
## filter and order, on the right what the marked one is made of. It changes no choice: the page
## does when `taken` is emitted. Esc closes it.

signal taken(entry: Dictionary, for_enemy: bool)
signal edit_requested(entry: Dictionary, for_enemy: bool)
signal closed

const LIST_SHARE := 0.51
const GAP := 12.0
const PAD := Vector2(16, 16)
const UNIT_ROW := 104.0
const DRAWING := Vector2(210, 88)
const TAKE_WIDTH := 280.0
## A narrower right side puts "Take this brigade" under the other buttons.
const NARROW := 480.0
const FILTERS: Array[String] = [
	"SKIRMISH_FILTER_ALL", "SKIRMISH_FILTER_SAVED", "SKIRMISH_FILTER_READY"
]
const SORTS: Array[String] = ["SKIRMISH_SORT_NEWEST", "SKIRMISH_SORT_NAME", "SKIRMISH_SORT_POINTS"]

var for_enemy := false
var filter := SkirmishBrigadeList.Filter.ALL
var sort := SkirmishBrigadeList.Sort.NAME
var search := LineEdit.new()
var fresh := HudButton.new("", HudButton.Kind.PLAIN)
var take := HudButton.new("", HudButton.Kind.MAIN)
var edit := HudButton.new("", HudButton.Kind.PLAIN)
var back := HudButton.new("", HudButton.Kind.PLAIN)
## The rows shown, in order.
var rows: Array[SkirmishBrigadeRow] = []
var filters: Array[HudButton] = []
var sorts: Array[HudButton] = []
## The entry shown at the right; {} = none.
var marked: Dictionary = {}

var _model: SkirmishModel
var _list := HudPanel.new()
var _detail := HudPanel.new()
var _heading := HudLabel.plain("", 18, Color.WHITE, true)
var _scroll := ScrollContainer.new()
var _lines := VBoxContainer.new()
var _name := HudLabel.plain("", 18, Color.WHITE, true)
var _facts := HudLabel.plain("", 13, MenuPage.TEXT_INK)
var _bar := HudValueBar.new(1.0, HudColors.BLUE, Vector2(54, 6))
var _units := VBoxContainer.new()
var _unit_scroll := ScrollContainer.new()
var _footer := BoxContainer.new()


func _init(model: SkirmishModel) -> void:
	_model = model
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_list()
	_build_detail()
	resized.connect(_place)
	for panel: HudPanel in [_list, _detail]:
		panel.minimum_size_changed.connect(_place)
	hide()
	HudSize.track(self)


func open(enemy: bool) -> void:
	for_enemy = enemy
	search.text = ""
	filter = SkirmishBrigadeList.Filter.ALL
	marked = _chosen()
	show()
	_place()
	refresh()
	if is_inside_tree():  # the rows have their places after the next layout
		get_tree().process_frame.connect(_reveal, CONNECT_ONE_SHOT)


## Lists the brigades again (one was saved or deleted in the builder, the language changed).
func refresh() -> void:
	_heading.text = tr("SKIRMISH_PICK_ENEMY" if for_enemy else "SKIRMISH_PICK_OWN")
	search.placeholder_text = tr("SKIRMISH_FIND")
	fresh.text = tr("BRIGADE_NEW")
	take.text = tr("SKIRMISH_TAKE")
	edit.text = tr("SKIRMISH_EDIT")
	back.text = tr("Back")
	for i in FILTERS.size():
		filters[i].text = tr(FILTERS[i])
		filters[i].set_pressed_no_signal(i == filter)
		sorts[i].text = tr(SORTS[i])
		sorts[i].set_pressed_no_signal(i == sort)
	_list_rows()


func focus_first() -> Control:
	for row in rows:
		if row.chosen:
			return row
	return search


func apply_hud_size() -> void:
	for panel: HudPanel in [_list, _detail]:
		(panel.get_child(0) as Control).add_theme_constant_override(
			&"separation", roundi(HudSize.px(10.0))
		)
	_footer.add_theme_constant_override(&"separation", roundi(HudSize.px(10.0)))
	_style_search()
	_place()
	if visible:
		_show_detail()


func _unhandled_key_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


func _build_list() -> void:
	_list.lay_out(0.0, PAD)
	add_child(_list)
	var box := _box(_list)
	box.add_child(_heading)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override(&"separation", 8)
	box.add_child(top)
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	search.text_changed.connect(func(_text: String) -> void: _list_rows())
	top.add_child(search)
	fresh.choice = true
	fresh.pressed.connect(func() -> void: edit_requested.emit({}, for_enemy))
	top.add_child(fresh)
	var choices := HFlowContainer.new()
	choices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	choices.add_theme_constant_override(&"h_separation", 6)
	choices.add_theme_constant_override(&"v_separation", 6)
	box.add_child(choices)
	_add_choices(choices, filters, _on_filter)
	_add_choices(choices, sorts, _on_sort)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	box.add_child(_scroll)
	_lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lines.mouse_filter = Control.MOUSE_FILTER_PASS
	_lines.add_theme_constant_override(&"separation", 0)
	_scroll.add_child(_lines)


func _build_detail() -> void:
	_detail.lay_out(0.0, PAD)
	add_child(_detail)
	var box := _box(_detail)
	_name.clip_text = true
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_facts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_name)
	box.add_child(_facts)
	box.add_child(_bar)
	_unit_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_unit_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_unit_scroll)
	_units.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_units.add_theme_constant_override(&"separation", 0)
	_unit_scroll.add_child(_units)
	box.add_child(_footer)
	var small := HBoxContainer.new()
	small.mouse_filter = Control.MOUSE_FILTER_IGNORE
	small.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	small.add_theme_constant_override(&"separation", 10)
	_footer.add_child(small)
	edit.choice = true
	edit.pressed.connect(func() -> void: edit_requested.emit(marked, for_enemy))
	back.choice = true
	back.pressed.connect(func() -> void: closed.emit())
	small.add_child(edit)
	small.add_child(back)
	take.large = true
	take.pressed.connect(_take)
	_footer.add_child(take)


func _box(panel: HudPanel) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)
	return box


func _add_choices(parent: Control, into: Array[HudButton], handler: Callable) -> void:
	var group := ButtonGroup.new()
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 6)
	if is_same(into, filters):  # the order stands at the right end, or under it in a narrow list
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	for i in FILTERS.size():
		var button := HudButton.new("", HudButton.Kind.PLAIN, true)
		button.choice = true
		button.button_group = group
		button.pressed.connect(handler.bind(i))
		box.add_child(button)
		into.append(button)


func _on_filter(index: int) -> void:
	filter = index as SkirmishBrigadeList.Filter
	_list_rows()


func _on_sort(index: int) -> void:
	sort = index as SkirmishBrigadeList.Sort
	_list_rows()


func _list_rows() -> void:
	for child in _lines.get_children():
		_lines.remove_child(child)
		child.queue_free()
	rows.clear()
	var choices := _model.enemy_choices() if for_enemy else _model.own_choices()
	var found := SkirmishBrigadeList.build(choices, filter, sort, search.text, _model.rules)
	var saved: Array[Dictionary] = found["saved"]
	var ready: Array[Dictionary] = found["ready"]
	var searching := search.text.strip_edges() != ""
	if for_enemy and filter != SkirmishBrigadeList.Filter.SAVED and not searching:
		_add_row(
			SkirmishBrigadeRow.new(_any(), tr("SKIRMISH_ANY_BRIGADE"), tr("SKIRMISH_ANY_TEXT"))
		)
	if not saved.is_empty() or (filter != SkirmishBrigadeList.Filter.READY and not searching):
		_add_group(tr("SKIRMISH_GROUP_SAVED %d") % saved.size(), saved)
		if saved.is_empty():
			_add_note(tr("SKIRMISH_NONE_SAVED"))
	if not ready.is_empty():
		_add_group(tr("SKIRMISH_GROUP_READY %d") % ready.size(), ready)
	if searching and rows.is_empty():
		_add_note(tr("SKIRMISH_NONE_FOUND"))
	_keep_mark()


## The marked brigade stays marked while it is listed, else the first row is.
func _keep_mark() -> void:
	var found := rows.filter(func(row: SkirmishBrigadeRow) -> bool: return _same(row.entry, marked))
	if not found.is_empty():
		_mark(found[0])
	elif not rows.is_empty():
		_mark(rows[0])
	else:
		marked = {}
		_show_detail()


func _add_group(words: String, entries: Array[Dictionary]) -> void:
	var label := HudLabel.plain(words, 12, HudColors.SOFT)
	label.custom_minimum_size.y = HudSize.px(28.0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_lines.add_child(label)
	_lines.add_child(_line())
	for entry in entries:
		var row := SkirmishBrigadeRow.new(entry, SkirmishBrigadeList.name_of(entry))
		row.show_brigade(_model, _nato())
		_add_row(row)


func _add_note(words: String) -> void:
	var label := HudLabel.plain(words, 13, MenuPage.TEXT_INK)
	label.custom_minimum_size.y = HudSize.px(40.0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lines.add_child(label)


func _add_row(row: SkirmishBrigadeRow) -> void:
	row.marked.connect(_mark)
	row.taken.connect(
		func(which: SkirmishBrigadeRow) -> void:
			_mark(which)
			_take()
	)
	_lines.add_child(row)
	rows.append(row)


func _mark(row: SkirmishBrigadeRow) -> void:
	marked = row.entry
	for other in rows:
		if other.chosen != (other == row):
			other.chosen = other == row
	_show_detail()


func _reveal() -> void:
	for row in rows:
		if row.chosen:
			_scroll.ensure_control_visible(row)


func _take() -> void:
	if not marked.is_empty():
		taken.emit(marked, for_enemy)


func _show_detail() -> void:
	for child in _units.get_children():
		_units.remove_child(child)
		child.queue_free()
	var brigade := marked.get("brigade", null) as Brigade
	take.disabled = marked.is_empty()
	edit.visible = brigade != null
	_bar.visible = brigade != null
	_facts.set_ink(MenuPage.TEXT_INK)
	if brigade == null:
		_name.text = "" if marked.is_empty() else tr("SKIRMISH_ANY_BRIGADE")
		_facts.text = "" if marked.is_empty() else tr("SKIRMISH_ANY_TEXT")
		return
	_name.text = SkirmishBrigadeList.name_of(marked)
	var cost := brigade.points(_model.rules)
	var units := BrigadeBuilderText.units(brigade.units(_model.rules))
	_facts.text = "%s, %s" % [tr("SKIRMISH_OF_POINTS %d %d") % [cost, _model.limit], units]
	var reason := SkirmishModel.reason_of(brigade, _model.limit, _model.rules)
	if reason != "":
		_facts.text += "\n" + reason
		_facts.set_ink(HudColors.RUSSIA_DOT)
	_bar.value = float(cost) / _model.limit
	_bar.color = HudColors.BLUE if _nato() else HudColors.RUSSIA
	if cost > _model.limit:
		_bar.color = HudColors.RUSSIA_DOT
	var counts := SkirmishBrigadeList.counts(brigade, _model.rules)
	for id: StringName in counts:
		_add_unit(id, counts[id])


func _add_unit(id: StringName, count: int) -> void:
	var line := HBoxContainer.new()
	line.custom_minimum_size.y = HudSize.px(UNIT_ROW)
	line.add_theme_constant_override(&"separation", roundi(HudSize.px(16.0)))
	var frame := Control.new()
	var room := minf(HudSize.px(DRAWING.x), _detail.size.x * 0.4)
	frame.custom_minimum_size.x = room
	var drawing := BrigadeDrawing.new()
	frame.add_child(drawing)
	drawing.show_unit(
		id, _nato(), Vector2(room, HudSize.px(DRAWING.y)), UnitDrawings.View.THREE_QUARTER
	)
	drawing.position.y = (HudSize.px(UNIT_ROW) - drawing.size.y) * 0.5
	line.add_child(frame)
	var number := HudLabel.plain(str(count), 22, Color.WHITE, true)
	number.custom_minimum_size.x = HudSize.px(40.0)
	line.add_child(number)
	line.add_child(HudLabel.plain(UnitDrawings.short_name(id), 14, HudColors.ICE))
	_units.add_child(line)
	_units.add_child(_line())


func _line() -> ColorRect:
	var line := ColorRect.new()
	line.color = HudColors.LINE
	line.custom_minimum_size.y = 1.0
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


func _nato() -> bool:
	var faction := _model.settings.enemy_of(_model.side) if for_enemy else _model.side
	var side := SideDefinition.find_for_faction(faction)
	return side == null or side.id == SideDefinition.IDS[0]


func _chosen() -> Dictionary:
	if not for_enemy:
		return _model.own_entry()
	var entry := _model.enemy_entry()
	return entry if not entry.is_empty() else _any()


static func _any() -> Dictionary:
	return {"ready": SkirmishModel.ANY, "path": "", "name": "", "brigade": null}


static func _same(a: Dictionary, b: Dictionary) -> bool:
	return not b.is_empty() and a["ready"] == b["ready"] and a["path"] == b["path"]


func _style_search() -> void:
	search.custom_minimum_size.y = HudSize.px(HudButton.CHOICE_HEIGHT)
	search.add_theme_font_override(&"font", HudPaint.font(false))
	search.add_theme_font_size_override(&"font_size", HudSize.font_px(13))
	search.add_theme_color_override(&"font_color", Color.WHITE)
	search.add_theme_color_override(&"font_placeholder_color", HudColors.SOFT)
	for state: StringName in [&"normal", &"focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color(HudColors.BACKGROUND, 0.45)
		box.border_color = HudColors.ICE if state == &"focus" else HudColors.LINE
		box.set_border_width_all(1)
		box.set_corner_radius_all(roundi(HudSize.px(HudButton.RADIUS)))
		box.content_margin_left = HudSize.px(10.0)
		box.content_margin_right = HudSize.px(10.0)
		search.add_theme_stylebox_override(state, box)


func _place() -> void:
	var gap := HudSize.px(GAP)
	var left := roundf((size.x - gap) * LIST_SHARE)
	var right := size.x - gap - left
	_footer.vertical = right < HudSize.px(NARROW)
	take.custom_minimum_size.x = 0.0 if _footer.vertical else HudSize.px(TAKE_WIDTH)
	_list.position = Vector2.ZERO
	_list.size = Vector2(left, size.y)
	_detail.position = Vector2(left + gap, 0.0)
	_detail.size = Vector2(right, size.y)
