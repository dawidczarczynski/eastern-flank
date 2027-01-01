class_name MenuSkirmishPage
extends MenuPage
## Main menu, Skirmish (TASK-345d, TASK-356, docs/design/hud_v4/skirmish-setup.html): the list of
## places on the left; on the right the chosen place's map, the settings, both brigades and
## "Fight". "Change" puts SkirmishBrigadePicker in the place of both. The choices are in
## SkirmishModel; MainMenu opens the builder and the battle.

signal start_requested(run: SkirmishRun)
signal edit_requested(entry: Dictionary, for_enemy: bool)

const FRAME_LEFT := 280.0
const FRAME_RIGHT := 40.0
const FRAME_EDGE := 30.0
## The page grows with the window up to this.
const LARGEST := Vector2(1320, 860)
const GAP := 12.0
const PAD := Vector2(16, 16)
const PLACES_SHARE := 0.3
const PLACES_WIDEST := 330.0
const LABEL_WIDTH := 84.0
const OPTION_GAP := 6.0
## The map fills its box; at most this much of its height is cut off for that.
const MAP_SHOWN := 0.66
const START_WIDTH := 280.0

var model: SkirmishModel
var map := SkirmishMapView.new()
var start := HudButton.new("", HudButton.Kind.MAIN)
var own_card := SkirmishBrigadeCard.new(false)
var enemy_card := SkirmishBrigadeCard.new(true)
var picker: SkirmishBrigadePicker
var _frame := Control.new()
var _sections := Control.new()
var _places := HudPanel.new()
var _battle := HudPanel.new()
var _places_title := HudLabel.plain("", TITLE_SIZE, TITLE_INK, true)
var _place_title := HudLabel.plain("", TITLE_SIZE, TITLE_INK, true)
var _map_box := Control.new()
var _map_line := ReferenceRect.new()
var _cards := GridContainer.new()
var _sentence := HudLabel.plain("", 13, TEXT_INK)
var _labels: Dictionary = {}  # translation key -> HudLabel
var _rows: Dictionary = {}  # setting -> HFlowContainer
var _choices: Dictionary = {}  # setting -> {value: BaseButton}
var _boxes: Array[BoxContainer] = []


func _init(settings_path := GameSettings.PATH, store_dir := BrigadeStore.DIR) -> void:
	super(10.0)
	model = SkirmishModel.new(settings_path, store_dir)
	for part: Control in [_frame, _sections]:
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)
	_frame.add_child(_sections)
	_build_places()
	_build_battle()
	picker = SkirmishBrigadePicker.new(model)
	picker.taken.connect(_on_taken)
	picker.closed.connect(close_picker)
	picker.edit_requested.connect(
		func(entry: Dictionary, enemy: bool) -> void: edit_requested.emit(entry, enemy)
	)
	_frame.add_child(picker)
	resized.connect(_place_frame)
	_map_box.resized.connect(_fit_map)
	for panel: HudPanel in [_places, _battle]:
		panel.minimum_size_changed.connect(_place_frame)
	apply_hud_size()


func apply_hud_size() -> void:
	super()
	if picker == null:
		return
	for box in _boxes:
		box.add_theme_constant_override(&"separation", roundi(HudSize.px(GAP)))
	for flow: HFlowContainer in _rows.values():
		flow.add_theme_constant_override(&"h_separation", roundi(HudSize.px(OPTION_GAP)))
		flow.add_theme_constant_override(&"v_separation", roundi(HudSize.px(OPTION_GAP)))
	_cards.add_theme_constant_override(&"h_separation", roundi(HudSize.px(GAP)))
	_cards.add_theme_constant_override(&"v_separation", roundi(HudSize.px(GAP)))
	_place_frame()


## The button of `value` in the row of `setting` ("place": its SkirmishPlaceCard).
func choice(setting: String, value: Variant) -> BaseButton:
	return (_choices[setting] as Dictionary).get(value)


## The values offered for `setting`.
func values(setting: String) -> Array:
	return (_choices[setting] as Dictionary).keys()


## The sentence beside "Fight": what to do in the mission, or why the battle can not start.
func sentence() -> String:
	return _sentence.text


func first_focus() -> Control:
	if picker.visible:
		return picker.focus_first()
	return start if not start.disabled else own_card.change


func opened() -> void:
	picker.hide()
	_sections.show()
	refresh()


func open_picker(for_enemy: bool) -> void:
	_sections.hide()
	picker.open(for_enemy)
	if is_inside_tree():
		picker.focus_first().grab_focus()


func close_picker() -> void:
	picker.hide()
	_sections.show()
	refresh()
	if is_inside_tree():
		(enemy_card if picker.for_enemy else own_card).change.grab_focus()


