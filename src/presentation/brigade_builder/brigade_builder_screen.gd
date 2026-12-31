# gdlint: disable=max-public-methods
class_name BrigadeBuilderScreen
extends Control
## The brigade builder (TASK-345c, docs/design/hud_v4/brigade-builder.html and
## docs/design/proposals/brigade-saved-list.html): the units of one side on the left, the slots in
## the middle, drawing and values on the right, the points line on top. Drag and drop, clicks and
## keys (Enter adds, Delete removes, Ctrl+Z undoes, Esc cancels a drag, closes the panel, goes
## back). The caller gives the side and the point budget and acts on the two signals. The rules are
## in BrigadeBuilderModel and Brigade.

signal back_requested
## "Fight" with a brigade that may fight: a copy of it and its name ("" = never named).
signal brigade_chosen(brigade: Brigade, brigade_name: String)

const LIST_WIDTH := 270.0
const COLUMN_WIDTH := 606.0
const COLUMN_GAP := 36.0
const TOP := 64.0
const RIBBON := 48.0
const SLOT_GAP := 6.0
const COLUMNS := 6
const NAME_WIDTH := 160.0
const LOGO := preload("res://assets/branding/logo_hud.png")
const LOGO_AT := Vector2(135, 9)
const LOGO_WIDTH := 120.0
const BACK_AT := Vector2(14, 12)
const BACKDROP_DIM := Color(0.3, 0.34, 0.4)
const LIST_TOP := Color(14 / 255.0, 58 / 255.0, 106 / 255.0, 0.5)
const LIST_BOTTOM := Color(8 / 255.0, 36 / 255.0, 70 / 255.0, 0.74)
const SHADE := Color(4 / 255.0, 24 / 255.0, 44 / 255.0, 0.62)
const DRAG_START := 5.0  # px before a press becomes a drag
const GHOST := Vector2(110, 60)
const TOAST_TIME := 1.8
const TOAST_BOTTOM := 64.0
const PANEL_RIGHT := 14.0
const PANEL_BOTTOM := 56.0

var model: BrigadeBuilderModel
## Whether the caller can take a brigade into a battle: shows "Fight".
var can_fight := false:
	set(value):
		can_fight = value
		fight_button.visible = value

var back_button := HudButton.new()
var name_edit := LineEdit.new()
var undo_button := HudButton.new()
var clear_button := HudButton.new()
var open_button := HudButton.new("", HudButton.Kind.PLAIN, true)
var save_button := HudButton.new()
var fight_button := HudButton.new("", HudButton.Kind.MAIN)
var ready_buttons: Dictionary = {}  # ready id -> HudButton
var unit_rows: Dictionary = {}  # detachment id -> BrigadeUnitRow
var slots: Dictionary = {}  # Vector2i -> BrigadeSlot
var panel := BrigadeSavedPanel.new()
var unit_panel: BrigadeUnitPanel
var points_line := BrigadePointsLine.new()
var problems_label := HudLabel.new("", 12, HudColors.RUSSIA_DOT, false, COLUMN_WIDTH)
## The message standing over the ribbon, "" = none.
var toast := ""

var _nato: bool
## The press or drag under way: {"id", "from", "at", "moved", "over", "in_slots"}; empty = none.
var _drag := {}
var _toast_left := 0.0
var _toast_box := PanelContainer.new()
var _toast_label := HudLabel.plain("", 12, Color("#2b1c00"), true)
var _background := TextureRect.new()
var _shade := Control.new()
var _list := Control.new()
var _list_frame := MarginContainer.new()
var _list_column := VBoxContainer.new()
var _list_title := HudLabel.new("", 14, Color.WHITE, true)
var _list_hint := HudLabel.new("", 11, HudColors.SOFT, false, LIST_WIDTH - 28.0)
var _list_rows: Array[HudLabel] = []  # row headings of the list
var _logo := TextureRect.new()
var _column := VBoxContainer.new()
var _header := HFlowContainer.new()
var _start_from := HudLabel.new("", 11, HudColors.SOFT)
var _groups := VBoxContainer.new()
var _group_boxes: Array[VBoxContainer] = []
var _group_names: Array[HudLabel] = []
var _group_counts: Array[HudLabel] = []
var _group_limits: Array[HudLabel] = []
var _grids: Array[GridContainer] = []
var _ribbon := Control.new()
var _ribbon_row := HBoxContainer.new()
var _units_count := HudLabel.new("", 12, Color.WHITE, true)
var _units_limit := HudLabel.new("", 12, HudColors.SOFT)
var _ghost := Control.new()
var _ghost_drawing := BrigadeDrawing.new()
var _ghost_tag := PanelContainer.new()
var _ghost_words := HudLabel.plain("", 11, HudColors.INK, true)


