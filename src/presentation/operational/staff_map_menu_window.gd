class_name StaffMapMenuWindow
extends StaffMapWindow
## The operation menu of the staff map under the Menu button: two rows, Save (F5) and Leave the
## operation. Holds no rules: the rows emit `save_pressed` / `exit_pressed` and the owner acts.
## Closed by Esc, the Menu button and a click on the map.

signal save_pressed
signal exit_pressed

const WIDTH := 210.0

var _save: HudRowButton
var _exit: HudRowButton


func _init() -> void:
	super("")
	name = "MenuWindow"
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 0)
	add_child(column)
	_save = HudRowButton.new(tr("SAVE"), "F5", true)
	_save.name = "Save"
	_save.tooltip_text = tr("TIP_SAVE_OPERATION")
	_save.pressed.connect(func() -> void: save_pressed.emit())
	column.add_child(_save)
	_exit = HudRowButton.new(tr("Leave the operation"), "", true)
	_exit.name = "Exit"
	_exit.pressed.connect(func() -> void: exit_pressed.emit())
	column.add_child(_exit)
	lay_out(WIDTH, Vector2(8, 8))
	close_button().hide()


func save_button() -> HudRowButton:
	return _save


func exit_button() -> HudRowButton:
	return _exit
