class_name StaffMapOptionsWindow
extends StaffMapWindow
## Map options window of the staff map: a row per map layer (grid, names, borders, politics, flat
## view …) with its key and On / Off. Holds no rules: a row emits `option_toggled(id)` and the owner
## acts; `set_active` lights the rows without emitting. Opened by the Map button; closed by it, by
## the X, by Esc and by a click on the map (the owner calls `close()`).

signal option_toggled(id: StringName)

const WIDTH := 250.0

var _rows: Dictionary = {}  # id -> HudRowButton
var _column := VBoxContainer.new()


func _init() -> void:
	super(tr("Map"))
	name = "MapOptionsWindow"
	_column.name = "Rows"
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override(&"separation", 0)
	add_child(_column)
	lay_out(WIDTH)


## Adds a row; `label` is the already translated name, `key_text` its key.
func add_option(id: StringName, label: String, key_text: String) -> void:
	var row := HudRowButton.new(label, key_text)
	row.set_state_words(tr("MAP_OPTION_ON"), tr("MAP_OPTION_OFF"))
	row.name = String(id)
	row.pressed.connect(func() -> void: option_toggled.emit(id))
	_rows[id] = row
	_column.add_child(row)


func ids() -> Array[StringName]:
	var result: Array[StringName] = []
	result.assign(_rows.keys())
	return result


## The row of a layer.
func option(id: StringName) -> HudRowButton:
	return _rows.get(id) as HudRowButton


## Lights or dims a row without emitting.
func set_active(id: StringName, active: bool) -> void:
	var row := option(id)
	if row != null:
		row.set_on(active)