## `budget` < 0 = the budget of the rules.
func _init(faction: StringName, budget := -1, store_dir := BrigadeStore.DIR) -> void:
	model = BrigadeBuilderModel.new(faction, budget, store_dir)
	var side := SideDefinition.find_for_faction(faction)
	_nato = side == null or side.id == SideDefinition.IDS[0]
	unit_panel = BrigadeUnitPanel.new(_nato)
	name = "BrigadeBuilder"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_background()
	_build_list()
	_build_column()
	add_child(unit_panel)
	add_child(points_line)
	_build_corner()
	_build_ribbon()
	_build_overlays()
	resized.connect(_place)
	_column.minimum_size_changed.connect(_place)
	unit_panel.minimum_size_changed.connect(_place)
	panel.minimum_size_changed.connect(_place_panel)
	HudSize.track(self)
	can_fight = false
	refresh_texts()


func apply_hud_size() -> void:
	_column.add_theme_constant_override(&"separation", roundi(HudSize.px(4.0)))
	_column.custom_minimum_size.x = HudSize.px(COLUMN_WIDTH)
	_header.add_theme_constant_override(&"h_separation", roundi(HudSize.px(4.0)))
	_header.add_theme_constant_override(&"v_separation", roundi(HudSize.px(4.0)))
	_groups.add_theme_constant_override(&"separation", 0)
	for box in _group_boxes:
		box.add_theme_constant_override(&"separation", roundi(HudSize.px(4.0)))
		(box.get_child(0) as MarginContainer).add_theme_constant_override(
			&"margin_top", roundi(HudSize.px(8.0))
		)
	for grid in _grids:
		grid.add_theme_constant_override(&"h_separation", roundi(HudSize.px(SLOT_GAP)))
		grid.add_theme_constant_override(&"v_separation", roundi(HudSize.px(SLOT_GAP)))
	for side: StringName in [&"margin_left", &"margin_right"]:
		_list_frame.add_theme_constant_override(side, roundi(HudSize.px(8.0)))
	_list_frame.add_theme_constant_override(&"margin_top", roundi(HudSize.px(50.0)))
	_list_column.add_theme_constant_override(&"separation", 0)
	for label: Control in [_list_title, _list_hint]:
		(label.get_parent() as MarginContainer).add_theme_constant_override(
			&"margin_left", roundi(HudSize.px(6.0))
		)
	for heading in _list_rows:
		var frame := heading.get_parent() as MarginContainer
		frame.add_theme_constant_override(&"margin_left", roundi(HudSize.px(6.0)))
		frame.add_theme_constant_override(&"margin_top", roundi(HudSize.px(14.0)))
		frame.add_theme_constant_override(&"margin_bottom", roundi(HudSize.px(4.0)))
	_ribbon_row.add_theme_constant_override(&"separation", roundi(HudSize.px(12.0)))
	_style_name()
	_style_toast()
	_place()


