class_name StaffMapBorderPrompt
extends Control
## Confirmation before an order that causes border incidents (TASK-116, look:
## docs/design/hud_v4/map_windows.html): a question in the middle of the darkened map with one line
## per incident and the buttons "Send them, Enter" / "Cancel, Esc". Holds the pending order;
## StaffMap executes it on Enter (the same IssueOrderCommand path) and drops it on Esc.

signal confirmed
signal cancelled

const WIDTH := 340.0

var _pending := {}  # {formation_id, destination, posture} while open
var _plate := HudPanel.new()
var _rows: VBoxContainer
var _row_texts: PackedStringArray = []


func _init() -> void:
	name = "BorderPrompt"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_plate.tab_text = tr("This order crosses a border")
	_plate.dims = true
	_plate.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_plate)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 10)
	_plate.add_child(column)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override(&"separation", 4)
	column.add_child(_rows)
	var keys := HBoxContainer.new()
	keys.add_theme_constant_override(&"separation", 6)
	column.add_child(keys)
	var send := HudButton.new(tr("Send them, Enter"), HudButton.Kind.MAIN)
	send.name = "Send"
	send.pressed.connect(func() -> void: confirmed.emit())
	var drop := HudButton.new(tr("Cancel, Esc"))
	drop.name = "Drop"
	drop.pressed.connect(func() -> void: cancelled.emit())
	for button: HudButton in [send, drop]:
		button.focus_mode = Control.FOCUS_NONE
		keys.add_child(button)
	_plate.lay_out(WIDTH)
	hide()


## Opens the prompt for the order and the warnings (StaffMapBorders.warnings) of its route.
func ask(
	formation_id: StringName,
	destination: Vector2i,
	posture: StringName,
	warnings: Array[Dictionary]
) -> void:
	_pending = {"formation_id": formation_id, "destination": destination, "posture": posture}
	_row_texts = PackedStringArray()
	for row in _rows.get_children():
		_rows.remove_child(row)
		row.queue_free()
	for warning in warnings:
		_row_texts.append(warning["text"])
		_rows.add_child(HudLabel.plain(warning["text"], 12, HudColors.SOFT, false, WIDTH - 24.0))
	show()
	_plate.reset_size()
	_plate.position = ((get_viewport_rect().size - _plate.size) / 2.0).floor()
	_plate.queue_redraw()


func is_open() -> bool:
	return not _pending.is_empty()


## The order waiting for the answer ({} when closed).
func pending() -> Dictionary:
	return _pending


## Closes the prompt and returns the pending order ({} when none).
func take() -> Dictionary:
	var order := _pending
	_pending = {}
	hide()
	return order


## The incident texts shown (tests).
func row_texts() -> PackedStringArray:
	return _row_texts


func header_text() -> String:
	return _plate.tab_text
