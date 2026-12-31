class_name StaffMapHudV4
extends Control
## The HUD v4 set of the staff map (TASK-346g, docs/design/hud_v4/hud_and_map.html "Forces"): time
## line at the top, plain buttons at the top left, ribbon with the tabs Forces / Strikes / Politics,
## what the open tab holds (the side's formations, or a StaffMapRibbonPage) and End turn, one line
## about the hovered hex over the ribbon and the facts of a formation as text on the map. Shows
## what the OperationalState says and only reports clicks.

signal menu_pressed
signal war_pressed
signal end_turn_pressed
signal formation_chosen(id: StringName)
signal posture_picked(posture: StringName)
signal cancel_pressed
## &"map", &"report", &"objectives", &"journal" and the tabs &"forces", &"strikes", &"politics".
signal opened(what: StringName)

const EDGE := Vector2(14, 12)
const ROW_GAP := 6.0
const BUTTONS := {&"map": "Map", &"report": "Report", &"objectives": "Goals", &"journal": "Journal"}
const BUTTON_KEYS := {&"map": "", &"report": "R", &"objectives": "O", &"journal": "J"}
const TABS := {&"forces": "Forces", &"strikes": "Strikes", &"politics": "Politics"}
const INFO_TOP := 84.0
const INFO_WIDTH := 300.0

var line := HudTimeLine.new()
var menu := HudButton.new()
var ribbon := HudRibbon.new()
var end_turn := HudButton.new("", HudButton.Kind.MAIN)
var _buttons := {}  # StringName -> HudButton
var _tabs := {}  # StringName -> HudTab
var _row := HBoxContainer.new()
var _war := Button.new()  # invisible, over the level of the war
var _can_act := HudMapText.new("", 12, HudColors.SOFT)
var _hex := HudMapText.new("", 12, HudColors.ICE)
var _info := VBoxContainer.new()
var _info_id: StringName = &""
var _built_ids: Array[StringName] = []
var _details := {}  # StringName -> ForceDetails
var _chosen: StringName = &""
var _quiet := false  # slots change because the map's selection did
var _pages := {}  # tab -> StaffMapRibbonPage; Forces is this class itself
var _tab: StringName = &"forces"


## March / Attack / Defend, units, arrival and Cancel order beside the chosen formation.
class ForceDetails:
	extends HBoxContainer

	var postures := {}  # StringName -> HudButton
	var cancel := HudButton.new()
	var units := HudMapText.new("", 12, HudColors.ICE, true)
	var note := HudMapText.new("", 12, HudColors.SOFT)

	func _init() -> void:
		alignment = BoxContainer.ALIGNMENT_BEGIN
		for posture in OperationalPosture.NAMES:
			var button := HudButton.new("", HudButton.Kind.PLAIN, true)
			add_child(button)
			postures[posture] = button
		add_child(cancel)
		var facts := VBoxContainer.new()
		facts.alignment = BoxContainer.ALIGNMENT_CENTER
		facts.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for text: HudMapText in [units, note]:
			text.outlined = false
			facts.add_child(text)
		add_child(facts)
		HudSize.track(self)

	func apply_hud_size() -> void:
		add_theme_constant_override(&"separation", roundi(HudSize.px(5.0)))


func _init() -> void:
	name = "HudV4"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	set_anchors_preset(Control.PRESET_FULL_RECT)
	line.sides_named = false
	line.steps = StaffMapTimeLineModel.STEPS
	add_child(line)
	_war.flat = true
	_war.focus_mode = Control.FOCUS_NONE
	for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		_war.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	_war.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_war.pressed.connect(func() -> void: war_pressed.emit())
	add_child(_war)
	menu.pressed.connect(func() -> void: menu_pressed.emit())
	add_child(menu)
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_row)
	for id: StringName in BUTTONS:
		var button := HudButton.new("", HudButton.Kind.PLAIN, true)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: opened.emit(id))
		_row.add_child(button)
		_buttons[id] = button
	for id: StringName in TABS:
		var tab := HudTab.new()
		tab.pressed.connect(func() -> void: opened.emit(id))
		ribbon.add_tab(tab)
		_tabs[id] = tab
	menu.focus_mode = Control.FOCUS_NONE
	_can_act.outlined = false
	_can_act.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ribbon.add_to_end(_can_act)
	end_turn.focus_mode = Control.FOCUS_NONE
	end_turn.pressed.connect(func() -> void: end_turn_pressed.emit())
	ribbon.add_to_end(end_turn)
	ribbon.slot_chosen.connect(_on_slot_chosen)
	add_child(ribbon)
	add_child(_hex)
	_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_info)
	HudSize.track(self)
	resized.connect(apply_hud_size)
	refresh_texts()