## Sets every text in the current language.
func refresh_texts() -> void:
	back_button.text = tr("Back")
	name_edit.placeholder_text = tr("BRIGADE_NEW")
	name_edit.tooltip_text = tr("BRIGADE_NAME")
	_start_from.text = tr("BRIGADE_START_FROM")
	undo_button.text = tr("BRIGADE_UNDO")
	clear_button.text = tr("BRIGADE_CLEAR")
	open_button.text = tr("BRIGADE_OPEN")
	save_button.text = tr("Save")
	fight_button.text = tr("BRIGADE_FIGHT")
	_list_title.text = tr("BRIGADE_UNIT_LIST")
	_list_hint.text = tr("BRIGADE_HINT")
	for i in _list_rows.size():
		var row_name := tr("BRIGADE_ROW_" + String(model.rules.rows[i].id).to_upper())
		_list_rows[i].text = row_name
		_group_names[i].text = row_name
		_group_limits[i].text = tr("BRIGADE_OF %d") % model.rules.rows[i].slots
	_units_limit.text = tr("BRIGADE_OF_UNITS %d") % model.rules.unit_limit
	for ready in ReadyBrigades.shipped().of_faction(model.faction):
		(ready_buttons[ready.id] as HudButton).text = tr(ready.display_name)
	panel.close()
	open_button.set_pressed_no_signal(false)
	refresh()


## Shows the model: slots, list, lines and buttons.
func refresh() -> void:
	for at: Vector2i in slots:
		var slot: BrigadeSlot = slots[at]
		var id := model.id_at(at)
		slot.show_detachment(id, _caption(id))
	for detachment in model.detachments():
		var row: BrigadeUnitRow = unit_rows[detachment.id]
		row.show_state(
			BrigadeBuilderText.units(detachment.units()),
			detachment.points,
			model.fits(detachment.id)
		)
	for i in _group_counts.size():
		_group_counts[i].text = str(model.filled(i))
	_units_count.text = str(model.units())
	points_line.show_points(model.points(), model.budget)
	for ready in ReadyBrigades.shipped().of_faction(model.faction):
		var button: HudButton = ready_buttons[ready.id]
		button.set_pressed_no_signal(model.matches(ready))
	var lines := BrigadeBuilderText.problem_lines(model, model.brigade)
	problems_label.text = "\n".join(lines)
	problems_label.visible = not lines.is_empty()
	undo_button.disabled = not model.can_undo()
	# An empty brigade says so when asked to fight; every other problem dims the button.
	fight_button.disabled = not lines.is_empty()
	if name_edit.text != model.name:
		name_edit.text = model.name
	unit_panel.show_detachment(model.rules.find(model.selected))
	_place()


## Shows a message over the ribbon for a moment.
func say(words: String) -> void:
	toast = words
	_toast_left = TOAST_TIME
	_toast_label.text = words
	_toast_box.visible = words != ""
	_toast_box.reset_size()
	_place_toast()


## A unit was pointed at: the right side shows it.
func point_at(id: StringName) -> void:
	if not _drag.is_empty() or model.rules.find(id) == null:
		return
	model.selected = id
	unit_panel.show_detachment(model.rules.find(id))


## Before the brigade changes: a drag under way and a question about the old state end.
func _settle() -> void:
	if not _drag.is_empty():
		cancel_drag()
	panel.drop_question()


func add(id: StringName) -> void:
	_settle()
	var why := model.add(id)
	if not why.is_empty():
		say(BrigadeBuilderText.refusal(why, model.rules))
	refresh()


func remove(at: Vector2i) -> void:
	_settle()
	if model.remove(at):
		refresh()


func undo() -> void:
	_settle()
	if model.undo():
		refresh()


func clear() -> void:
	_settle()
	if model.clear():
		refresh()


func start_from(ready_id: StringName) -> void:
	_settle()
	model.start_from(ReadyBrigades.shipped().find(ready_id))
	refresh()


## Back: asks first when the brigade is not saved.
func leave() -> void:
	_settle()
	if not model.has_unsaved_changes():
		back_requested.emit()
		return
	open_button.set_pressed_no_signal(false)
	panel.show_leave()
	_place_panel()
	panel.focus_first()


func fight() -> void:
	if model.can_fight():
		brigade_chosen.emit(BrigadeBuilderModel.copy(model.brigade), model.name.strip_edges())
		return
	var lines := BrigadeBuilderText.problem_lines(model, model.brigade, true)
	say(lines[0])


