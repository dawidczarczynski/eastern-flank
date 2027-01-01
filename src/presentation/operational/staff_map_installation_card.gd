class_name StaffMapInstallationCard
extends HudPanel
## Hover card of an installation (TASK-097a): its name, then country, how much of it works and what
## it gives. Ignores the mouse.

const WIDTH := 220.0

var _gives_label: HudLabel
var _type_label: HudLabel
var _reach_label: HudLabel
var _suppressed_label: HudLabel
var _values: Array[HudLabel] = []


func _init() -> void:
	super()
	name = "StaffMapInstallationCard"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 2)
	add_child(column)
	for caption: String in ["Country", "Works"]:
		var row := HudRow.new(tr(caption))
		column.add_child(row)
		_values.append(row.value)
	var inner := WIDTH - 24.0
	_type_label = HudLabel.plain("", 11, HudColors.ICE, false, inner)
	_reach_label = HudLabel.plain("", 11, HudColors.SOFT, false, inner)
	_suppressed_label = HudLabel.plain("", 11, HudColors.WARN_TEXT, true, inner)
	_gives_label = HudLabel.plain("", 11, HudColors.SOFT, false, inner)
	for label: Label in [_type_label, _reach_label, _suppressed_label, _gives_label]:
		column.add_child(label)
	lay_out(WIDTH)
	hide()


## Fills the card from StaffMapInstallations.info() and shows it.
func show_info(data: Dictionary) -> void:
	tab_text = tr(data["name"] as String)
	_values[0].text = tr(data["country"] as String) if data["country"] != "" else "–"
	var studs := StaffMapInstallationMarker.STUDS
	var works := ceili(float(data["integrity"]) / Installation.MAX_INTEGRITY * studs)
	_values[1].text = (tr("Destroyed") if data["destroyed"] else tr("%d of %d") % [works, studs])
	_gives_label.text = tr(data["gives"] as String)
	var air: Dictionary = data.get("air_defence", {})
	_set_line(_type_label, air.get("type_line", ""))
	_set_line(_reach_label, air.get("reach_line", ""))
	_set_line(_suppressed_label, air.get("suppressed_line", ""))
	show()
	reset_size()


func type_text() -> String:
	return _type_label.text if _type_label.visible else ""


func reach_text() -> String:
	return _reach_label.text if _reach_label.visible else ""


func suppressed_text() -> String:
	return _suppressed_label.text if _suppressed_label.visible else ""


func _set_line(label: Label, text: String) -> void:
	label.text = text
	label.visible = text != ""


func name_text() -> String:
	return tab_text


func value_text(row: int) -> String:
	return _values[row].text


func gives_text() -> String:
	return _gives_label.text
