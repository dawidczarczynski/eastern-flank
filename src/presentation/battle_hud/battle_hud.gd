# gdlint: disable=max-public-methods
class_name BattleHud
extends Control
## The battle's HUD in the v4 look (TASK-346d, ADR 0057, docs/design/hud_v4/hud_and_map.html): the
## time line at the top, plain buttons at the top left, the ribbon with the player's units and End
## turn, one line of facts over it, the minimap, and in the enemy's turn red edges and what happened
## in words. Shows what the pure models in this folder say and only reports clicks. The orders on
## the map are BattleOrdersController's; deployment, pause and the result keep their earlier look
## (TASK-346f).

signal end_turn_pressed
signal report_pressed
signal menu_pressed
## The mission line was clicked: the owner shows the briefing again.
signal mission_pressed
## One of the plain buttons at the top left (ids: ACTION_*).
signal action_pressed(id: StringName)
## An own unit was clicked in the ribbon or any unit on the minimap.
signal unit_chosen(id: int)

const ACTION_RESET_VIEW := &"reset_view"
const ACTION_SAVE := &"save"
const ACTION_FIRE_SUPPORT := &"fire_support"
const ACTION_OBJECTIVES := &"objectives"
## Deployment phase only: every own unit back to its automatic place.
const ACTION_RESET_PLACES := &"reset_places"
## id -> [text, key, tooltip]
const BUTTONS := {
	ACTION_FIRE_SUPPORT: ["Fire support", "F", "TIP_FIRE_SUPPORT"],
	ACTION_RESET_PLACES: ["Reset places", "", "TIP_RESET_PLACES"],
	ACTION_OBJECTIVES: ["Goals", "O", "TIP_MISSION"],
	ACTION_RESET_VIEW: ["Start view", "HOME", "TIP_RESET_VIEW"],
	ACTION_SAVE: ["Save", "F5", "TIP_SAVE_MATCH"],
}

const EDGE := Vector2(14, 12)
const ROW_GAP := 6.0
const NOTICES_TOP := 70.0
const FACTS_ABOVE := 24.0  # over the ribbon
const LOG_LEFT := 16.0
const LOG_BOTTOM := 22.0  # while the ribbon is away
const LOG_ROW := 20.0
const SHADE_SHARE := 0.13  # of the screen's height
const SHADE := Color(4 / 255.0, 24 / 255.0, 44 / 255.0, 0.62)
const ENEMY_TONE := Color(120 / 255.0, 24 / 255.0, 18 / 255.0, 0.34)
const TONE_START := 0.55
const SLIDE_SECONDS := 0.25
## The Report to staff button sits this far below the screen centre (under the result banner).
const REPORT_BUTTON_OFFSET := 120

var line := HudTimeLine.new()
var menu := HudButton.new()
var ribbon := BattleRibbon.new()
var _knowledge := BattleKnowledge.new()
var _state: GameState
var _names: BattleNames
var _log: BattleTurnLog
var _selected := -1
var _fire_support_start := 0
var _row := HBoxContainer.new()
var _buttons := {}  # StringName -> HudButton
var _tone := TextureRect.new()
var _facts := HudMapText.new("", 12, HudColors.ICE)
var _log_box := VBoxContainer.new()
var _log_lines: Array[Dictionary] = []
var _notices := VBoxContainer.new()
var _mission := HudLabel.new("", 12, HudColors.WARN_TEXT)
var _notes := BattleTurnNotes.new()
var _notice := HudMoveNotice.new()
var _minimap := BattleMinimap.new()
var _banner: TurnBanner
var _toast := Toast.new(true)
## What the waiting order needs, one line under the time line.
var _prompt := HudMapText.new("", 13, HudColors.ICE, true)
var _order_words := ""  # about the order the cursor points at; stands instead of the facts
var _fact_words := ""
var _report_button: Button
var _result_shown := false
var _shown_turn := Vector2i(-1, -1)  # turn and player on the time line
var _enemy_moves := false
var _slide: Tween
## True in a campaign battle: the result banner reads as a report and offers Report to staff.
var _report_mode := false
## DeploymentModel.hud_view() while the deployment phase runs, {} otherwise.
var _deployment: Dictionary = {}


