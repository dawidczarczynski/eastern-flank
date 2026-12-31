class_name BrigadeUnitPanel
extends VBoxContainer
## The right side of the brigade builder: the unit pointed at, its three-quarter drawing on a disc
## and its values from the unit data.

const WIDTH := 270.0
const PICTURE_HEIGHT := 178.0
const DRAWING := Vector2(243, 158)
const DRAWING_LINE := 16.0
const LABEL_WIDTH := 66.0
const VALUE_WIDTH := 18.0
const GAP := 8.0
const TEXT_INK := Color("#cfe4f7")
const DISC_FILL := Color(70 / 255.0, 158 / 255.0, 1.0, 0.14)
const DISC_LINE := Color(111 / 255.0, 182 / 255.0, 1.0, 0.6)
const DISC_TICKS := Color(169 / 255.0, 200 / 255.0, 230 / 255.0, 0.6)
## [translation key, unit property] of the bars.
const BARS: Array[Array] = [
	["Attack", "attack"], ["MENU_ARMOUR", "defense"], ["MENU_SPEED", "move_points"]
]

var unit_id: StringName
var nato := true
var picture := Control.new()
var drawing := BrigadeDrawing.new()
var title := HudLabel.new("", 18, Color.WHITE, true)
var about := HudLabel.new("", 12, TEXT_INK, false, WIDTH)
var range_value := HudLabel.new("", 12, Color.WHITE, true)
var slot_value := HudLabel.new("", 12, Color.WHITE, true)
var _bar_names: Array[HudLabel] = []
var _bars: Array[HudValueBar] = []
var _bar_values: Array[HudLabel] = []
var _range_name := HudLabel.new("", 12, HudColors.SOFT, false, LABEL_WIDTH)
var _slot_name := HudLabel.new("", 12, HudColors.SOFT, false, LABEL_WIDTH)


func _init(is_nato: bool) -> void:
	nato = is_nato
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.draw.connect(_draw_disc)
	picture.add_child(drawing)
	add_child(picture)
	add_child(title)
	add_child(about)
	for entry in BARS:
		var row := _row()
		var label := HudLabel.new("", 12, HudColors.SOFT, false, LABEL_WIDTH)
		var bar := HudValueBar.new(0.0, HudColors.BLUE, Vector2(_bar_width(), 4.0))
		bar.track = Color(HudColors.SOFT, 0.25)
		var value := HudLabel.new("", 12, Color.WHITE, true, VALUE_WIDTH)
		for part: Control in [label, bar, value]:
			row.add_child(part)
		_bar_names.append(label)
		_bars.append(bar)
		_bar_values.append(value)
	for pair: Array in [[_range_name, range_value], [_slot_name, slot_value]]:
		var row := _row()
		row.add_child(pair[0])
		row.add_child(pair[1])
	HudSize.track(self)


func apply_hud_size() -> void:
	add_theme_constant_override(&"separation", roundi(HudSize.px(6.0)))
	picture.custom_minimum_size = Vector2(WIDTH, PICTURE_HEIGHT) * HudSize.factor()
	custom_minimum_size.x = HudSize.px(WIDTH)
	for child in get_children():
		if child is HBoxContainer:
			child.add_theme_constant_override(&"separation", roundi(HudSize.px(GAP)))
	_place_drawing()


func show_detachment(detachment: BrigadeDetachment) -> void:
	if detachment == null:
		return
	unit_id = detachment.id
	var definition := BrigadeBuilderText.definition(unit_id)
	title.text = BrigadeBuilderText.unit_name(unit_id)
	about.text = tr("BRIGADE_ABOUT_" + String(unit_id).to_upper())
	for i in BARS.size():
		var value: int = definition.get(BARS[i][1])
		_bar_names[i].text = tr(BARS[i][0])
		_bars[i].value = value / HudValueBar.FULL_STAT
		_bar_values[i].text = str(value)
	_range_name.text = tr("Range")
	range_value.text = RangeText.metres(definition.max_range_m)
	_slot_name.text = tr("BRIGADE_SLOT")
	slot_value.text = (
		"%s, %s"
		% [
			BrigadeBuilderText.units(detachment.units()),
			BrigadeBuilderText.points(detachment.points)
		]
	)
	_place_drawing()


func _bar_width() -> float:
	return WIDTH - LABEL_WIDTH - VALUE_WIDTH - GAP * 2.0


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	return row


func _place_drawing() -> void:
	drawing.show_unit(unit_id, nato, DRAWING * HudSize.factor(), UnitDrawings.View.THREE_QUARTER)
	var full := Vector2(WIDTH, PICTURE_HEIGHT) * HudSize.factor()
	drawing.position = Vector2(
		(full.x - drawing.size.x) * 0.5, full.y - HudSize.px(DRAWING_LINE) - drawing.size.y
	)
	picture.queue_redraw()


## The mock-up's disc, drawn in its own 700 x 200 space along the bottom of the picture.
func _draw_disc() -> void:
	var scale_by := HudSize.px(WIDTH) / 700.0
	var centre := Vector2(350.0 * scale_by, HudSize.px(PICTURE_HEIGHT) - 100.0 * scale_by)
	var radius := Vector2(348.0, 97.0) * scale_by
	var rim := PackedVector2Array()
	for i in 73:
		var angle := deg_to_rad(i * 5.0)
		var point := Vector2(cos(angle), sin(angle))
		rim.append(centre + point * radius)
		if i == 72:
			break
		var inner := 0.96 if (i * 5) % 30 != 0 else 0.91
		picture.draw_line(
			centre + point * radius, centre + point * radius * inner, DISC_TICKS, 1.0, true
		)
	picture.draw_colored_polygon(rim.slice(0, 72), DISC_FILL)
	picture.draw_polyline(rim, DISC_LINE, 1.0, true)
