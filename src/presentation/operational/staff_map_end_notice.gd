class_name StaffMapEndNotice
extends HudScreen
## The end of the campaign (TASK-115 / 140 / 107b, HUD v4: TASK-346k, docs/design/hud_v4/
## screens.html endCampaign()): Victory, Defeat or Draw with the reason, the points of both sides
## and what the war was. "Look at the map" puts it aside; the owner brings it back. After a nuclear
## attack the map goes grey, then black (assets/shaders/nuclear_fade), and only a pictogram, two
## lines and the way to the main menu stay.

signal menu_pressed
signal aside_pressed

const WIDTH := 420.0
const BRIGHTNESS := 0.26
const NUMBER_WIDTH := 76.0

const GRAY_END := 2.0
const DARK_START := 1.0
const DARK_END := 3.5
const FRAME_AT := 3.2
const FRAME_FADE := 1.0

var menu := HudButton.new("", HudButton.Kind.MAIN)
var aside := HudButton.new()
var _title := HudLabel.new("", 26, Color.WHITE, true)
var _lines: Array[HudLabel] = []  # the reason, then what the war was
var _table := VBoxContainer.new()
var _buttons := HBoxContainer.new()
var _dim := ColorRect.new()
var _picture := StaffMapNuclearPictogram.new()
var _time := 0.0
var _playing := false
var _nuclear := false


func _init() -> void:
	super(WIDTH, BRIGHTNESS)
	name = "EndNotice"
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var look := ShaderMaterial.new()
	look.shader = preload("res://assets/shaders/nuclear_fade.gdshader")
	_dim.material = look
	add_child(_dim)
	move_child(_dim, 1)
	_picture.colour = HudColors.RUSSIA
	_picture.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(_picture)
	body.add_child(_title)
	for i in 2:
		_lines.append(HudLabel.new("", 12, HudColors.ICE))
	body.add_child(_lines[0])
	_table.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_table.add_theme_constant_override(&"separation", 0)
	body.add_child(_table)
	body.add_child(_lines[1])
	for label: HudLabel in [_title, _lines[0], _lines[1]]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	HudButton.stack_calls(footer, [menu], _buttons)
	menu.name = "MainMenu"
	menu.pressed.connect(_answer.bind(menu_pressed))
	aside.name = "LookAtTheMap"
	aside.pressed.connect(_answer.bind(aside_pressed))
	for button: HudButton in [menu, aside]:
		button.focus_mode = Control.FOCUS_NONE
	_buttons.add_child(aside)
	set_process(false)
	HudSize.track(self)


func apply_hud_size() -> void:
	body.add_theme_constant_override(&"separation", roundi(HudSize.px(8.0)))
	_buttons.add_theme_constant_override(&"separation", roundi(HudSize.px(6.0)))
	footer.add_theme_constant_override(&"separation", roundi(HudSize.px(8.0)))
	for label: Label in _table.find_children("Number*", "Label", true, false):
		label.custom_minimum_size.x = HudSize.px(NUMBER_WIDTH)
	place()


## The end after a nuclear attack; `lines` = StaffMapEscalation.end_lines.
func present_nuclear(headline: String, lines: Array[String]) -> void:
	_nuclear = true
	_set_words(headline, lines)
	_lines[1].set_ink(HudColors.WARN_TEXT)
	if not _playing:
		seek(FRAME_AT + FRAME_FADE)
	_show_parts()


## The end of a scored campaign; `rows` = StaffMapEndModel.table_rows, `enemy_nato` for the colour
## of the second column.
func present_result(
	headline: String, lines: Array[String], rows: Array[PackedStringArray], enemy_nato: bool
) -> void:
	_nuclear = false
	_playing = false
	set_process(false)
	_set_words(headline, lines)
	_lines[1].set_ink(HudColors.ICE)
	for child in _table.get_children():
		_table.remove_child(child)
		child.queue_free()
	for i in rows.size():
		var last := i == rows.size() - 1
		if i > 0:
			_table.add_child(_rule())
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_table.add_child(line)
		for column in 3:
			var ink := HudColors.SOFT if column == 0 and not last else Color.WHITE
			if i == 0 and column == 2:
				ink = HudColors.side(enemy_nato)
			var cell := HudLabel.new(rows[i][column], 14 if last else 12, ink, last or i == 0)
			if column == 0:
				cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			else:
				cell.name = "Number"
				cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			line.add_child(cell, true)
	modulate_parts(1.0)
	apply_hud_size()
	_show_parts()


func is_nuclear() -> bool:
	return _nuclear


func modulate_parts(alpha: float) -> void:
	_scroll.modulate.a = alpha
	footer.modulate.a = alpha


## Plays the fade from the start: grey, black, then the words (a resumed operation skips it).
func play() -> void:
	_playing = true
	seek(0.0)
	set_process(true)


func _process(delta: float) -> void:
	seek(_time + delta)


## The end as it looks `time` seconds after the start (a pure function of the time).
func seek(time: float) -> void:
	_time = time
	var look := _dim.material as ShaderMaterial
	look.set_shader_parameter(&"gray", smoothstep(0.0, GRAY_END, time))
	look.set_shader_parameter(&"dark", smoothstep(DARK_START, DARK_END, time))
	modulate_parts(clampf((time - FRAME_AT) / FRAME_FADE, 0.0, 1.0))
	if _playing and time >= FRAME_AT + FRAME_FADE:
		_playing = false
		set_process(false)


func title_text() -> String:
	return _title.text


func line_text(index: int) -> String:
	return _lines[index].text


func table_cell_texts() -> Array[String]:
	var found: Array[String] = []
	for cell: Label in _table.find_children("*", "Label", true, false):
		found.append(cell.text)
	return found


func press_menu() -> void:
	menu.pressed.emit()


func press_aside() -> void:
	aside.pressed.emit()


func _set_words(headline: String, lines: Array[String]) -> void:
	_title.text = headline
	for i in _lines.size():
		_lines[i].text = lines[i]
	menu.text = tr("Main menu")
	aside.text = tr("Look at the map")
	aside.tooltip_text = tr("Key %s") % "Esc"


func _show_parts() -> void:
	_dim.visible = _nuclear
	(get_node(^"Backdrop") as Control).visible = not _nuclear
	_picture.visible = _nuclear
	_table.visible = not _nuclear
	aside.visible = not _nuclear
	appear()


## The words are not to be answered while they are not there yet.
func _answer(answer: Signal) -> void:
	if hears() and not _playing:
		answer.emit()


func _rule() -> ColorRect:
	var rule := ColorRect.new()
	rule.color = HudColors.LINE
	rule.custom_minimum_size.y = 1.0
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rule