func apply_hud_size() -> void:
	var k := HudSize.factor()
	line.size = HudTimeLine.BOX * k
	line.position = Vector2(roundf((size.x - line.size.x) * 0.5), 0.0)
	var war_x := HudTimeLine.LINE_X + HudTimeLine.LINE_WIDTH + 8.0
	_war.position = line.position + Vector2(war_x, 14.0) * k
	_war.size = Vector2(HudTimeLine.BOX.x - war_x, 32.0) * k
	menu.position = EDGE * k
	menu.reset_size()
	_row.position = Vector2(EDGE.x, EDGE.y + HudButton.HEIGHT + ROW_GAP) * k
	_row.add_theme_constant_override(&"separation", roundi(ROW_GAP * k))
	_row.reset_size()
	_hex.position = Vector2(EDGE.x * k, size.y - (HudRibbon.HEIGHT + 24.0) * k)
	_info.position = Vector2(EDGE.x, INFO_TOP) * k
	_info.add_theme_constant_override(&"separation", 0)


## Sets the fixed words in the current language.
func refresh_texts() -> void:
	menu.text = tr("Menu")
	for id: StringName in BUTTONS:
		var button: HudButton = _buttons[id]
		button.text = tr(BUTTONS[id])
		var key: String = BUTTON_KEYS[id]
		button.tooltip_text = "" if key == "" else tr("Key %s") % key
	for id: StringName in TABS:
		(_tabs[id] as HudTab).text = tr(TABS[id])
	end_turn.text = tr("End turn")
	_war.tooltip_text = tr("Levels of the war")
	_built_ids.clear()  # the details are made again in the new language
	if _pages.has(_tab):
		(_pages[_tab] as StaffMapRibbonPage).rebuild()
		_show_end_words()
	apply_hud_size()


## What the ribbon holds while `tab` is open.
func add_page(tab: StringName, page: StaffMapRibbonPage) -> void:
	_pages[tab] = page
	page.end_changed.connect(_show_end_words)


## Fills the ribbon for `tab`; true when it changed (Forces is filled by the next show_state).
func set_tab(tab: StringName) -> bool:
	if tab == _tab:
		return false
	if _pages.has(_tab):
		(_pages[_tab] as StaffMapRibbonPage).leave()
	_tab = tab
	_built_ids.clear()
	_details.clear()
	ribbon.clear_slots()
	if _pages.has(tab):
		(_pages[tab] as StaffMapRibbonPage).enter(ribbon)
	_show_end_words()
	return true


func tab() -> StringName:
	return _tab


## The words before End turn: what the open tab has left to do.
func end_words() -> String:
	return _can_act.text


func _show_end_words() -> void:
	if _pages.has(_tab):
		var page: StaffMapRibbonPage = _pages[_tab]
		_can_act.text = page.end_text()
		_can_act.tooltip_text = page.end_hint()
		_can_act.mouse_filter = (
			Control.MOUSE_FILTER_PASS if page.end_hint() != "" else Control.MOUSE_FILTER_IGNORE
		)


## Under a full screen of the campaign only the time line and Menu stay.
func set_quiet(quiet: bool) -> void:
	for part: Control in [_row, ribbon, _hex, _info]:
		part.visible = not quiet
	_war.disabled = quiet
	_war.mouse_filter = Control.MOUSE_FILTER_IGNORE if quiet else Control.MOUSE_FILTER_STOP


## Lights the tab and the buttons of what is open: `tab` one of TABS, `open` ids of BUTTONS.
func set_open(tab: StringName, open: Array[StringName]) -> void:
	for id: StringName in _tabs:
		(_tabs[id] as HudTab).set_pressed_no_signal(id == tab)
	for id: StringName in _buttons:
		(_buttons[id] as HudButton).set_pressed_no_signal(open.has(id))


func show_state(state: OperationalState, viewer: int, blocker: String, busy: bool) -> void:
	_show_time_line(StaffMapTimeLineModel.build(state, viewer))
	if _tab == &"forces":
		_show_forces(state, viewer)
		var counts := StaffMapForcesModel.can_act(state, viewer)
		_can_act.text = tr("%d of %d can act") % [counts.x, counts.y]
		_can_act.tooltip_text = ""
	end_turn.disabled = blocker != "" or busy or state.current_player != viewer
	end_turn.tooltip_text = tr("END_TURN_BLOCKED_" + blocker.to_upper()) if blocker != "" else ""


func _show_time_line(model: Dictionary) -> void:
	line.title = model["title"]
	line.current = model["current"]
	line.ringed = model["day_steps"]
	line.events = model["events"]
	line.left_text = model["weather"]
	line.right_text = model["war_name"]
	line.war_level = model["war_level"]
	line.war_levels = model["war_levels"]
	line.enemy_turn = model["enemy_turn"]
	line.refresh()


func _show_forces(state: OperationalState, viewer: int) -> void:
	var ids: Array[StringName] = []
	for formation in state.formations:
		if formation.owner_id == viewer:
			ids.append(formation.id)
	if ids != _built_ids:
		_build_slots(ids)
	for slot in ribbon.slots():
		var force := slot as StaffMapForceSlot
		var formation := state.get_formation(force.formation_id)
		force.show_formation(formation, viewer == 0)
		force.tooltip_text = (
			"%s, %s" % [tr(formation.display_name), tr(formation.parent)]
			if formation.parent != ""
			else tr(formation.display_name)
		)
		var details: ForceDetails = _details[formation.id]
		var units := StaffMapForcesModel.units(formation)
		details.units.text = tr("%d of %d units") % [units.x, units.y]
		var arrival := StaffMapForcesModel.arrival_text(state, formation)
		details.note.text = arrival if arrival != "" else tr("Click the map to send it")
		details.cancel.visible = formation.order != null


