class_name HudRowButton
extends Button
## A line of a HUD v4 window that can be clicked: words at the left, a small key beside them and a
## state word at the right. `lit` = the state is on. MENU rows are higher and turn ice when pointed
## at (the pause panel); the others get the blue fill.

const HEIGHT := 22.0
const MENU_HEIGHT := 28.0
const OFF_INK := Color("#7f9dba")
const GAP := 8.0
const INSET := 10.0

var words := HudLabel.plain("", 12, HudColors.SOFT)
var key := HudLabel.plain("", 10, HudColors.SOFT)
var state := HudLabel.plain("", 12, HudColors.ICE, true)
## A MENU row whose page is open keeps the ice fill.
var held := false:
	set(value):
		held = value
		if _menu:
			apply_hud_size()
			_ink_menu(
				HudColors.INK if held else HudColors.ICE, HudColors.INK if held else HudColors.SOFT
			)
var _menu: bool
var _on_text := ""
var _off_text := ""
var _line := HBoxContainer.new()


func _init(label := "", key_text := "", menu := false) -> void:
	_menu = menu
	focus_mode = Control.FOCUS_NONE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	words.text = label
	key.text = key_text
	state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if menu:
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.font_size = 13
		words.set_ink(HudColors.ICE)
		mouse_entered.connect(_ink_menu.bind(HudColors.INK, HudColors.INK))
		mouse_exited.connect(_on_left)
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_line)
	_line.add_child(words)
	_line.add_child(key)
	state.visible = not menu
	_line.add_child(state)
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size.y = HudSize.px(MENU_HEIGHT if _menu else HEIGHT)
	var inset := HudSize.px(INSET) if _menu else 0.0
	_line.offset_left = inset
	_line.offset_right = -inset
	_line.add_theme_constant_override(&"separation", roundi(HudSize.px(GAP)))
	var clear := StyleBoxEmpty.new()
	var pointed := StyleBoxFlat.new()
	pointed.bg_color = HudColors.ICE if _menu else HudColors.CHOSEN
	pointed.set_corner_radius_all(roundi(HudSize.px(HudButton.RADIUS)))
	if not _menu:
		pointed.expand_margin_left = HudSize.px(4.0)
		pointed.expand_margin_right = HudSize.px(4.0)
	for box: StringName in [&"normal", &"focus", &"disabled"]:
		add_theme_stylebox_override(box, pointed if held else clear)
	for box: StringName in [&"hover", &"pressed", &"hover_pressed"]:
		add_theme_stylebox_override(box, pointed)


## The words of the state when it is on and off.
func set_state_words(on_text: String, off_text: String) -> void:
	_on_text = on_text
	_off_text = off_text
	set_on(false)


## Shows the state without emitting anything.
func set_on(on: bool) -> void:
	state.text = _on_text if on else _off_text
	state.bold = on
	state.apply_hud_size()
	state.set_ink(HudColors.ICE if on else OFF_INK)


func state_text() -> String:
	return state.text


func _on_left() -> void:
	if not held:
		_ink_menu(HudColors.ICE, HudColors.SOFT)


func _ink_menu(ink: Color, key_ink: Color) -> void:
	words.set_ink(ink)
	key.set_ink(key_ink)
