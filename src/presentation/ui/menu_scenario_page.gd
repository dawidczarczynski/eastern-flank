class_name MenuScenarioPage
extends MenuPage
## Main menu, Start scenario: the single battles (BattleOptions.LABELS) with a map of the chosen
## one. Skirmish (TASK-345d) takes its place.

signal start_requested(scenario_name: String)

const PREVIEW := Vector2(430, 298)  # the size of the Skirmish page's map

var preview := ScenarioPreview.new()
var start := HudButton.new("", HudButton.Kind.MAIN)
var chosen: String
var buttons: Dictionary = {}  # scenario name -> HudButton
var _heading: HudLabel


func _init(scenario_name: String) -> void:
	super()
	_heading = _title()
	var list := HBoxContainer.new()
	list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(list)
	var group := ButtonGroup.new()
	for entry: String in BattleOptions.LABELS:
		var button := HudButton.new("", HudButton.Kind.PLAIN, true)
		button.button_group = group
		button.pressed.connect(choose.bind(entry))
		list.add_child(button)
		buttons[entry] = button
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(preview)
	start.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	start.pressed.connect(func() -> void: start_requested.emit(chosen))
	column.add_child(start)
	# A dev scenario from `--scenario=` is not in the list.
	var listed := BattleOptions.LABELS.has(scenario_name)
	choose(scenario_name if listed else String(BattleOptions.LABELS.keys()[0]))
	apply_hud_size()


func apply_hud_size() -> void:
	if preview != null:
		preview.custom_minimum_size = PREVIEW * HudSize.factor()
	super()


func choose(scenario_name: String) -> void:
	chosen = scenario_name
	(buttons[scenario_name] as Button).set_pressed_no_signal(true)
	preview.show_scenario(scenario_name)


func first_focus() -> Control:
	return start


func refresh_texts() -> void:
	_heading.text = tr("Start scenario")
	start.text = tr("Start")
	for entry: String in buttons:
		(buttons[entry] as Button).text = tr(BattleOptions.LABELS[entry])
