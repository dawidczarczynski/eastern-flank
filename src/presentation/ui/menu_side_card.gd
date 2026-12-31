class_name MenuSideCard
extends Button
## One side on the Campaign page: name, task, who leads it, its forces and what is special. The
## chosen card is filled in the colour of its side.

const WIDTH := 280.0
const PAD := Vector2(14, 12)
const LABEL_WIDTH := 62.0
const RADIUS := 3
const NATO_FILL := Color(16 / 255.0, 66 / 255.0, 120 / 255.0, 0.72)
const RUSSIA_FILL := Color(104 / 255.0, 28 / 255.0, 24 / 255.0, 0.72)
const HOVER := Color(111 / 255.0, 182 / 255.0, 1.0, 0.16)
const LINES: Array[String] = ["MENU_SIDE_LEADS", "MENU_SIDE_FORCES", "MENU_SIDE_SPECIAL"]

var nato: bool
var title := HudLabel.new("", MenuPage.TITLE_SIZE, Color.WHITE, true)
var task := HudLabel.new("", 12, MenuPage.TEXT_INK, false, WIDTH - PAD.x * 2.0)
var values: Array[HudLabel] = []
var _names: Array[HudLabel] = []
var _lines: Array[String]
var _content := VBoxContainer.new()


## `lines` = the keys of the captioned lines under the task.
func _init(is_nato: bool, lines: Array[String] = LINES) -> void:
	nato = is_nato
	_lines = lines
	toggle_mode = true
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content)
	_content.add_child(title)
	_content.add_child(task)
	for i in _lines.size():
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override(&"separation", 0)
		var line_name := HudLabel.new("", 12, MenuPage.TEXT_INK, false, LABEL_WIDTH)
		line_name.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var value := HudLabel.new("", 12, Color.WHITE, false, WIDTH - PAD.x * 2.0 - LABEL_WIDTH)
		row.add_child(line_name)
		row.add_child(value)
		_content.add_child(row)
		_names.append(line_name)
		values.append(value)
	_content.minimum_size_changed.connect(_fit)
	HudSize.track(self)


func refresh_texts() -> void:
	for i in _lines.size():
		_names[i].text = tr(_lines[i])


func apply_hud_size() -> void:
	_content.add_theme_constant_override(&"separation", roundi(HudSize.px(3.0)))
	_content.position = PAD * HudSize.factor()
	var edge := HudColors.side(nato)
	var clear := Color(0, 0, 0, 0)
	add_theme_stylebox_override(&"normal", _box(clear, clear))
	add_theme_stylebox_override(&"hover", _box(HOVER, clear))
	for state: StringName in [&"pressed", &"hover_pressed"]:
		add_theme_stylebox_override(state, _box(NATO_FILL if nato else RUSSIA_FILL, edge))
	var focus := _box(clear, HudColors.ICE)
	focus.set_expand_margin_all(HudSize.px(2.0) + 1.0)
	add_theme_stylebox_override(&"focus", focus)
	_fit()


func _fit() -> void:
	var needed := _content.get_combined_minimum_size()
	_content.size = needed
	custom_minimum_size = Vector2(HudSize.px(WIDTH), needed.y + HudSize.px(PAD.y) * 2.0)


func _box(fill: Color, line: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.draw_center = fill.a > 0.0
	box.border_color = line
	box.set_border_width_all(1 if line.a > 0.0 else 0)
	box.set_corner_radius_all(roundi(HudSize.px(RADIUS)))
	return box
