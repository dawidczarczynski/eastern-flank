class_name MenuSkirmishPage
extends MenuPage
## Main menu, Skirmish (TASK-345d, docs/design/hud_v4/screens.html): side, place, mission, points
## and enemy beside the map of the place, the own brigade on the ribbon. The choices are in
## SkirmishModel; MainMenu opens the builder and the battle.

signal start_requested(run: SkirmishRun)
signal edit_requested

const WIDTH := 470.0
const LABEL_WIDTH := 86.0
const LABEL_GAP := 12.0
const ROW_GAP := 6.0
const OPTION_GAP := 5.0
const MAP_RIGHT := 40.0
const MAP_GAP := 20.0
## Brigade tabs on the ribbon: this many under each other, this many columns before they scroll.
const TABS_IN_COLUMN := 4
const TAB_COLUMNS := 3
const TAB_WIDTH := 130.0
const WARN_INK := HudColors.RUSSIA_DOT

var model: SkirmishModel
var map := SkirmishMapView.new()
var start := HudButton.new("", HudButton.Kind.MAIN)
var edit := HudButton.new("", HudButton.Kind.PLAIN)
## The brigades of the ribbon, in the order of SkirmishModel.own_choices.
var tabs: Array[HudTab] = []
var _heading: HudLabel
var _sentence := HudLabel.new("", 12, TEXT_INK, false, WIDTH)
var _labels: Dictionary = {}  # translation key -> HudLabel
var _rows: Dictionary = {}  # setting -> HFlowContainer
var _choices: Dictionary = {}  # setting -> {value: HudButton}
var _tab_scroll := ScrollContainer.new()
var _tab_columns := HBoxContainer.new()
var _tab_group := ButtonGroup.new()
var _count := HudLabel.new("", 11, HudColors.SOFT)
var _reason := HudLabel.new("", 11, WARN_INK)


func _init(settings_path := GameSettings.PATH, store_dir := BrigadeStore.DIR) -> void:
	super(10.0)
	model = SkirmishModel.new(settings_path, store_dir)
	add_child(map)
	move_child(map, 0)
	_heading = _title()
	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override(&"separation", roundi(ROW_GAP))
	column.add_child(rows)
	var settings := model.settings
	_add_row(rows, "You", "side", settings.sides, _on_side)
	_add_row(rows, "Place", "place", settings.places.map(_id_of), _on_place)
	_add_row(rows, "Mission", "mission", settings.missions.map(_id_of), _on_mission)
	_add_row(rows, "Points", "limit", settings.limits, _on_limit)
	_add_row(rows, "Enemy", "enemy", [], _on_enemy)
	column.add_child(_sentence)
	_build_ribbon()
	resized.connect(_place_map)
	column.minimum_size_changed.connect(_place_map)
	apply_hud_size()


func apply_hud_size() -> void:
	super()
	for setting: String in _rows:
		var flow: HFlowContainer = _rows[setting]
		var room := HudSize.px(WIDTH - LABEL_WIDTH - LABEL_GAP)
		flow.custom_minimum_size.x = room
		flow.add_theme_constant_override(&"h_separation", roundi(HudSize.px(OPTION_GAP)))
		flow.add_theme_constant_override(&"v_separation", roundi(HudSize.px(OPTION_GAP)))
	_place_map()
	_fit_tabs()


## The button of `value` in the row of `setting`.
func choice(setting: String, value: Variant) -> HudButton:
	return (_choices[setting] as Dictionary).get(value)


## The values offered in the row of `setting`.
func values(setting: String) -> Array:
	return (_choices[setting] as Dictionary).keys()


## The sentence under the choices and the two lines at the right end of the ribbon.
func shown_words() -> PackedStringArray:
	return PackedStringArray([_sentence.text, _count.text, _reason.text])


func first_focus() -> Control:
	return start if not start.disabled else choice("side", model.side)


func opened() -> void:
	refresh()