# --- drag and drop ------------------------------------------------------------------------------


## The mouse went down on `id`, in the list (`from` = NOWHERE) or in a slot.
func press(id: StringName, from: Vector2i, at: Vector2) -> void:
	_drag = {
		"id": id,
		"from": from,
		"at": at,
		"moved": false,
		"over": BrigadeBuilderModel.NOWHERE,
		"in_slots": false
	}


## The mouse moved to `at` while down.
func drag_to(at: Vector2) -> void:
	if _drag.is_empty():
		return
	if not _drag["moved"] and at.distance_to(_drag["at"]) < HudSize.px(DRAG_START):
		return
	drag_over(slot_under(at), _groups.get_global_rect().has_point(at), at)


## The dragged unit is over the slot `over` (NOWHERE = none), inside the rows of slots or not.
func drag_over(over: Vector2i, in_slots: bool, at := Vector2.ZERO) -> void:
	if _drag.is_empty() or model.rules.find(_drag["id"]) == null:
		return
	_drag["moved"] = true
	_drag["over"] = over
	_drag["in_slots"] = in_slots
	panel.close()
	open_button.set_pressed_no_signal(false)
	_show_drag(at)


## The mouse was let go: a click without movement, else the drop.
func release() -> void:
	if _drag.is_empty():
		return
	var drag := _drag
	_drag = {}
	var id: StringName = drag["id"]
	var from: Vector2i = drag["from"]
	if not drag["moved"]:
		if from == BrigadeBuilderModel.NOWHERE:
			add(id)
		else:
			point_at(id)
		return
	var done := model.drop(id, from, drag["over"], drag["in_slots"])
	if done["action"] == &"refused":
		say(BrigadeBuilderText.refusal(done["refusal"], model.rules))
	_end_drag()


func cancel_drag() -> void:
	_drag = {}
	_end_drag()


## The words hanging under the dragged unit.
func ghost_words() -> String:
	return _ghost_words.text if _ghost.visible else ""


func slot_under(at: Vector2) -> Vector2i:
	for where: Vector2i in slots:
		if (slots[where] as BrigadeSlot).get_global_rect().has_point(at):
			return where
	return BrigadeBuilderModel.NOWHERE


func _show_drag(at: Vector2) -> void:
	var id: StringName = _drag["id"]
	var from: Vector2i = _drag["from"]
	var preview := model.preview(id, from, _drag["over"], _drag["in_slots"])
	var action: StringName = preview["action"]
	var target: Vector2i = preview["target"]
	var row := model.row_of(id)
	var refused := action == &"refused"
	for where: Vector2i in slots:
		var slot: BrigadeSlot = slots[where]
		slot.dragging = true
		var mark := BrigadeSlot.Mark.NONE
		if where == from:
			mark = BrigadeSlot.Mark.SOURCE
		elif where == target:
			mark = BrigadeSlot.Mark.REFUSED if refused else BrigadeSlot.Mark.TARGET
		elif where.x == row:
			mark = BrigadeSlot.Mark.FITS
		slot.mark = mark
	for i in _group_boxes.size():
		_group_boxes[i].modulate.a = 1.0 if i == row else 0.35
	var removing := action == &"remove"
	_list.queue_redraw()
	_list.set_meta(&"removing", removing)
	_list_frame.modulate.a = 0.4 if removing else 1.0
	points_line.show_points(model.points(), model.budget, preview["delta"])
	_ghost.visible = true
	_ghost_drawing.show_unit(id, _nato, GHOST * HudSize.factor())
	_ghost_words.text = _drag_words(preview, id)
	_ghost_tag.visible = _ghost_words.text != ""
	_style_ghost(refused)
	_place_ghost(at)


