class_name HudPartsPage
extends Control
## Devtools page (main menu -> Devtools -> HUD V4 PARTS, not translated): every shared part of the
## HUD v4 look in every state, over the battle picture of the mock-up
## (docs/design/hud_v4/hud_and_map.html), with the HUD size switch. Esc goes back to the menu.

const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
## The mock-up's pictures; docs/ is not imported, so they are read as plain files and missing in an
## exported game. TASK-346b replaces the drawings with the game's own.
const PICTURES := "res://docs/design/hud_v4/assets/"
const CELL := 150.0
## [name, drawing, length and height in metres, strength, of, state]
const UNITS: Array[Array] = [
	["Abrams 1", "s_abr", Vector2(9.97, 2.66), 3, 4, "selected"],
	["Abrams 2", "s_abr", Vector2(9.97, 2.66), 4, 4, ""],
	["Rosomak 1", "s_ros", Vector2(7.89, 3.02), 4, 4, "spent"],
	["Rosomak 2", "s_ros", Vector2(7.89, 3.02), 3, 4, "hover"],
	["K9 Thunder", "s_k9", Vector2(12.12, 4.64), 3, 3, "focus"],
	["Homar-K", "s_hom", Vector2(11.17, 5.93), 3, 3, "disabled"],
]

## Where the size is stored (a test points it at a temp file).
var settings_path := GameSettings.PATH
var ribbon: HudRibbon
var size_buttons: Array[HudButton] = []
var _rows: VBoxContainer


func _ready() -> void:
	GameSettings.apply_saved(settings_path)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var back := TextureRect.new()
	back.texture = _picture("battle.jpg")
	back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_rows = VBoxContainer.new()
	_rows.position = Vector2(24, 24)
	_rows.add_theme_constant_override(&"separation", 14)
	add_child(_rows)
	_build_size_row()
	_build_buttons()
	_build_text_and_bars()
	_build_symbols()
	_build_time_lines()
	_build_ribbon()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_tree().change_scene_to_file(MENU_SCENE)


## Chooses and stores the HUD size.
func choose_size(percent: int) -> void:
	HudSize.choose(percent)
	GameSettings.save_hud_size(percent, settings_path)
	for i in size_buttons.size():
		size_buttons[i].set_pressed_no_signal(HudSize.STEPS[i] == percent)


func _build_size_row() -> void:
	var row := _row("HUD size")
	var group := ButtonGroup.new()
	for step in HudSize.STEPS:
		var button := HudButton.new("%d %%" % step, HudButton.Kind.PLAIN, true)
		button.button_group = group
		button.set_pressed_no_signal(step == HudSize.percent)
		button.pressed.connect(choose_size.bind(step))
		row.add_child(button)
		size_buttons.append(button)


func _build_buttons() -> void:
	var names := {
		HudButton.Kind.MAIN: "End turn",
		HudButton.Kind.ALERT: "Fire",
		HudButton.Kind.PLAIN: "Defend",
	}
	for kind: HudButton.Kind in names:
		var row := _row(HudButton.Kind.keys()[kind].capitalize() + " button")
		for state: String in ["normal", "hover", "selected", "disabled", "focus"]:
			if state == "selected" and kind != HudButton.Kind.PLAIN:
				continue
			var button := HudButton.new(names[kind], kind, state == "selected")
			button.disabled = state == "disabled"
			button.set_pressed_no_signal(state == "selected")
			button.pose = StringName(state)
			row.add_child(_labelled(button, state))


func _build_text_and_bars() -> void:
	var texts := _row("Text on the map")
	texts.add_child(HudMapText.new("450 m of 890 m", 12, Color.WHITE, true))
	texts.add_child(HudMapText.new("Open field, seen by T-72B3", 11, HudColors.RUSSIA_TEXT))
	texts.add_child(HudMapText.new("Reinforcements", 11, HudColors.WARN_TEXT))
	texts.add_child(HudMapText.new("Świętajno, Šalčininkai, Гродна", 14))
	texts.add_child(HudMapText.new("Zakończ turę", 26, HudColors.ICE, true))
	var bars := _row("Value bar")
	for share: float in [1.0, 0.5, 0.0]:
		bars.add_child(_labelled(HudValueBar.new(share), "%d %%" % roundi(share * 100.0)))
	bars.add_child(_labelled(HudValueBar.new(0.7, HudColors.RUSSIA), "Russia"))
	bars.add_child(_labelled(HudValueBar.new(0.3, HudColors.WARN), "warning"))