## The builder was closed: the brigade open there from the file `path` is chosen, else the one of
## before, or the default one when that was deleted.
func return_from_builder(path: String) -> void:
	if not model.choose_saved(path):
		model.check_own()
		model.save()
	refresh()


func refresh_texts() -> void:
	_heading.text = tr("One battle, one brigade")
	for key: String in _labels:
		(_labels[key] as HudLabel).text = tr(key)
	edit.text = tr("Edit brigade")
	start.text = tr("BRIGADE_FIGHT")
	refresh()


## Shows the model: marks, lists, map and ribbon.
func refresh() -> void:
	_show_enemies()
	for faction: StringName in model.settings.sides:
		choice("side", faction).text = tr(FactionRegistry.get_faction(faction).display_name)
	for place in model.settings.places:
		choice("place", place.id).text = tr(place.name_key)
	for mission in model.settings.missions:
		choice("mission", mission.id).text = tr(mission.name_key)
	for points: int in model.settings.limits:
		choice("limit", points).text = str(points)
	_mark("side", model.side)
	_mark("place", model.place)
	_mark("mission", model.mission)
	_mark("limit", model.limit)
	_mark("enemy", model.enemy)
	_sentence.text = tr(model.settings.mission(model.mission).text_key)
	map.show_choice(model.settings, model.side, model.place, model.mission)
	_show_brigade()


func _build_ribbon() -> void:
	_add_ribbon()
	_tab_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_tab_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tab_scroll.follow_focus = true
	_tab_columns.add_theme_constant_override(&"separation", 2)
	_tab_scroll.add_child(_tab_columns)
	ribbon.add_tab(_tab_scroll)
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_theme_constant_override(&"separation", 0)
	for label: HudLabel in [_count, _reason]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		words.add_child(label)
	ribbon.add_to_end(words)
	edit.pressed.connect(func() -> void: edit_requested.emit())
	ribbon.add_to_end(edit)
	start.pressed.connect(_on_start)
	ribbon.add_to_end(start)


func _add_row(
	parent: Control, key: String, setting: String, values_of_row: Array, handler: Callable
) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", roundi(LABEL_GAP))
	parent.add_child(row)
	var label := HudLabel.new("", 12, HudColors.SOFT, false, LABEL_WIDTH)
	row.add_child(label)
	_labels[key] = label
	var options := HFlowContainer.new()
	options.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(options)
	_rows[setting] = options
	_choices[setting] = {}
	for value: Variant in values_of_row:
		_add_option(setting, value, handler)


func _add_option(setting: String, value: Variant, handler: Callable) -> void:
	var made: Dictionary = _choices[setting]
	var group: ButtonGroup = (
		(made.values()[0] as HudButton).button_group if not made.is_empty() else ButtonGroup.new()
	)
	var button := HudButton.new("", HudButton.Kind.PLAIN, true)
	button.button_group = group
	button.pressed.connect(handler.bind(value))
	(_rows[setting] as HFlowContainer).add_child(button)
	made[value] = button


## "Any" and the other side's brigades for the limit; built again only when the list changes.
func _show_enemies() -> void:
	var wanted: Array = [SkirmishModel.ANY]
	var names := {SkirmishModel.ANY: "Any"}
	for ready in model.enemy_choices():
		wanted.append(ready.id)
		names[ready.id] = ready.display_name
	var made: Dictionary = _choices["enemy"]
	if made.keys() != wanted:
		for button: HudButton in made.values():
			button.get_parent().remove_child(button)
			button.queue_free()
		made.clear()
		for id: StringName in wanted:
			_add_option("enemy", id, _on_enemy)
	for id: StringName in wanted:
		choice("enemy", id).text = tr(names[id])