func setup(human_player: int, knowledge: BattleKnowledge = null) -> void:
	_knowledge = knowledge if knowledge != null else BattleKnowledge.new(human_player)
	name = "BattleHud"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Text is composed in code from already translated parts.
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_build_shades()
	add_child(_notes)
	add_child(line)
	menu.focus_mode = Control.FOCUS_NONE
	menu.pressed.connect(func() -> void: menu_pressed.emit())
	add_child(menu)
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_row)
	for id: StringName in BUTTONS:
		var button := HudButton.new("", HudButton.Kind.PLAIN, id == ACTION_FIRE_SUPPORT)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: action_pressed.emit(id))
		_row.add_child(button)
		_buttons[id] = button
	button(ACTION_FIRE_SUPPORT).hide()  # shown once the side has missions
	button(ACTION_RESET_PLACES).hide()  # only while the units are placed
	button(ACTION_OBJECTIVES).hide()  # only a campaign battle has a briefing
	add_child(_facts)
	add_child(_minimap)
	ribbon.unit_chosen.connect(func(id: int) -> void: unit_chosen.emit(id))
	ribbon.end_turn_pressed.connect(func() -> void: end_turn_pressed.emit())
	add_child(ribbon)
	_log_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_log_box)
	add_child(_notice)
	_notice.visibility_changed.connect(_place_notices)
	_build_notices()
	_minimap.unit_chosen.connect(func(id: int) -> void: unit_chosen.emit(id))
	HudSize.track(self)
	resized.connect(apply_hud_size)
	refresh_texts()


func apply_hud_size() -> void:
	var k := HudSize.factor()
	line.size = HudTimeLine.BOX * k
	line.position = Vector2(roundf((size.x - line.size.x) * 0.5), 0.0)
	menu.position = EDGE * k
	menu.reset_size()
	_row.position = Vector2(EDGE.x, EDGE.y + HudButton.HEIGHT + ROW_GAP) * k
	_row.add_theme_constant_override(&"separation", roundi(ROW_GAP * k))
	_row.reset_size()
	_facts.position = Vector2(EDGE.x * k, size.y - (HudRibbon.HEIGHT + FACTS_ABOVE) * k)
	_place_notices()
	_notices.add_theme_constant_override(&"separation", roundi(6.0 * k))
	_place_log()


## Under the time line, and under the words about whose turn it is while they are shown.
func _place_notices() -> void:
	_notices.offset_top = maxf(HudSize.px(NOTICES_TOP), _notice.bottom() + HudSize.px(6.0))


## Sets the fixed words in the current language; the next refresh() does the rest.
func refresh_texts() -> void:
	menu.text = tr("Menu")
	for id: StringName in BUTTONS:
		var words: Array = BUTTONS[id]
		button(id).text = tr(words[0])
		var tip := tr(words[2])
		button(id).tooltip_text = (
			tip if words[1] == "" else "%s\n%s" % [tip, tr("Key %s") % words[1]]
		)
	_mission.tooltip_text = tr("TIP_MISSION")
	ribbon.end_turn.text = tr("End turn")
	ribbon.refresh_texts()
	apply_hud_size()


# --- the state ----------------------------------------------------------------------------------


## Full refresh from the current simulation state (the view has caught up with it).
func refresh(state: GameState) -> void:
	_use(state)
	_show_turn(state.turn, state.current_player, true)
	_show_ribbon()
	_refresh_fire_support(state)
	var result := HudModel.result_banner(state, _knowledge.viewer)
	if result != "":
		_show_result(result, state)
	else:
		_hide_result()


## The unit the player has selected (-1 = none). While events play only the mark changes: the state
## is ahead of the picture then.
func select(id: int, playing := false) -> void:
	_selected = id
	if _state == null:
		return
	if not playing:
		_show_ribbon()
	elif id < 0:
		ribbon.release()


func _use(state: GameState) -> void:
	if state == _state:
		return
	_state = state
	_names = BattleNames.new(state, _knowledge.viewer)
	_log = BattleTurnLog.new(state, _knowledge, _names)


func _show_ribbon() -> void:
	if not _deployment.is_empty():
		_selected = _deployment["picked_id"]
	var model := BattleRibbonModel.build(_state, _knowledge, _names, _selected)
	model["deploying"] = not _deployment.is_empty()
	if model["deploying"]:  # nobody has moved yet
		for slot: Dictionary in model["slots"]:
			slot["spent"] = false
	ribbon.show_model(model)