func _build_symbols() -> void:
	var kinds: Array[Array] = [
		["Own unit", true, true], ["Enemy unit", false, false], ["Player leads Russia", false, true]
	]
	for kind in kinds:
		var row := _row(kind[0])
		for state: String in ["normal", "hover", "selected", "disabled", "focus"]:
			var symbol := HudUnitSymbol.new(kind[1], kind[2], &"tank")
			symbol.pose = StringName(state)
			symbol.disabled = state == "disabled"
			symbol.set_strength(3, 4)
			symbol.set_title("Abrams 1" if kind[1] else "T-72B3")
			symbol.set_pressed_no_signal(state == "selected")
			row.add_child(_labelled(symbol, state))
		for glyph: StringName in [&"ifv", &"sp_artillery", &"mlrs", &"air_defense"]:
			var symbol := HudUnitSymbol.new(kind[1], kind[2], glyph)
			symbol.set_strength(2, 3)
			row.add_child(symbol)


func _build_time_lines() -> void:
	var row := _row("Time line")
	var battle := HudTimeLine.new()
	battle.current = 7
	battle.title = "Turn 7 of 12"
	battle.left_text = "Poland"
	battle.right_text = "Russia"
	battle.events = [{"at": 9.0, "text": "Reinforcements"}, {"at": 11.5, "text": "Dusk"}]
	var none := HudTimeLine.Goal.NONE
	var nato := HudTimeLine.Goal.NATO
	var russia := HudTimeLine.Goal.RUSSIA
	battle.goals = [nato, nato, nato, none, russia, russia]
	row.add_child(battle)
	var enemy := HudTimeLine.new()
	enemy.current = 7
	enemy.title = "Turn 7, Russia is moving"
	enemy.left_text = "Poland"
	enemy.right_text = "Russia"
	enemy.enemy_turn = true
	row.add_child(enemy)
	var second := _row("")
	var operation := HudTimeLine.new()
	operation.steps = 8
	operation.current = 3
	operation.title = "15 June, 06:00 to 18:00"
	operation.sides_named = false
	operation.left_text = "15 °C, clear"
	operation.right_text = "Limited war"
	operation.events = [
		{"at": 1.0, "text": "Strike on Grodno"}, {"at": 6.5, "text": "US brigade lands"}
	]
	operation.war_level = 2
	operation.war_levels = 7
	second.add_child(operation)


func _build_ribbon() -> void:
	ribbon = HudRibbon.new()
	add_child(ribbon)
	for unit in UNITS:
		var slot := HudRibbonSlot.new(unit[0], _picture(unit[1] + ".webp"), unit[2])
		slot.pose = StringName(unit[5])
		slot.set_strength(unit[3], unit[4])
		slot.spent = unit[5] == "spent"
		slot.disabled = unit[5] == "disabled"
		ribbon.add_slot(slot, _details())
		if unit[5] == "selected":
			slot.button_pressed = true
	ribbon.add_to_end(_plain_text("4 of 6 can act", HudColors.SOFT, false))
	ribbon.add_to_end(HudButton.new("End turn", HudButton.Kind.MAIN))


## Weapons, move and range as in the mock-up.
func _details() -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override(&"separation", 18)
	box.add_child(_two_lines([["120 mm", "28"], ["12.7 mm", "900"]]))
	box.add_child(_two_lines([["Move", "890 m"], ["Range", "3.5 km"]], HudValueBar.new(0.74)))
	return box


func _two_lines(lines: Array[Array], first_end: Control = null) -> Control:
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 2)
	for line in lines:
		var row := HBoxContainer.new()
		row.add_child(_plain_text(line[0], HudColors.SOFT, false))
		row.add_child(_plain_text(line[1], HudColors.ICE, true))
		if first_end != null and line == lines[0]:
			row.add_child(first_end)
		column.add_child(row)
	return column


func _plain_text(words: String, ink: Color, bold: bool) -> HudMapText:
	var text := HudMapText.new(words, 12 if bold else 11, ink, bold)
	text.outlined = false
	return text


func _row(title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 24)
	var name_text := HudMapText.new(title, 11, HudColors.SOFT)
	var cell := MarginContainer.new()
	cell.custom_minimum_size.x = CELL
	cell.add_child(name_text)
	row.add_child(cell)
	_rows.add_child(row)
	return row


func _labelled(part: Control, state: String) -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 100.0
	part.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(part)
	box.add_child(HudMapText.new(state, 10, HudColors.SOFT))
	return box


static func _picture(file: String) -> Texture2D:
	var path := ProjectSettings.globalize_path(PICTURES + file)
	if not FileAccess.file_exists(path):
		return null
	var image := Image.load_from_file(path)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
