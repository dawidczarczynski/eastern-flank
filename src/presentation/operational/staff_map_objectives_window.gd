class_name StaffMapObjectivesWindow
extends StaffMapScrollWindow
## The goals (TASK-175a / 177, HUD v4: TASK-346k, docs/design/hud_v4/screens.html goals()): a glass
## window at the left with the main goal, the points the viewer's side would have if the war ended
## today, a line per goal with its points in the holder's colour, and what raising the war costs.
## Only the viewer's own and the neutral goals. Up / Down choose a line; Enter or a click asks for
## its place (`centre_requested`). Holds no rules, shows StaffMapObjectivesModel.window.

## A line was chosen (click or Enter): the hexes to bring into view (one hex, or a link's two ends).
signal centre_requested(hexes: Array[Vector2i])
## The chosen line changed to one with `hexes` (or to none: empty).
signal selection_changed(hexes: Array[Vector2i])

const GLASS_WIDTH := 360.0
const INNER := GLASS_WIDTH - 24.0
const POINTS_WIDTH := 34.0
const TEXT_WIDTH := INNER - POINTS_WIDTH - 24.0

var _rows: Array[GoalRow] = []
var _model := {}
var _selected := -1


## One goal: points, title, lines; the whole row reacts to the mouse.
class GoalRow:
	extends PanelContainer

	signal pressed

	var _on := false
	var _hover := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(_set_hover.bind(true))
		mouse_exited.connect(_set_hover.bind(false))
		HudSize.track(self)

	func set_selected(value: bool) -> void:
		_on = value
		apply_hud_size()

	func is_selected() -> bool:
		return _on

	func _set_hover(value: bool) -> void:
		_hover = value
		apply_hud_size()

	func _gui_input(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if click != null and click.button_index == MOUSE_BUTTON_LEFT and not click.pressed:
			pressed.emit()
			accept_event()

	func apply_hud_size() -> void:
		var box := StyleBoxFlat.new()
		box.bg_color = HudColors.CHOSEN if _on else Color(HudColors.BLUE, 0.12 if _hover else 0.0)
		box.set_corner_radius_all(roundi(HudSize.px(2.0)))
		box.set_content_margin_all(HudSize.px(4.0))
		add_theme_stylebox_override(&"panel", box)


func _init() -> void:
	super(GLASS_WIDTH)
	name = "ObjectivesWindow"


## Fills the window for `viewer` from `state`; the chosen line is kept.
func show_objectives(state: OperationalState, viewer: int) -> void:
	_model = StaffMapObjectivesModel.window(state, viewer)
	_clear_lines()
	_rows.clear()
	tab_text = _model["heading"]
	_column.add_child(HudLabel.plain(_model["line"], 12, HudColors.SOFT, false, INNER))
	_add_points(HudColors.side(viewer == 0))
	_gap(4.0)
	var models: Array[Dictionary] = _model["rows"]
	if _selected >= models.size():
		_selected = -1
	for i in models.size():
		var goal := _goal(models[i], viewer)
		goal.set_selected(i == _selected)
		goal.pressed.connect(activate_row.bind(i))
		_rows.append(goal)
		_column.add_child(goal)
	_gap()
	_column.add_child(HudLabel.plain(_model["cost"], 12, HudColors.SOFT, false, INNER))
	_measure()


## Whether the window took the key (Up / Down move the choice and wrap, Enter centres).
func handle_key(keycode: Key) -> bool:
	if not is_open() or _rows.is_empty():
		return false
	match keycode:
		KEY_UP:
			select_row(posmod(_selected - 1, _rows.size()) if _selected >= 0 else _rows.size() - 1)
		KEY_DOWN:
			select_row(posmod(_selected + 1, _rows.size()))
		KEY_ENTER, KEY_KP_ENTER:
			activate_row(maxi(_selected, 0))
		_:
			return false
	return true


## Chooses line `index` (no centring). -1 clears the choice.
func select_row(index: int) -> void:
	if index == _selected:
		return
	_selected = index if index >= 0 and index < _rows.size() else -1
	for i in _rows.size():
		_rows[i].set_selected(i == _selected)
	if _selected >= 0 and is_inside_tree():
		_reveal(_rows[_selected])
	selection_changed.emit(_hexes_of(_selected))


## Chooses line `index` and asks for its place (a click or Enter).
func activate_row(index: int) -> void:
	if index < 0 or index >= _rows.size():
		return
	select_row(index)
	centre_requested.emit(_hexes_of(index))


func selected_row() -> int:
	return _selected


## Closing clears the choice (the rings on the map go with it).
func close() -> bool:
	var was_open := super()
	if was_open or _selected >= 0:
		_selected = -1
		for goal in _rows:
			goal.set_selected(false)
		selection_changed.emit([] as Array[Vector2i])
	return was_open


func row_count() -> int:
	return _rows.size()


func row_model(index: int) -> Dictionary:
	return _model["rows"][index]


func row_button(index: int) -> Control:
	return _rows[index]


func _hexes_of(index: int) -> Array[Vector2i]:
	if index < 0 or index >= _rows.size():
		return [] as Array[Vector2i]
	var hexes: Array[Vector2i] = row_model(index)["hexes"]
	return hexes.duplicate()


## "10 of 55 points if the war ended today" with its bar.
func _add_points(ink: Color) -> void:
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override(&"separation", roundi(HudSize.px(8.0)))
	line.add_child(HudLabel.plain(str(_model["points"]), 24, Color.WHITE, true))
	var words := HudLabel.plain(
		tr("of %d points if the war ended today") % _model["most"], 12, HudColors.ICE
	)
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(words)
	_column.add_child(line)
	var share := float(_model["points"]) / maxf(_model["most"], 1.0)
	_column.add_child(_bar(share, ink))


func _bar(share: float, ink: Color) -> HudValueBar:
	var bar := HudValueBar.new(share, ink, Vector2(10, 4))
	bar.track = Color(HudColors.SOFT, 0.25)
	bar.size_flags_horizontal = Control.SIZE_FILL
	return bar


func _goal(model: Dictionary, viewer: int) -> GoalRow:
	var mine: bool = model["status"] == StaffMapObjectivesModel.MINE
	var ink := HudColors.SOFT
	if model["status"] != StaffMapObjectivesModel.NONE:
		ink = HudColors.side(mine == (viewer == 0))
	var goal := GoalRow.new()
	goal.tooltip_text = tr("Click: show the place on the map")
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override(&"separation", roundi(HudSize.px(6.0)))
	goal.add_child(line)
	var points := HudLabel.plain(
		("+%d" if mine else "%d") % int(model["points"]), 12, ink, true, POINTS_WIDTH
	)
	points.autowrap_mode = TextServer.AUTOWRAP_OFF
	points.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	line.add_child(points)
	var text := VBoxContainer.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override(&"separation", 0)
	line.add_child(text)
	text.add_child(HudLabel.plain(model["title"], 12, Color.WHITE, false, TEXT_WIDTH))
	if int(model.get("need", 0)) > 0:
		text.add_child(HudLabel.plain(model["progress"], 11, HudColors.WARN_TEXT))
		text.add_child(_bar(float(model["closed_rounds"]) / int(model["need"]), HudColors.WARN))
		var gap := Control.new()
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gap.custom_minimum_size.y = HudSize.px(3.0)
		text.add_child(gap)
	for words: String in model["lines"]:
		text.add_child(HudLabel.plain(words, 11, HudColors.SOFT, false, TEXT_WIDTH))
	return goal