## The builder was closed: the brigade open there from the file `path` is chosen, else the one of
## before, or the default one when that was deleted. `for_enemy` = it was built for the enemy.
func return_from_builder(path: String, for_enemy := false) -> void:
	var chosen := model.choose_saved(path, for_enemy)
	model.check_own()
	model.check_enemy()
	model.save()
	if chosen:
		picker.hide()
		_sections.show()
	elif picker.visible:
		picker.refresh()
	refresh()


## Waits for the workers that read the maps: the battle's set-up reads the same terrain layer, and
## a picture wants them drawn.
func finish_maps() -> void:
	map.finish()
	for card: SkirmishPlaceCard in (_choices["place"] as Dictionary).values():
		card.map.finish()


func refresh_texts() -> void:
	_places_title.text = tr("Place")
	for key: String in _labels:
		(_labels[key] as HudLabel).text = tr(key)
	for card: SkirmishPlaceCard in (_choices["place"] as Dictionary).values():
		card.refresh_texts()
	start.text = tr("BRIGADE_FIGHT")
	if picker.visible:
		picker.refresh()
	refresh()


## Shows the model: marks, map, brigades and whether the battle can start.
func refresh() -> void:
	var settings := model.settings
	for faction: StringName in settings.sides:
		choice("side", faction).set("text", _faction_name(faction))
	for mission in settings.missions:
		choice("mission", mission.id).set("text", tr(mission.name_key))
	for points: int in settings.limits:
		choice("limit", points).set("text", str(points))
	_mark("side", model.side)
	_mark("place", model.place)
	_mark("mission", model.mission)
	_mark("limit", model.limit)
	_place_title.text = tr(settings.place(model.place).name_key)
	map.show_choice(settings, model.side, model.place, model.mission)
	for card: SkirmishPlaceCard in (_choices["place"] as Dictionary).values():
		card.show_chosen()
		card.map.show_choice(settings, model.side, card.place.id, model.mission)
	_show_card(own_card, model.side, model.own_entry(), model.reason())
	_show_card(enemy_card, settings.enemy_of(model.side), model.enemy_entry(), model.enemy_reason())
	_show_start()


func _show_start() -> void:
	var reason := model.reason()
	if reason == "" and model.enemy_reason() != "":
		reason = tr("SKIRMISH_ENEMY_REASON %s") % model.enemy_reason()
	start.disabled = reason != ""
	start.tooltip_text = reason
	_sentence.set_ink(HudColors.RUSSIA_DOT if reason != "" else TEXT_INK)
	_sentence.text = tr(model.settings.mission(model.mission).text_key)
	if reason != "":
		_sentence.text = "%s\n%s" % [reason, tr("SKIRMISH_OTHER_BRIGADE")]


func _show_card(
	card: SkirmishBrigadeCard, faction: StringName, entry: Dictionary, reason: String
) -> void:
	var whose := "%s, %s" % [tr("Enemy") if card.of_enemy else tr("You"), _faction_name(faction)]
	var side := SideDefinition.find_for_faction(faction)
	var nato := side == null or side.id == SideDefinition.IDS[0]
	if entry.is_empty():
		var facts := tr("SKIRMISH_ANY_TEXT") if card.of_enemy else ""
		var title := tr("SKIRMISH_ANY_BRIGADE") if card.of_enemy else ""
		card.show_brigade(whose, title, facts, false, {}, nato)
		return
	var brigade: Brigade = entry["brigade"]
	var words := (
		"%s, %s"
		% [
			BrigadeBuilderText.points(brigade.points(model.rules)),
			BrigadeBuilderText.units(brigade.units(model.rules)),
		]
	)
	var counts := SkirmishBrigadeList.counts(brigade, model.rules)
	card.show_brigade(whose, SkirmishBrigadeList.name_of(entry), words, reason != "", counts, nato)


func _faction_name(faction: StringName) -> String:
	return tr(FactionRegistry.get_faction(faction).display_name)


func _build_places() -> void:
	var box := _section(_places)
	box.add_child(_places_title)
	var scroll := _scroll()
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override(&"separation", 6)
	scroll.add_child(list)
	_choices["place"] = {}
	var group := ButtonGroup.new()
	for place in model.settings.places:
		var card := SkirmishPlaceCard.new(place)
		card.button_group = group
		card.pressed.connect(_on_place.bind(place.id))
		list.add_child(card)
		_choices["place"][place.id] = card