func _show_turn(turn: int, player: int, caught_up := false) -> void:
	_shown_turn = Vector2i(turn, player)
	var model := BattleTimeLineModel.build(
		_state, _knowledge.viewer, turn, player, not _deployment.is_empty()
	)
	line.title = model["title"]
	line.steps = model["steps"]
	line.current = model["current"]
	line.events = model["events"]
	if caught_up or not model["enemy_turn"]:  # the state already knows how the enemy's turn ends
		line.goals = model["goals"]
	line.left_text = model["left_text"]
	line.right_text = model["right_text"]
	line.enemy_turn = model["enemy_turn"]
	line.refresh()
	_set_enemy_moves(model["enemy_turn"] and not _state.is_over())


## Missions the human side started the battle with (Conditions.fire_support): 0 hides the button.
func set_fire_support_start(missions: int) -> void:
	_fire_support_start = missions
	button(ACTION_FIRE_SUPPORT).visible = FireSupportModel.shown(missions)


func _refresh_fire_support(state: GameState) -> void:
	if not FireSupportModel.shown(_fire_support_start):
		return
	var fire := button(ACTION_FIRE_SUPPORT)
	var problem := FireSupportModel.problem(state, _knowledge.viewer)
	fire.text = (
		"%s %s" % [tr("Fire support"), FireSupportModel.counter_text(state, _knowledge.viewer)]
	)
	fire.disabled = problem != ""
	fire.tooltip_text = (
		"%s\n%s" % [tr("TIP_FIRE_SUPPORT"), tr("Key %s") % "F" if problem == "" else tr(problem)]
	)
	if problem != "":
		set_fire_support_active(false)


## Lights the button while a target is chosen.
func set_fire_support_active(on: bool) -> void:
	button(ACTION_FIRE_SUPPORT).set_pressed_no_signal(on)


func button(id: StringName) -> HudButton:
	return _buttons[id]


## Every button that is not in the menu or a window (the controller hooks the click sound).
func buttons() -> Array[BaseButton]:
	var all: Array[BaseButton] = [menu, ribbon.end_turn]
	for id: StringName in _buttons:
		all.append(_buttons[id])
	return all


func set_end_enabled(enabled: bool) -> void:
	ribbon.end_turn.disabled = not enabled


## One line over the ribbon about what is under the cursor: a unit, else the ground
## (TerrainPanelModel.build), else nothing.
func show_facts(unit: Unit, ground: Dictionary) -> void:
	_fact_words = ""
	if unit != null and _state != null:
		_fact_words = BattleFactsText.unit(_state, _knowledge, _names, unit)
	elif not ground.is_empty():
		_fact_words = BattleFactsText.ground(ground)
	_write_facts()


## What the order pointed at does (translated), in place of the facts; "" = the facts again.
func show_order_facts(words: String) -> void:
	_order_words = words
	_write_facts()


func _write_facts() -> void:
	var words := _order_words if _order_words != "" else _fact_words
	if words != _facts.text:
		_facts.text = words


func facts_text() -> String:
	return _facts.text


# --- the turns ----------------------------------------------------------------------------------


## An event of the simulation is being played back: the turn's owner, the log and the notes on the
## map. `place` = (unit id) -> world point (Vector3) of what is on the screen or null; `ground` =
## (Vector2 metres) -> Vector3.
func play_event(event: Dictionary, place: Callable, ground: Callable) -> void:
	if _state == null:
		return
	if event["type"] == &"turn_started":
		_on_turn_started(event["turn"], event["player"])
		return
	if not _enemy_moves:
		if event["type"] == &"unit_moved" or event["type"] == &"unit_attacked":
			_set_log([])  # the player acts: the enemy's turn has been read
		return
	var told := _log.add(event)
	if told.is_empty():
		return
	_set_log(_log.lines())
	var to: Variant = ground.call(told["at"]) if told["at"] != null else place.call(told["to"])
	_notes.add(told, place.call(told["from"]) if told["to"] >= 0 else null, to)


func _on_turn_started(turn: int, player: int) -> void:
	var was_enemy := _enemy_moves
	if _shown_turn != Vector2i(turn, player) and not _result_shown:
		var own := player == _knowledge.viewer
		var words := (
			tr("Your turn") if own else tr("%s moves") % tr(UiPalette.faction_name(_state, player))
		)
		_notice.show_move(words, HudColors.side(BattleKnowledge.is_nato(_state, player)), false)
	_show_turn(turn, player)
	if _enemy_moves and not was_enemy:
		_log.clear()
		_set_log([])
	elif was_enemy and not _enemy_moves:
		_set_log(_log.summary())


