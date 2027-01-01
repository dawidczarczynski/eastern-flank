class_name StaffMapWaitingNotice
extends HudPanel
## A message under the time line that stays until what it speaks about is done (TASK-346k): a battle
## waits while the player looks at the map, or the campaign is over; its button opens the screen
## again.

signal show_pressed

var button := HudButton.new()
var _text := HudLabel.plain()
var _key := ""


func _init(node_name: String, key: String) -> void:
	super()
	name = node_name
	_key = key
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_filter = Control.MOUSE_FILTER_STOP
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 10)
	add_child(row)
	row.add_child(_text)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(func() -> void: show_pressed.emit())
	row.add_child(button)
	lay_out(0.0, Vector2(12, 7))
	hide()


func present(words: String, label: String) -> void:
	_text.text = words
	button.text = label
	button.tooltip_text = tr("Key %s") % _key
	show()
	reset_size()


func message() -> String:
	return _text.text
