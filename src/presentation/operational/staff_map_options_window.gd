class_name StaffMapOptionsWindow
extends StaffMapWindow
## Map options window of the staff map: a StaffMapWindow (left dock) with a toggle row per map
## layer (grid, names, borders, politics, flat view), each with its key cap, and the hint
## "Esc or ✕ closes". Holds no rules: a row emits `option_toggled(id)` and the owner acts;
## `set_active` lights the rows without emitting. Opened by the MAP OPTIONS button of the bottom
## bar; closed by it, by the X, by Esc and by a click on the map (the owner calls `close()`).

signal option_toggled(id: StringName)

const GLASS_WIDTH := 250.0

var _rows: Dictionary = {}  # id -> ToggleRow
var _column: VBoxContainer


func _init(hud_v4 := false) -> void:
	super(tr("MAP OPTIONS").to_upper())
	name = "MapOptionsWindow"
	_column = VBoxContainer.new()
	_column.name = "Rows"
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override(&"separation", 4)
	add_child(_column)
	if hud_v4:
		tab_text = tr("Map")
		_column.add_theme_constant_override(&"separation", 0)
		use_glass(GLASS_WIDTH)
		return
	_column.add_child(StaffMapWindow.hint_line(tr("Esc or ✕ closes")))


## Adds a toggle row above the hint; `label` is the already translated name, `key_text` the key
## cap, `on_text` / `off_text` the state words (default ON / OFF).
func add_option(
	id: StringName, label: String, key_text: String, on_text := "", off_text := ""
) -> void:
	if glass:
		var line := HudRowButton.new(label, key_text)
		line.set_state_words(on_text, off_text)
		_add_row(id, line)
		_column.add_child(line)
		return
	var row := StaffMapWindow.toggle_row(
		label.to_upper(),
		key_text,
		on_text if on_text != "" else tr("ON"),
		off_text if off_text != "" else tr("OFF")
	)
	_add_row(id, row)
	_column.add_child(row)
	_column.move_child(row, _column.get_child_count() - 2)


func _add_row(id: StringName, row: Button) -> void:
	row.name = String(id)
	row.pressed.connect(func() -> void: option_toggled.emit(id))
	_rows[id] = row


func ids() -> Array[StringName]:
	var result: Array[StringName] = []
	result.assign(_rows.keys())
	return result


## The row of a layer: StaffMapWindow.ToggleRow, in the HUD v4 look HudRowButton.
func option(id: StringName) -> Button:
	return _rows.get(id) as Button


## Lights or dims a row without emitting.
func set_active(id: StringName, active: bool) -> void:
	var row := option(id)
	if row is HudRowButton:
		(row as HudRowButton).set_on(active)
	elif row != null:
		(row as StaffMapWindow.ToggleRow).set_on(active)
