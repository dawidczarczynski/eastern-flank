class_name StaffMapJoinNotice
extends HudPanel
## Notice "<Country> joins <side> – N formations" of the staff map (TASK-118) with a *Show* button
## that asks the map to centre on the new formations. Hides itself after SECONDS; a new present()
## restarts it.

signal show_pressed(formation_ids: Array)

const SECONDS := 9.0

var _remaining := 0.0
var _ids: Array = []
var _text: HudLabel
var _button: HudButton


func _init() -> void:
	super()
	name = "JoinNotice"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 10)
	add_child(row)
	_text = HudLabel.plain()
	_text.name = "Message"
	row.add_child(_text)
	_button = HudButton.new()
	_button.name = "Show"
	_button.focus_mode = Control.FOCUS_NONE
	_button.pressed.connect(func() -> void: show_pressed.emit(_ids))
	row.add_child(_button)
	lay_out(0.0, Vector2(12, 7))
	set_process(false)
	hide()


## Shows the (translated) `words` for the formations `ids`.
func present(words: String, ids: Array) -> void:
	_text.text = words
	_button.text = tr("JOIN_SHOW")
	_ids = ids.duplicate()
	_remaining = SECONDS
	show()
	reset_size()
	set_process(true)


func message() -> String:
	return _text.text


func formation_ids() -> Array:
	return _ids


func press_show() -> void:
	_button.pressed.emit()


func advance(delta: float) -> void:
	if _remaining <= 0.0:
		return
	_remaining -= delta
	if _remaining <= 0.0:
		_remaining = 0.0
		hide()
		set_process(false)


func _process(delta: float) -> void:
	advance(delta)