func _drag_words(preview: Dictionary, id: StringName) -> String:
	var words := ""
	match preview["action"]:
		&"refused":
			words = BrigadeBuilderText.refusal(preview["refusal"], model.rules)
		&"remove":
			words = tr("BRIGADE_REMOVE")
		&"swap":
			words = tr("BRIGADE_SWAP")
		&"move":
			words = tr("BRIGADE_MOVE")
		&"replace":
			words = tr("BRIGADE_REPLACES %s") % BrigadeBuilderText.unit_name(preview["replaced"])
		&"add":
			words = BrigadeBuilderText.counted("BRIGADE_PLUS", model.rules.find(id).points)
		_ when _drag["from"] == BrigadeBuilderModel.NOWHERE:
			if model.first_free(model.row_of(id)) == BrigadeBuilderModel.NOWHERE:
				words = tr("BRIGADE_NO_FREE_SLOT")
			else:
				words = BrigadeBuilderText.points(model.rules.find(id).points)
	return words


func _end_drag() -> void:
	_ghost.visible = false
	for where: Vector2i in slots:
		var slot: BrigadeSlot = slots[where]
		slot.dragging = false
		slot.mark = BrigadeSlot.Mark.NONE
	for box in _group_boxes:
		box.modulate.a = 1.0
	_list.set_meta(&"removing", false)
	_list_frame.modulate.a = 1.0
	_list.queue_redraw()
	refresh()


# --- saving -------------------------------------------------------------------------------------


func open_list() -> void:
	if panel.mode == BrigadeSavedPanel.Mode.LIST:
		close_panel()
		return
	panel.show_list(model)
	open_button.set_pressed_no_signal(true)
	_place_panel()
	panel.focus_first()


func close_panel() -> void:
	panel.close()
	open_button.set_pressed_no_signal(false)


func save() -> void:
	_saved(model.save())


func save_as(new_name: String) -> void:
	_saved(model.save_as(new_name))


func replace_taken() -> void:
	_saved(model.replace_taken())


func _saved(status: String) -> void:
	open_button.set_pressed_no_signal(false)
	match status:
		"ask_name":
			panel.show_ask_name(model.name)
		"taken":
			panel.show_taken(model.name.strip_edges())
		"saved":
			panel.close()
			say(tr("BRIGADE_SAVED %s") % model.name.strip_edges())
		"bad_name":
			say(tr("BRIGADE_BAD_NAME"))
		_:
			say(tr("BRIGADE_WRITE_FAILED"))
	refresh()
	_place_panel()
	panel.focus_first()


func _load_saved(path: String) -> void:
	if model.load_saved(path):
		close_panel()
		refresh()


func _delete_saved(path: String) -> void:
	if not model.delete_saved(path):
		say(tr("BRIGADE_WRITE_FAILED"))
	panel.show_list(model)
	_place_panel()


# --- input --------------------------------------------------------------------------------------


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		drag_to(motion.global_position)
		return
	var click := event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT and not click.pressed:
		release()
		return
	if event.is_action_pressed(&"ui_cancel"):
		escape()
		get_viewport().set_input_as_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or not is_visible_in_tree():
		return
	if key.keycode == KEY_Z and (key.ctrl_pressed or key.meta_pressed):
		undo()
		get_viewport().set_input_as_handled()
		return
	# Nothing has the keyboard until it is asked for: it starts in the list of units.
	var moves: Array[int] = [KEY_TAB, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]
	if key.keycode in moves and get_viewport().gui_get_focus_owner() == null:
		(unit_rows.values()[0] as Control).grab_focus()
		get_viewport().set_input_as_handled()


## Esc: the drag, then the question, then the list, then the name field, then the screen.
func escape() -> void:
	if not _drag.is_empty():
		cancel_drag()
	elif panel.mode == BrigadeSavedPanel.Mode.LIST and panel.question != "":
		panel.keep()
	elif panel.mode != BrigadeSavedPanel.Mode.CLOSED:
		close_panel()
	elif name_edit.has_focus():
		name_edit.release_focus()
	else:
		leave()


func _process(delta: float) -> void:
	if _toast_left <= 0.0:
		return
	_toast_left -= delta
	if _toast_left <= 0.0:
		say("")
		_toast_left = 0.0


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_RESIZED] and not _drag.is_empty():
		cancel_drag()


