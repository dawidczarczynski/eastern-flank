class_name BrigadeSavedPanel
extends PanelContainer
## The panel standing on the ribbon of the brigade builder (docs/design/proposals/
## brigade-saved-list.html, variant A): the saved brigades with ✕ and the question before deleting,
## the name of a new brigade, and the questions when a name is taken
## and before leaving an unsaved brigade.

signal load_asked(path: String)
signal delete_asked(path: String)
signal name_given(name: String)
signal replace_asked
signal leave_asked

enum Mode { CLOSED, LIST, ASK_NAME, TAKEN, LEAVE }

const WIDTH := 330.0
const LIST_HEIGHT := 360.0  # the rows; with the heading the panel is at most 420 px
const ROW_HEIGHT := 40.0
const FILL := Color(10 / 255.0, 44 / 255.0, 82 / 255.0, 0.97)
const HOVER := Color(111 / 255.0, 182 / 255.0, 1.0, 0.24)
const ASKING := Color(1.0, 128 / 255.0, 112 / 255.0, 0.18)
const CROSS := 22.0

var mode := Mode.CLOSED
## The file whose row asks whether to delete it.
var question := ""
var name_edit := LineEdit.new()
## Buttons of the shown state, for the keyboard, the tests and the screenshots.
var rows: Dictionary = {}  # path -> Button
var crosses: Dictionary = {}  # path -> Button
var confirm: HudButton  # Delete / Save / Replace it / Leave
var cancel: HudButton  # Keep / Cancel / Stay

var _entries: Array[Dictionary] = []
var _model: BrigadeBuilderModel
var _taken_name := ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	name_edit.max_length = BrigadeTemplate.MAX_NAME
	name_edit.text_submitted.connect(func(text: String) -> void: name_given.emit(text))
	hide()
	HudSize.track(self)


func _notification(what: int) -> void:
	# Outside the question the field has no parent that would free it.
	if what == NOTIFICATION_PREDELETE and is_instance_valid(name_edit):
		if name_edit.get_parent() == null:
			name_edit.free()


func apply_hud_size() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = FILL
	box.border_color = HudColors.LINE
	box.set_border_width_all(1)
	box.set_corner_radius_all(roundi(HudSize.px(3.0)))
	box.content_margin_left = HudSize.px(12.0)
	box.content_margin_right = HudSize.px(12.0)
	box.content_margin_top = HudSize.px(10.0)
	box.content_margin_bottom = HudSize.px(12.0)
	add_theme_stylebox_override(&"panel", box)
	name_edit.add_theme_font_override(&"font", HudPaint.font(false))
	name_edit.add_theme_font_size_override(&"font_size", HudSize.font_px(12))
	name_edit.custom_minimum_size.x = HudSize.px(180.0)
	if mode != Mode.CLOSED:
		_build.call_deferred()


func close() -> void:
	mode = Mode.CLOSED
	question = ""
	_clear()
	hide()


func show_list(model: BrigadeBuilderModel) -> void:
	mode = Mode.LIST
	question = ""
	_model = model
	_entries = model.saved()
	_build()


func ask_delete(path: String) -> void:
	question = path
	_build()
	focus_first()


func keep() -> void:
	question = ""
	_build()


func show_ask_name(suggested: String) -> void:
	mode = Mode.ASK_NAME
	name_edit.text = suggested
	_build()


func show_taken(taken_name: String) -> void:
	mode = Mode.TAKEN
	_taken_name = taken_name
	_build()


func show_leave() -> void:
	mode = Mode.LEAVE
	_build()


## Closes a question about the brigade on the screen, which has just changed; the list stays.
func drop_question() -> void:
	if mode in [Mode.ASK_NAME, Mode.TAKEN, Mode.LEAVE]:
		close()


## Puts the keyboard where a question expects it: on the answer that loses nothing. The list takes
## it only by Tab, so opening it with the mouse frames no row.
func focus_first() -> void:
	if not is_inside_tree():
		return
	if mode == Mode.ASK_NAME:
		name_edit.grab_focus()
		name_edit.select_all()
	elif cancel != null:
		cancel.grab_focus()


func _build() -> void:
	_clear()
	if mode == Mode.CLOSED:
		return
	match mode:
		Mode.LIST:
			_build_list()
		Mode.ASK_NAME:
			var line := _line(self)
			line.add_child(HudLabel.plain(tr("BRIGADE_ASK_NAME"), 12, Color.WHITE))
			line.add_child(name_edit)
			confirm = _button(line, tr("Save"), HudButton.Kind.MAIN)
			confirm.pressed.connect(func() -> void: name_given.emit(name_edit.text))
			cancel = _button(line, tr("Cancel"), HudButton.Kind.PLAIN)
			cancel.pressed.connect(close)
		Mode.TAKEN:
			var line := _line(self)
			var words := tr("BRIGADE_NAME_TAKEN %s") % _taken_name
			line.add_child(HudLabel.plain(words, 12, Color.WHITE))
			confirm = _button(line, tr("BRIGADE_REPLACE"), HudButton.Kind.MAIN)
			confirm.pressed.connect(func() -> void: replace_asked.emit())
			cancel = _button(line, tr("Cancel"), HudButton.Kind.PLAIN)
			cancel.pressed.connect(close)
		Mode.LEAVE:
			var line := _line(self)
			line.add_child(HudLabel.plain(tr("BRIGADE_LEAVE_ASK"), 12, Color.WHITE))
			confirm = _button(line, tr("BRIGADE_LEAVE"), HudButton.Kind.ALERT)
			confirm.pressed.connect(func() -> void: leave_asked.emit())
			cancel = _button(line, tr("BRIGADE_STAY"), HudButton.Kind.PLAIN)
			cancel.pressed.connect(close)
	show()
	reset_size()