func _show_brigade() -> void:
	var choices := model.own_choices()
	var at := model.own_index()
	_show_tabs(choices, at)
	var brigade: Brigade = choices[at]["brigade"] if at >= 0 else null
	var counts := {}
	if brigade != null:
		for detachment in model.rules.detachments:
			var held := 0
			for slots in brigade.rows:
				held += slots.count(detachment.id)
			if held > 0:
				counts[detachment.id] = held * detachment.units()
	var side := SideDefinition.find_for_faction(model.side)
	show_units(ribbon, counts, side == null or side.id == SideDefinition.IDS[0])
	_count.text = (
		""
		if brigade == null
		else (
			"%s, %s"
			% [
				BrigadeBuilderText.points(brigade.points(model.rules)),
				BrigadeBuilderText.units(brigade.units(model.rules)),
			]
		)
	)
	_reason.text = model.reason()
	_reason.visible = _reason.text != ""
	start.disabled = _reason.text != ""
	start.tooltip_text = _reason.text


func _show_tabs(choices: Array[Dictionary], at: int) -> void:
	for child in _tab_columns.get_children():
		_tab_columns.remove_child(child)
		child.queue_free()
	tabs.clear()
	var column_box: VBoxContainer
	for i in choices.size():
		if i % TABS_IN_COLUMN == 0:
			column_box = VBoxContainer.new()
			column_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			column_box.add_theme_constant_override(&"separation", roundi(HudSize.px(1.0)))
			_tab_columns.add_child(column_box)
		var entry := choices[i]
		# A ready-made brigade's name is a translation key, a saved one's is the player's own.
		var words: String = tr(entry["name"]) if entry["path"] == "" else entry["name"]
		var tab := HudTab.new(words)
		tab.button_group = _tab_group
		tab.set_pressed_no_signal(i == at)
		tab.focus_mode = Control.FOCUS_ALL
		tab.clip_text = true
		tab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tab.tooltip_text = words
		tab.pressed.connect(_on_own.bind(i))
		column_box.add_child(tab)
		tabs.append(tab)
	_fit_tabs()


## Each column as wide as its longest name, at most TAB_WIDTH; the box shows TAB_COLUMNS of them.
func _fit_tabs() -> void:
	var total := 0.0
	var shown := 0
	for column_box: VBoxContainer in _tab_columns.get_children():
		var widest := 0.0
		for tab: HudTab in column_box.get_children():
			var letters := HudPaint.text_width(tab.text, HudTab.FONT_SIZE)
			widest = maxf(widest, letters + HudSize.px(16.0))
		widest = minf(widest, HudSize.px(TAB_WIDTH))
		for tab: HudTab in column_box.get_children():
			tab.custom_minimum_size.x = ceilf(widest)
		if shown < TAB_COLUMNS:
			total += ceilf(widest) + 2.0
			shown += 1
	_tab_scroll.custom_minimum_size = Vector2(
		total, HudSize.px(HudTab.HEIGHT * TABS_IN_COLUMN + TABS_IN_COLUMN)
	)


## Right of the choices, its middle at the height of the column's, as large as there is room for.
func _place_map() -> void:
	if size.x <= 0.0:
		return
	var left := HudSize.px(LEFT + WIDTH + MAP_GAP)
	var right := size.x - HudSize.px(MAP_RIGHT)
	var width := minf(HudSize.px(SkirmishMapView.WIDTH), right - left)
	var room := size.y - HudSize.px(HudRibbon.HEIGHT) - EDGE * 2.0
	width = minf(width, room / map.aspect())
	map.visible = width > 0.0
	var height := width * map.aspect()
	var top := clampf(size.y * 0.5 - height * ABOVE_MIDDLE, EDGE, maxf(EDGE, room - height))
	map.size = Vector2(width, height).round()
	map.position = Vector2(right - width, top).round()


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


func _on_enemy(id: StringName) -> void:
	model.choose_enemy(id)
	refresh()


func _on_own(index: int) -> void:
	model.choose_own(index)
	refresh()
	if index < tabs.size() and tabs[index].is_inside_tree():
		tabs[index].grab_focus()


## The game seed of a new battle: the view's own draw, no battle's RNG.
func _on_start() -> void:
	map.finish()  # its worker reads the same terrain layer as the battle's set-up
	var run := model.build_run(randi())
	if run != null:
		start_requested.emit(run)