# --- building -----------------------------------------------------------------------------------


func _build_background() -> void:
	var fill := ColorRect.new()
	fill.color = HudColors.BACKGROUND
	fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fill)
	_background.texture = MenuMapData.shipped().picture
	_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_background.self_modulate = BACKDROP_DIM
	add_child(_background)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shade.draw.connect(
		func() -> void:
			var down := _shade.size.y * 0.16
			_gradient(_shade, Rect2(0, 0, _shade.size.x, down), SHADE, Color(SHADE, 0.0))
	)
	add_child(_shade)


func _build_list() -> void:
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.draw.connect(_draw_list)
	add_child(_list)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_list.add_child(scroll)
	_list_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list_frame)
	_list_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list_frame.add_child(_list_column)
	_indented(_list_column, _list_title)
	_indented(_list_column, _list_hint)
	for i in model.rules.rows.size():
		var heading := HudLabel.new("", 11, HudColors.WARN_TEXT)
		_indented(_list_column, heading)
		_list_rows.append(heading)
		for detachment in model.detachments():
			if model.rules.row_index(detachment.row) != i:
				continue
			var row := BrigadeUnitRow.new(detachment.id, _nato)
			row.grabbed.connect(
				func(from_row: BrigadeUnitRow, at: Vector2) -> void:
					point_at(from_row.unit_id)
					press(from_row.unit_id, BrigadeBuilderModel.NOWHERE, at)
			)
			row.activated.connect(func(from_row: BrigadeUnitRow) -> void: add(from_row.unit_id))
			row.pointed_at.connect(
				func(from_row: BrigadeUnitRow) -> void: point_at(from_row.unit_id)
			)
			_list_column.add_child(row)
			unit_rows[detachment.id] = row


func _build_column() -> void:
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_column)
	_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(_header)
	name_edit.max_length = BrigadeTemplate.MAX_NAME
	name_edit.text_changed.connect(
		func(text: String) -> void:
			model.name = text
			panel.drop_question()
	)
	name_edit.text_submitted.connect(func(_text: String) -> void: name_edit.release_focus())
	_header.add_child(name_edit)
	_start_from.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header.add_child(_start_from)
	for ready in ReadyBrigades.shipped().of_faction(model.faction):
		var button := HudButton.new("", HudButton.Kind.PLAIN, true)
		button.compact = true
		button.pressed.connect(start_from.bind(ready.id))
		_header.add_child(button)
		ready_buttons[ready.id] = button
	_groups.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(_groups)
	for i in model.rules.rows.size():
		_build_group(i)
	_column.add_child(problems_label)


func _build_group(row: int) -> void:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_groups.add_child(box)
	_group_boxes.append(box)
	var frame := MarginContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(frame)
	var heading := HBoxContainer.new()
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(heading)
	var words := HudLabel.new("", 11, HudColors.WARN_TEXT)
	var count := HudLabel.new("", 11, Color.WHITE, true)
	var limit := HudLabel.new("", 11, HudColors.WARN_TEXT)
	for label: HudLabel in [words, count, limit]:
		heading.add_child(label)
	_group_names.append(words)
	_group_counts.append(count)
	_group_limits.append(limit)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(grid)
	_grids.append(grid)
	for i in model.rules.rows[row].slots:
		var slot := BrigadeSlot.new(Vector2i(row, i), _nato)
		slot.grabbed.connect(
			func(from: BrigadeSlot, at: Vector2) -> void:
				point_at(from.unit_id)
				press(from.unit_id, from.at, at)
		)
		slot.remove_asked.connect(func(from: BrigadeSlot) -> void: remove(from.at))
		slot.pointed_at.connect(func(from: BrigadeSlot) -> void: point_at(from.unit_id))
		grid.add_child(slot)
		slots[slot.at] = slot


func _build_corner() -> void:
	_logo.texture = LOGO
	_logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_logo)
	back_button.pressed.connect(leave)
	add_child(back_button)


