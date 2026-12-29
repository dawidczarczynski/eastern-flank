class_name StaffMapCloseButton
extends Button
## The X of a strike window (TASK-097b): a flat 32 px square with the glyph ✕ (mono 700 18) at the
## top-right of a frame, 12 px from the right edge, flush with the top (the chamfer stays clear).
## `attach` puts it on a FramedPanel without the panel's margin layout stretching it: the button
## lives under a Node2D holder (containers only lay out Controls) and follows the panel's size.

const SIZE := 32.0
const RIGHT := 12.0
const TOP := 0.0
const GLASS_SIZE := 24.0  # HUD v4, design px
const GLASS_INSET := 6.0

var _glass := false


func _init() -> void:
	name = "Close"
	text = "✕"
	flat = true
	focus_mode = Control.FOCUS_NONE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	custom_minimum_size = Vector2(SIZE, SIZE)
	size = Vector2(SIZE, SIZE)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_theme_font_override(&"font", HudTheme.mono(700, 0))
	add_theme_font_size_override(&"font_size", 18)
	add_theme_color_override(&"font_color", UiPalette.HUD_MUTED)
	add_theme_color_override(&"font_hover_color", UiPalette.AMBER)
	add_theme_color_override(&"font_pressed_color", UiPalette.AMBER)


## Creates the button, adds it to `panel` and keeps it at the top-right corner.
static func attach(panel: FramedPanel) -> StaffMapCloseButton:
	var holder := Node2D.new()
	holder.name = "CloseHolder"
	panel.add_child(holder)
	var button := StaffMapCloseButton.new()
	holder.add_child(button)
	panel.resized.connect(func() -> void: button.place(panel.size))
	panel.tab_right_inset = SIZE + 6.0
	button.place(panel.size)
	return button


## The ✕ of a HUD v4 window.
func use_glass() -> void:
	_glass = true
	add_theme_color_override(&"font_color", HudColors.SOFT)
	add_theme_color_override(&"font_hover_color", Color.WHITE)
	add_theme_color_override(&"font_pressed_color", Color.WHITE)
	HudSize.track(self)


func apply_hud_size() -> void:
	add_theme_font_override(&"font", HudPaint.font(false))
	add_theme_font_size_override(&"font_size", HudSize.font_px(20))
	for box: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		add_theme_stylebox_override(box, StyleBoxEmpty.new())
	custom_minimum_size = Vector2.ONE * HudSize.px(GLASS_SIZE)
	size = custom_minimum_size


func place(panel_size: Vector2) -> void:
	if _glass:
		var inset := HudSize.px(GLASS_INSET)
		position = Vector2(panel_size.x - inset - size.x, inset - HudSize.px(4.0))
		return
	position = Vector2(panel_size.x - RIGHT - SIZE, TOP)