## The other side moves: red edges, no ribbon and no minimap.
func _set_enemy_moves(on: bool) -> void:
	if on == _enemy_moves:
		return
	_enemy_moves = on
	_tone.visible = on
	_minimap.visible = not on
	_facts.visible = not on
	_row.visible = not on
	_place_log()
	if _slide != null:
		_slide.kill()
	var away := HudSize.px(HudRibbon.HEIGHT)
	if not is_inside_tree():
		ribbon.visible = not on
		return
	ribbon.show()
	_slide = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slide.tween_method(
		_slide_ribbon.bind(away), 0.0 if on else 1.0, 1.0 if on else 0.0, SLIDE_SECONDS
	)
	if on:
		_slide.tween_callback(ribbon.hide)


func _slide_ribbon(share: float, away: float) -> void:
	ribbon.offset_top = -away + away * share
	ribbon.offset_bottom = away * share


## The ribbon is where it goes at once (the screenshot tool stops the scene's time).
func finish_slide() -> void:
	if _slide != null and _slide.is_valid():
		_slide.custom_step(SLIDE_SECONDS * 2.0)


func is_enemy_moving() -> bool:
	return _enemy_moves


## The lines at the bottom left, as they are read.
func log_words() -> PackedStringArray:
	var out := PackedStringArray()
	for told in _log_lines:
		out.append(("%s %s" % [told["name"], told["words"]]).strip_edges())
	return out


func notes() -> BattleTurnNotes:
	return _notes


func _set_log(lines: Array[Dictionary]) -> void:
	_log_lines = lines
	for child in _log_box.get_children():
		_log_box.remove_child(child)
		child.queue_free()
	for told in lines:
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override(&"separation", roundi(HudSize.px(4.0)))
		if told["name"] != "":
			var ink := HudColors.side(told["nato"])
			row.add_child(HudMapText.new(told["name"], 12, ink, true))
		row.add_child(HudMapText.new(told["words"], 12, HudColors.ICE))
		_log_box.add_child(row)
	_place_log()


## In the corner while the enemy moves, over the line of facts afterwards.
func _place_log() -> void:
	var k := HudSize.factor()
	var bottom := LOG_BOTTOM if _enemy_moves else HudRibbon.HEIGHT + FACTS_ABOVE + 4.0
	_log_box.add_theme_constant_override(&"separation", 0)
	_log_box.reset_size()
	var height := maxf(_log_box.get_combined_minimum_size().y, 0.0)
	_log_box.position = Vector2(
		(LOG_LEFT if _enemy_moves else EDGE.x) * k, size.y - bottom * k - height
	)


# --- deployment ---------------------------------------------------------------------------------


## The deployment phase: `view` = DeploymentModel.hud_view(), {} = the phase is over (the caller
## refreshes afterwards). `state` when the HUD has not been refreshed yet.
func set_deployment(view: Dictionary, state: GameState = null) -> void:
	if state != null:
		_use(state)
	var was_on := not _deployment.is_empty()
	_deployment = view
	var on := not view.is_empty()
	if on != was_on:
		button(ACTION_RESET_PLACES).visible = on
		button(ACTION_RESET_VIEW).visible = not on
		if FireSupportModel.shown(_fire_support_start):
			button(ACTION_FIRE_SUPPORT).visible = not on
		ribbon.end_turn.text = tr("Start battle") if on else tr("End turn")
		_row.reset_size()
		if not on:
			_selected = -1
	if _state != null and on:
		_show_turn(view["turn"], _knowledge.viewer)
		_show_ribbon()


# --- the campaign and the result ----------------------------------------------------------------


## Campaign battle (TASK-094c): `mission` is the one-line reminder under the time line; the end
## screen becomes the commander's report.
func set_campaign(mission: String, battle_name := "") -> void:
	_report_mode = true
	if _report_button == null:
		_build_report_button()
	_mission.text = "%s: %s" % [battle_name, mission] if battle_name != "" else mission
	_mission.visible = mission != ""
	button(ACTION_OBJECTIVES).visible = true


func _on_mission_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		mission_pressed.emit()


func mission_line() -> String:
	return _mission.text if _mission.visible else ""


## The Report to staff button (shown on the end screen of a campaign battle); null outside one.
func report_button() -> Button:
	return _report_button