func _build_ribbon() -> void:
	_ribbon.mouse_filter = Control.MOUSE_FILTER_STOP
	_ribbon.draw.connect(
		func() -> void:
			var box := Rect2(Vector2.ZERO, _ribbon.size)
			_gradient(_ribbon, box, HudColors.RIBBON_TOP, HudColors.RIBBON_BOTTOM)
	)
	add_child(_ribbon)
	_ribbon_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ribbon.add_child(_ribbon_row)
	var counts := HBoxContainer.new()
	counts.add_child(_units_count)
	counts.add_child(_units_limit)
	counts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ribbon_row.add_child(counts)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ribbon_row.add_child(space)
	undo_button.pressed.connect(undo)
	clear_button.pressed.connect(clear)
	open_button.pressed.connect(open_list)
	save_button.pressed.connect(save)
	fight_button.pressed.connect(fight)
	for button: HudButton in [undo_button, clear_button, open_button, save_button, fight_button]:
		_ribbon_row.add_child(button)


func _build_overlays() -> void:
	panel.load_asked.connect(_load_saved)
	panel.delete_asked.connect(_delete_saved)
	panel.name_given.connect(save_as)
	panel.replace_asked.connect(replace_taken)
	panel.leave_asked.connect(func() -> void: back_requested.emit())
	add_child(panel)
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_box.add_child(_toast_label)
	_toast_box.hide()
	add_child(_toast_box)
	_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ghost.z_index = 10
	_ghost.add_child(_ghost_drawing)
	_ghost_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ghost_tag.add_child(_ghost_words)
	_ghost.add_child(_ghost_tag)
	_ghost.hide()
	add_child(_ghost)


func _indented(parent: Control, content: Control) -> void:
	var frame := MarginContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(content)
	parent.add_child(frame)


func _caption(id: StringName) -> String:
	if id == Brigade.EMPTY:
		return ""
	var detachment := model.rules.find(id)
	if detachment == null:
		return String(id).left(14)
	return "%d %s" % [detachment.units(), BrigadeBuilderText.unit_name(id)]


func _style_name() -> void:
	name_edit.custom_minimum_size.x = HudSize.px(NAME_WIDTH)
	name_edit.add_theme_font_override(&"font", HudPaint.font(true))
	name_edit.add_theme_font_size_override(&"font_size", HudSize.font_px(20))
	name_edit.add_theme_color_override(&"font_color", Color.WHITE)
	name_edit.add_theme_color_override(&"font_placeholder_color", Color(HudColors.SOFT, 0.7))
	for state: StringName in [&"normal", &"focus"]:
		var box := StyleBoxFlat.new()
		box.draw_center = false
		box.border_color = HudColors.LINE if state == &"focus" else Color(HudColors.LINE, 0.0)
		box.border_width_bottom = 1
		box.content_margin_top = HudSize.px(2.0)
		box.content_margin_bottom = HudSize.px(2.0)
		name_edit.add_theme_stylebox_override(state, box)


func _style_toast() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = HudColors.WARN
	box.set_corner_radius_all(roundi(HudSize.px(2.0)))
	box.content_margin_left = HudSize.px(10.0)
	box.content_margin_right = HudSize.px(10.0)
	box.content_margin_top = HudSize.px(4.0)
	box.content_margin_bottom = HudSize.px(4.0)
	_toast_box.add_theme_stylebox_override(&"panel", box)


func _style_ghost(refused: bool) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = HudColors.RUSSIA if refused else HudColors.ICE
	box.set_corner_radius_all(roundi(HudSize.px(2.0)))
	box.content_margin_left = HudSize.px(7.0)
	box.content_margin_right = HudSize.px(7.0)
	box.content_margin_top = HudSize.px(2.0)
	box.content_margin_bottom = HudSize.px(2.0)
	_ghost_tag.add_theme_stylebox_override(&"panel", box)
	_ghost_words.set_ink(HudColors.RUSSIA_INK if refused else HudColors.INK)


