class_name BattleResultScreen
extends Control
## The end of a battle (TASK-346f, docs/design/hud_v4/screens.html result()): Victory, Defeat or
## Draw with the reason, both sides' units with the lost ones pale, strength left, losses per turn
## and the way on, over the blurred map. Shows a BattleSummaryModel; emits what was clicked.

signal report_pressed
signal fight_again_pressed
signal change_setup_pressed
signal main_menu_pressed

const SHADER := preload("res://assets/shaders/battle_result_backdrop.gdshader")
## Design width and the gap between the sides.
const WIDTH := 940.0
const SIDE_GAP := 56.0
## Height of everything at 100 %; a screen with less room shrinks the drawings and the chart.
const FULL_HEIGHT := 520.0
const LEAST_SHRINK := 0.6
const CENTRE := 0.46  # of the screen's height
const EDGE := 12.0
const WHY_INK := Color("#cfe4f7")
const LOST_CAPTION := "Strength lost in each turn"
const UNITS_LEFT := "%d of %d units left"
const STRENGTH_LEFT := "Strength left: %d %%"

var report := HudButton.new("", HudButton.Kind.MAIN)
var fight_again := HudButton.new("", HudButton.Kind.MAIN)
var change_setup := HudButton.new("", HudButton.Kind.PLAIN)
var main_menu := HudButton.new("", HudButton.Kind.PLAIN)
var chart := BattleLossChart.new()
var strips: Array[BattleFleetStrip] = []
var _column := VBoxContainer.new()
var _title := HudLabel.new("", 26, Color.WHITE, true)
var _why := HudLabel.new("", 12, WHY_INK)
var _sides := HBoxContainer.new()
var _names: Array[HudLabel] = []
var _counts: Array[HudLabel] = []
var _strengths: Array[HudLabel] = []
var _fates: Array[HudLabel] = []
var _bars: Array[HudValueBar] = []
var _caption := HudLabel.new("", 11, HudColors.ICE)
var _buttons := HBoxContainer.new()
var _model := {}
var _campaign := false


func _init(campaign := false) -> void:
	_campaign = campaign
	name = "BattleResultScreen"
	z_index = 10
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_backdrop()
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override(&"separation", 0)
	add_child(_column)
	for label: HudLabel in [_title, _why]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_column.add_child(label)
	_sides.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(_sides)
	for i in 2:
		_build_side(i == 1)
	chart.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_column.add_child(chart)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_column.add_child(_caption)
	_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_column.add_child(_buttons)
	for button: HudButton in [report, fight_again, change_setup, main_menu]:
		button.focus_mode = Control.FOCUS_NONE
		button.visible = (button == report) == campaign
		_buttons.add_child(button)
	report.name = "ReportToStaff"
	report.pressed.connect(func() -> void: report_pressed.emit())
	fight_again.pressed.connect(func() -> void: fight_again_pressed.emit())
	change_setup.pressed.connect(func() -> void: change_setup_pressed.emit())
	main_menu.pressed.connect(func() -> void: main_menu_pressed.emit())
	hide()
	resized.connect(_place)
	HudSize.track(self)


func buttons() -> Array[BaseButton]:
	return [report, fight_again, change_setup, main_menu]


## Shows `model` (BattleSummaryModel.build).
func show_model(model: Dictionary) -> void:
	_model = model
	show()
	refresh_texts()


func model() -> Dictionary:
	return _model


func apply_hud_size() -> void:
	_sides.add_theme_constant_override(&"separation", roundi(HudSize.px(SIDE_GAP)))
	_buttons.add_theme_constant_override(&"separation", roundi(HudSize.px(8.0)))
	_place()


func refresh_texts() -> void:
	report.text = tr("Back to the map")
	fight_again.text = tr("Fight again")
	change_setup.text = tr("Change setup")
	main_menu.text = tr("Main menu")
	if _model.is_empty():
		return
	_title.text = tr(_model["outcome"])
	var note: String = _model["note"]
	_why.text = _model["reason"] if note == "" else "%s %s." % [_model["reason"], note]
	_caption.text = tr(LOST_CAPTION)
	var sides: Array = _model["sides"]
	for i in 2:
		var side: Dictionary = sides[i]
		_names[i].text = side["name"]
		_counts[i].text = tr(UNITS_LEFT) % [side["units_left"], side["units_total"]]
		var share := float(side["strength_left"]) / maxi(side["strength_start"], 1)
		_strengths[i].text = tr(STRENGTH_LEFT) % roundi(share * 100.0)
		_fates[i].text = tr(side["fate"]) if side["fate"] != "" else ""
		_bars[i].value = share
		_bars[i].color = HudColors.BLUE if side["nato"] else HudColors.RUSSIA
		strips[i].show_types(side["types"], side["nato"], i == 1)
	chart.show_losses(
		sides[0]["lost"], sides[1]["lost"], sides[0]["nato"], _model["turns"], _model["slots"]
	)
	_place()


## Lays the column out for the screen and the HUD size: centred, shrunk where it would not fit.
func _place() -> void:
	if size.x <= 0.0:
		return
	var k := HudSize.factor()
	var shrink := clampf((size.y - EDGE * 2.0) / (FULL_HEIGHT * k), LEAST_SHRINK, 1.0)
	shrink = minf(shrink, (size.x - EDGE * 2.0) / (WIDTH * k))
	for strip in strips:
		strip.set_shrink(shrink)
	chart.set_shrink(shrink)
	var width := minf(WIDTH * k, size.x - EDGE * 2.0)
	_title.custom_minimum_size.x = width
	_column.add_theme_constant_override(&"separation", roundi(8.0 * k * shrink))
	_column.size = Vector2(width, 0.0)
	_column.size = Vector2(width, _column.get_combined_minimum_size().y)
	var top := clampf(
		size.y * CENTRE - _column.size.y * 0.5, EDGE, maxf(EDGE, size.y - _column.size.y - EDGE)
	)
	_column.position = Vector2((size.x - width) * 0.5, top).round()


func _build_backdrop() -> void:
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	var fill := ColorRect.new()
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = SHADER
	fill.material = material
	add_child(fill)


func _build_side(enemy: bool) -> void:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override(&"separation", 3)
	_sides.add_child(box)
	var strip := BattleFleetStrip.new()
	box.add_child(strip)
	strips.append(strip)
	var head_name := HudLabel.new("", 15, Color.WHITE, true)
	var count := HudLabel.new("", 12, HudColors.SOFT)
	_names.append(head_name)
	_counts.append(count)
	box.add_child(_line(head_name, count, enemy))
	var bar := HudValueBar.new(1.0, HudColors.BLUE, Vector2(10, 5))
	bar.track = Color(HudColors.SOFT, 0.25)  # the empty part must not look like a side's colour
	bar.from_right = enemy
	bar.size_flags_horizontal = Control.SIZE_FILL
	_bars.append(bar)
	box.add_child(bar)
	var strength := HudLabel.new("", 12, HudColors.SOFT)
	var fate := HudLabel.new("", 12, HudColors.SOFT)
	_strengths.append(strength)
	_fates.append(fate)
	box.add_child(_line(fate, strength, enemy))


## Two labels at the two ends of a line; mirrored for the enemy.
func _line(first: Control, last: Control, mirrored: bool) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var room := Control.new()
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for part: Control in [last, room, first] if mirrored else [first, room, last]:
		part.size_flags_vertical = Control.SIZE_SHRINK_END
		line.add_child(part)
	return line