func _show_result(result: String, state: GameState) -> void:
	_result_shown = true
	var turn := HudModel.turn_text(state.turn, HudModel.turn_limit_of(state))
	var caption := "%s %s" % [tr("TURN"), turn]
	if _report_mode:
		caption = "%s // %s" % [tr("BATTLE_REPORT"), caption]
		_report_button.visible = true
	# A draw has no winner: faction_color(-1) is the neutral colour.
	var color := UiPalette.faction_color(state, state.winner)
	var reason := tr(HudModel.result_reason(state, _knowledge.viewer)).to_upper()
	var fire := FireSupportModel.report_text(state, _knowledge.viewer, _fire_support_start)
	if fire != "":
		reason = fire.to_upper() if reason == "" else "%s · %s" % [reason, fire.to_upper()]
	_banner.show_held(caption.to_upper(), tr(result).to_upper(), color, reason)


func _hide_result() -> void:
	if _result_shown:
		_result_shown = false
		_banner.release()
		if _report_button != null:
			_report_button.visible = false


# --- notices ------------------------------------------------------------------------------------


## A message under the time line. `message` is a translation key (or plain text).
func show_toast(message: String) -> void:
	_toast.show_message(tr(message), HudColors.WARN_TEXT)


## The line about the waiting order under the time line (translated); "" = none.
func show_prompt(words: String) -> void:
	_prompt.visible = words != ""
	if words != _prompt.text:
		_prompt.text = words


func prompt() -> String:
	return _prompt.text if _prompt.visible else ""


## The part of the screen the orders may use: under the time line, over the line of facts.
func free_area() -> Rect2:
	var k := HudSize.factor()
	var top := line.position.y + line.size.y
	var edge := EDGE.x * k
	var bottom := size.y - (HudRibbon.HEIGHT + FACTS_ABOVE) * k
	return Rect2(edge, top, size.x - edge * 2.0, bottom - top)


## The parts of the HUD inside `free_area`.
func covered() -> Array[Rect2]:
	var boxes: Array[Rect2] = []
	for part: Control in [menu, _row, _minimap, _mission, _prompt, _toast, _log_box]:
		if part.is_visible_in_tree() and part.size.x > 0.0 and part.size.y > 0.0:
			boxes.append(part.get_global_rect())
	boxes.append_array(_notes.boxes())
	return boxes


func minimap() -> BattleMinimap:
	return _minimap


# --- building -----------------------------------------------------------------------------------


## The dark top edge behind the time line and the red edges of the enemy's turn.
func _build_shades() -> void:
	var shade := TextureRect.new()
	shade.name = "TopShade"
	shade.texture = _gradient(SHADE, Color(SHADE, 0.0), Vector2.ZERO, Vector2(0, 1))
	_tone.name = "EnemyTone"
	var red := _gradient(Color(ENEMY_TONE, 0.0), ENEMY_TONE, Vector2(0.5, 0.5), Vector2(1.0, 1.0))
	red.fill = GradientTexture2D.FILL_RADIAL
	red.gradient.set_offset(0, TONE_START)
	red.width = 128
	red.height = 128
	_tone.texture = red
	_tone.hide()
	for rect: TextureRect in [shade, _tone]:
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(rect)
	shade.anchor_bottom = SHADE_SHARE


static func _gradient(from: Color, to: Color, start: Vector2, end: Vector2) -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, from)
	gradient.set_color(1, to)
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = start
	texture.fill_to = end
	texture.width = 4
	return texture


func _build_notices() -> void:
	_notices.name = "Notices"
	_notices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notices.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_notices.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_notices)
	_mission.name = "MissionLine"
	_mission.mouse_filter = Control.MOUSE_FILTER_STOP
	_mission.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_mission.gui_input.connect(_on_mission_input)
	_mission.hide()
	_prompt.hide()
	for part: Control in [_mission, _prompt, _toast]:
		part.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_notices.add_child(part)
	_banner = TurnBanner.new()
	add_child(_banner)


func _build_report_button() -> void:
	_report_button = MenuStyle.button(tr("REPORT_TO_STAFF") + "  [↵]")
	_report_button.name = "ReportToStaff"
	_report_button.focus_mode = Control.FOCUS_NONE
	_report_button.set_anchors_preset(Control.PRESET_CENTER)
	_report_button.offset_top = REPORT_BUTTON_OFFSET
	_report_button.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_report_button.custom_minimum_size.x = 260
	_report_button.pressed.connect(func() -> void: report_pressed.emit())
	_report_button.visible = false
	add_child(_report_button)