func _place_ghost(at: Vector2) -> void:
	_ghost_tag.reset_size()
	var tag := _ghost_tag.get_combined_minimum_size() if _ghost_tag.visible else Vector2.ZERO
	var gap := HudSize.px(5.0)
	var whole := Vector2(maxf(_ghost_drawing.size.x, tag.x), _ghost_drawing.size.y + gap + tag.y)
	_ghost.size = whole
	_ghost_drawing.position = Vector2((whole.x - _ghost_drawing.size.x) * 0.5, 0.0)
	_ghost_tag.size = tag
	_ghost_tag.position = Vector2((whole.x - tag.x) * 0.5, _ghost_drawing.size.y + gap).round()
	var corner := at - get_global_rect().position - whole * Vector2(0.5, 0.7)
	_ghost.position = corner.clamp(Vector2.ZERO, (size - whole).max(Vector2.ZERO)).round()


func _place() -> void:
	if size.x <= 0.0 or size.y <= 0.0 or points_line.get_parent() == null:
		return
	var ribbon_height := HudSize.px(RIBBON)
	_ribbon.position = Vector2(0.0, size.y - ribbon_height)
	_ribbon.size = Vector2(size.x, ribbon_height)
	_ribbon_row.offset_left = HudSize.px(14.0)
	_ribbon_row.offset_right = -HudSize.px(14.0)
	_list.position = Vector2.ZERO
	_list.size = Vector2(HudSize.px(LIST_WIDTH), size.y - ribbon_height)
	var left := HudSize.px(LIST_WIDTH)
	var line := BrigadePointsLine.SIZE * HudSize.factor()
	points_line.position = Vector2(left + (size.x - left - line.x) * 0.5, 0.0).round()
	back_button.position = BACK_AT * HudSize.factor()
	back_button.reset_size()
	_logo.position = LOGO_AT * HudSize.factor()
	_logo.size = (
		Vector2(LOGO_WIDTH, LOGO_WIDTH * LOGO.get_height() / LOGO.get_width()) * HudSize.factor()
	)
	var column := _column.get_combined_minimum_size()
	var side := unit_panel.get_combined_minimum_size()
	_column.size = column
	unit_panel.size = side
	var width := column.x + HudSize.px(COLUMN_GAP) + side.x
	var room := size.y - HudSize.px(TOP) - ribbon_height
	var x := left + maxf(0.0, (size.x - left - width) * 0.5)
	var y := HudSize.px(TOP) + maxf(0.0, (room - maxf(column.y, side.y)) * 0.5)
	_column.position = Vector2(x, y).round()
	unit_panel.position = Vector2(x + column.x + HudSize.px(COLUMN_GAP), y).round()
	_place_panel()
	_place_toast()
	_list.queue_redraw()
	_shade.queue_redraw()


func _place_panel() -> void:
	var needed := panel.get_combined_minimum_size()
	panel.size = needed
	panel.position = (size - needed - Vector2(PANEL_RIGHT, PANEL_BOTTOM) * HudSize.factor()).round()


func _place_toast() -> void:
	var needed := _toast_box.get_combined_minimum_size()
	_toast_box.size = needed
	_toast_box.position = (
		Vector2((size.x - needed.x) * 0.5, size.y - HudSize.px(TOAST_BOTTOM) - needed.y).round()
	)


func _draw_list() -> void:
	var box := Rect2(Vector2.ZERO, _list.size)
	_gradient(_list, box, LIST_TOP, LIST_BOTTOM)
	_list.draw_rect(Rect2(_list.size.x - 1.0, 0.0, 1.0, _list.size.y), HudColors.LINE)
	if _list.get_meta(&"removing", false):
		_list.draw_rect(box.grow(-1.0), HudColors.RUSSIA, false, 2.0)


static func _gradient(item: CanvasItem, box: Rect2, top: Color, bottom: Color) -> void:
	var corners := PackedVector2Array(
		[
			box.position,
			Vector2(box.end.x, box.position.y),
			box.end,
			Vector2(box.position.x, box.end.y)
		]
	)
	item.draw_polygon(corners, PackedColorArray([top, top, bottom, bottom]))