func _build_slots(ids: Array[StringName]) -> void:
	_built_ids = ids
	_details.clear()
	ribbon.clear_slots()
	for id in ids:
		var details := ForceDetails.new()
		details.cancel.text = tr("Cancel order")
		details.cancel.tooltip_text = tr("Key %s") % "X"
		details.cancel.focus_mode = Control.FOCUS_NONE
		details.cancel.pressed.connect(func() -> void: cancel_pressed.emit())
		for posture: StringName in details.postures:
			var button: HudButton = details.postures[posture]
			button.text = tr("POSTURE_" + String(posture).to_upper())
			var number := OperationalPosture.NAMES.find(posture) + 1
			button.tooltip_text = (
				"%s\n%s" % [tr("POSTURE_HINT_" + String(posture).to_upper()), tr("Key %d") % number]
			)
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(func() -> void: posture_picked.emit(posture))
		var slot := StaffMapForceSlot.new()
		slot.formation_id = id
		slot.focus_mode = Control.FOCUS_NONE
		_details[id] = details
		ribbon.add_slot(slot, details)
	var chosen := _chosen
	_chosen = &""
	choose(chosen)


## Follows the map's selection: &"" or the other side's formation leaves no slot chosen.
func choose(id: StringName) -> void:
	if id == _chosen:
		return
	_chosen = id
	if _tab != &"forces":
		return
	_quiet = true
	for slot in ribbon.slots():
		var on := (slot as StaffMapForceSlot).formation_id == id
		if slot.button_pressed != on:
			slot.button_pressed = on
		if on:
			ribbon.reveal(slot)
	_quiet = false


## The posture lit for the chosen formation and whether the buttons react.
func set_posture(active: StringName, enabled: bool) -> void:
	var details: ForceDetails = _details.get(_chosen)
	if details == null:
		return
	for posture: StringName in details.postures:
		var button: HudButton = details.postures[posture]
		button.set_pressed_no_signal(posture == active)
		if button.disabled == enabled:
			button.disabled = not enabled
	if details.cancel.disabled == enabled:
		details.cancel.disabled = not enabled


func details_of(id: StringName) -> ForceDetails:
	return _details.get(id)


## One line over the ribbon about the hex under the cursor ("" = none).
func set_hex_text(words: String) -> void:
	if _hex.text != words:
		_hex.text = words


func hex_text() -> String:
	return _hex.text


## The facts of `formation` as text at the top left; the other side's only as far as the map shows.
func show_info(formation: Formation, viewer: int, place: String, origin: String) -> void:
	hide_info()
	_info_id = formation.id
	var own := formation.owner_id == viewer
	_info_line(tr(formation.display_name), Color.WHITE, true, 13)
	if formation.parent != "":
		_info_line(tr(formation.parent), HudColors.SOFT)
	if origin != "":
		_info_line(tr(origin), HudColors.SOFT)
	if place != "":
		_info_line(place, HudColors.ICE)
	if own:
		var units := StaffMapForcesModel.units(formation)
		_info_line(tr("%d of %d units") % [units.x, units.y], HudColors.ICE, true)
		_info_line(tr("Readiness %d %%") % formation.readiness, HudColors.ICE)
		_info_line(tr("POSTURE_" + String(formation.posture).to_upper()), HudColors.ICE)
	for group in StaffMapForcesModel.groups(formation):
		var words := UnitDrawings.short_name(group["unit"])
		if own:
			words = tr("%s, %d of %d") % [words, group["units"], group["units_max"]]
		_info_line(words, HudColors.SOFT)


func hide_info() -> bool:
	var was_open := _info_id != &""
	_info_id = &""
	for child in _info.get_children():
		_info.remove_child(child)
		child.queue_free()
	_info.reset_size()
	return was_open


## The facts of a formation give way to a window that opens in their place.
func set_facts_shown(shown: bool) -> void:
	_info.visible = shown


## What the place names keep free: the time line, the buttons and the facts at the top left.
func covered_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = [
		Rect2(line.position, line.size),
		Rect2(menu.position, menu.size),
		Rect2(_row.position, _row.size),
	]
	if _info_id != &"":
		rects.append(Rect2(_info.position, _info.get_combined_minimum_size()))
	return rects


func info_id() -> StringName:
	return _info_id


func _info_line(words: String, ink: Color, bold := false, font_size := 11) -> void:
	_info.add_child(HudLabel.new(words, font_size, ink, bold, INFO_WIDTH))


func _on_slot_chosen(slot: HudRibbonSlot) -> void:
	if _pages.has(_tab):
		(_pages[_tab] as StaffMapRibbonPage).slot_chosen(slot)
		return
	if _quiet:
		return
	_chosen = (slot as StaffMapForceSlot).formation_id
	formation_chosen.emit(_chosen)