func _clear() -> void:
	if name_edit.get_parent() != null:
		name_edit.get_parent().remove_child(name_edit)
	for child in get_children():
		remove_child(child)
		child.queue_free()
	rows.clear()
	crosses.clear()
	confirm = null
	cancel = null


func _build_list() -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 0)
	column.custom_minimum_size.x = HudSize.px(WIDTH - 26.0)
	add_child(column)
	column.add_child(HudLabel.plain(tr("BRIGADE_YOURS"), 14, Color.WHITE, true))
	if _entries.is_empty():
		column.add_child(HudLabel.plain(tr("BRIGADE_NONE_SAVED"), 11, HudColors.SOFT))
		return
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	var height := minf(_entries.size() * ROW_HEIGHT, LIST_HEIGHT)
	scroll.custom_minimum_size.y = HudSize.px(height)
	column.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override(&"separation", 0)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for entry in _entries:
		_add_row(list, entry)


func _add_row(list: VBoxContainer, entry: Dictionary) -> void:
	var path: String = entry["path"]
	var template: BrigadeTemplate = entry["template"]
	var asked := question == path
	var row := Button.new()
	row.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	row.custom_minimum_size.y = HudSize.px(ROW_HEIGHT)
	row.disabled = template == null or asked
	row.focus_mode = Control.FOCUS_NONE if row.disabled else Control.FOCUS_ALL
	_style_row(row, asked)
	row.pressed.connect(func() -> void: load_asked.emit(path))
	list.add_child(row)
	rows[path] = row
	var line := _line(row)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = HudSize.px(6.0)
	line.offset_right = -HudSize.px(6.0 if asked else 2.0)
	var texts := VBoxContainer.new()
	texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.add_theme_constant_override(&"separation", 0)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(texts)
	if asked:
		var shown := template.name if template != null else path.get_file()
		texts.add_child(HudLabel.plain(tr("BRIGADE_DELETE_ASK %s") % shown, 12, Color.WHITE, true))
		confirm = _button(line, tr("BRIGADE_DELETE"), HudButton.Kind.ALERT)
		confirm.pressed.connect(func() -> void: delete_asked.emit(path))
		cancel = _button(line, tr("BRIGADE_KEEP"), HudButton.Kind.PLAIN)
		cancel.pressed.connect(keep)
		return
	if template == null:
		texts.add_child(HudLabel.plain(tr("BRIGADE_UNREADABLE"), 12, HudColors.SOFT, true))
		texts.add_child(HudLabel.plain(path.get_file(), 11, HudColors.SOFT))
		texts.modulate.a = 0.6
	else:
		var broken := BrigadeBuilderText.problem_lines(_model, template.brigade, true)
		var ink := Color.WHITE if broken.is_empty() else HudColors.RUSSIA_DOT
		texts.add_child(HudLabel.plain(template.name, 12, Color.WHITE, true))
		var under := (
			BrigadeBuilderText.units(template.brigade.units(_model.rules))
			if broken.is_empty()
			else broken[0]
		)
		var under_ink := HudColors.SOFT if broken.is_empty() else ink
		texts.add_child(HudLabel.plain(under, 11, under_ink))
		var price := HudLabel.plain(str(template.brigade.points(_model.rules)), 13, ink, true)
		price.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(price)
	var cross := Button.new()
	cross.text = "✕"
	cross.flat = true
	cross.custom_minimum_size = Vector2(HudSize.px(CROSS), HudSize.px(CROSS))
	cross.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cross.add_theme_font_override(&"font", HudPaint.font(false))
	cross.add_theme_font_size_override(&"font_size", HudSize.font_px(12))
	cross.add_theme_color_override(&"font_color", HudColors.ICE)
	cross.tooltip_text = tr("BRIGADE_DELETE")
	cross.pressed.connect(func() -> void: ask_delete(path))
	line.add_child(cross)
	crosses[path] = cross


func _style_row(row: Button, asked: bool) -> void:
	var clear := Color(0, 0, 0, 0)
	var rest := ASKING if asked else clear
	for state: Array in [
		["normal", rest], ["disabled", rest], ["hover", HOVER], ["pressed", HOVER]
	]:
		var box := StyleBoxFlat.new()
		box.bg_color = state[1]
		box.draw_center = (state[1] as Color).a > 0.0
		box.set_corner_radius_all(roundi(HudSize.px(3.0)))
		row.add_theme_stylebox_override(state[0], box)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = HudColors.ICE
	focus.set_border_width_all(1)
	row.add_theme_stylebox_override(&"focus", focus)


func _line(parent: Control) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override(&"separation", roundi(HudSize.px(10.0)))
	parent.add_child(line)
	return line


func _button(line: HBoxContainer, words: String, kind: HudButton.Kind) -> HudButton:
	var button := HudButton.new(words, kind)
	line.add_child(button)
	return button
