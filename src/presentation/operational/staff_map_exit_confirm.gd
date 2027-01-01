class_name StaffMapExitConfirm
extends StaffMapWindow
## Confirmation before the staff map leaves the operation for the main menu, in the middle of the
## darkened screen: "Leave the operation?" and, when the operation has changed since the last save,
## "Progress since the last save will be lost." with Save and leave / Leave without saving / Cancel;
## with nothing to lose just Leave / Cancel. Holds no rules: emits `save_and_exit`,
## `exit_confirmed` and `cancelled`; the owner acts.

signal save_and_exit
signal exit_confirmed
signal cancelled

const WIDTH := 390.0

var _message: Label
var _save_exit: Button
var _exit: Button
var _cancel: Button


func _init() -> void:
	super(tr("Leave the operation?"))
	name = "ExitConfirm"
	dims = true
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 10)
	add_child(column)
	_message = HudLabel.plain("", 12, HudColors.SOFT, false, WIDTH - 24.0)
	_message.name = "Message"
	column.add_child(_message)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	column.add_child(row)
	_save_exit = HudButton.new(tr("Save and leave"), HudButton.Kind.MAIN)
	_exit = HudButton.new()
	_cancel = HudButton.new(tr("Cancel"))
	for button: Button in [_save_exit, _exit, _cancel]:
		button.focus_mode = Control.FOCUS_NONE
		row.add_child(button)
	_save_exit.pressed.connect(func() -> void: save_and_exit.emit())
	_exit.pressed.connect(func() -> void: exit_confirmed.emit())
	_cancel.pressed.connect(func() -> void: cancelled.emit())
	lay_out(WIDTH)
	close_button().hide()


## Shows the question for an operation with (`unsaved`) or without changes since the last save,
## centred in a viewport `viewport` wide and high.
func present(unsaved: bool, viewport: Vector2) -> void:
	_message.text = (
		tr("Progress since the last save will be lost.")
		if unsaved
		else tr("Everything is saved. You will return to the main menu.")
	)
	_save_exit.visible = unsaved
	var leave := _exit as HudButton
	leave.text = tr("Leave without saving") if unsaved else tr("Leave")
	leave.kind = HudButton.Kind.PLAIN if unsaved else HudButton.Kind.MAIN
	leave.apply_hud_size()
	open_in_the_middle(viewport)


func save_and_exit_button() -> Button:
	return _save_exit


func exit_button() -> Button:
	return _exit


func cancel_button() -> Button:
	return _cancel


func message() -> String:
	return _message.text