func _build_battle() -> void:
	var box := _section(_battle)
	box.add_child(_place_title)
	var scroll := _scroll()
	box.add_child(scroll)
	var inner := _column(scroll)
	_map_box.clip_contents = true
	_map_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_box.add_child(map)
	_map_line.editor_only = false
	_map_line.border_color = HudColors.LINE
	_map_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map_box.add_child(_map_line)
	inner.add_child(_map_box)
	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override(&"separation", 8)
	inner.add_child(rows)
	var settings := model.settings
	_add_row(rows, "You", "side", settings.sides, _on_side)
	_add_row(rows, "Mission", "mission", settings.missions.map(_id_of), _on_mission)
	_add_row(rows, "Points", "limit", settings.limits, _on_limit)
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(_cards)
	for card: SkirmishBrigadeCard in [own_card, enemy_card]:
		card.change.pressed.connect(open_picker.bind(card.of_enemy))
		_cards.add_child(card)
	var foot := HBoxContainer.new()
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boxes.append(foot)
	box.add_child(foot)
	_sentence.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sentence.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sentence.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(_sentence)
	start.large = true
	start.pressed.connect(_on_start)
	foot.add_child(start)


func _section(panel: HudPanel) -> VBoxContainer:
	panel.lay_out(0.0, PAD)
	_sections.add_child(panel)
	return _column(panel)


func _column(parent: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	_boxes.append(box)
	return box


func _scroll() -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	return scroll


func _add_row(
	parent: Control, key: String, setting: String, values_of_row: Array, handler: Callable
) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 0)
	parent.add_child(row)
	var label := HudLabel.plain("", 13, HudColors.SOFT, false, LABEL_WIDTH)
	row.add_child(label)
	_labels[key] = label
	var options := HFlowContainer.new()
	options.mouse_filter = Control.MOUSE_FILTER_IGNORE
	options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(options)
	_rows[setting] = options
	_choices[setting] = {}
	var group := ButtonGroup.new()
	for value: Variant in values_of_row:
		var button := HudButton.new("", HudButton.Kind.PLAIN, true)
		button.choice = true
		button.button_group = group
		button.pressed.connect(handler.bind(value))
		options.add_child(button)
		_choices[setting][value] = button


## Right of the menu, in the middle of the height; narrow windows put the brigades under each other.
func _place_frame() -> void:
	if size.x <= 0.0:
		return
	var left := HudSize.px(FRAME_LEFT)
	var most := LARGEST * HudSize.factor()
	var wide := clampf(size.x - left - HudSize.px(FRAME_RIGHT), 1.0, most.x)
	var high := clampf(size.y - HudSize.px(FRAME_EDGE) * 2.0, 1.0, most.y)
	_frame.position = Vector2(left, (size.y - high) * 0.5).round()
	_frame.size = Vector2(wide, high).round()
	_sections.size = _frame.size
	picker.size = _frame.size
	var gap := HudSize.px(GAP)
	var places := roundf(minf(wide * PLACES_SHARE, HudSize.px(PLACES_WIDEST)))
	var battle := _frame.size.x - places - gap
	var room := battle - HudSize.px(PAD.x) * 2.0
	_cards.columns = 2 if room >= HudSize.px(SkirmishBrigadeCard.NARROWEST) * 2.0 + gap else 1
	_map_box.custom_minimum_size.y = roundf(room * map.aspect() * MAP_SHOWN)
	start.custom_minimum_size.x = minf(HudSize.px(START_WIDTH), room * 0.45)
	_places.position = Vector2.ZERO
	_places.size = Vector2(places, _frame.size.y)
	_battle.position = Vector2(places + gap, 0.0)
	_battle.size = Vector2(battle, _frame.size.y)


## Fills the map's box, cutting off the top and bottom edges of the land where it is low.
func _fit_map() -> void:
	var room := _map_box.size
	var width := minf(room.x, room.y / MAP_SHOWN / map.aspect())
	map.size = Vector2(width, width * map.aspect()).round()
	map.position = ((room - map.size) * 0.5).round()
	map.cut_top = maxf(0.0, -map.position.y)


func _mark(setting: String, value: Variant) -> void:
	for other: Variant in _choices[setting]:
		choice(setting, other).set_pressed_no_signal(other == value)


static func _id_of(entry: Resource) -> StringName:
	return entry.get("id")


func _on_side(faction: StringName) -> void:
	model.choose_side(faction)
	refresh()


func _on_place(id: StringName) -> void:
	model.choose_place(id)
	refresh()


func _on_mission(id: StringName) -> void:
	model.choose_mission(id)
	refresh()


func _on_limit(points: int) -> void:
	model.choose_limit(points)
	refresh()


func _on_taken(entry: Dictionary, for_enemy: bool) -> void:
	model.choose_entry(entry, for_enemy)
	close_picker()


## The game seed of a new battle: the view's own draw, no battle's RNG.
func _on_start() -> void:
	finish_maps()
	var run := model.build_run(randi())
	if run != null:
		start_requested.emit(run)
