class_name StaffMapCloseButton
extends Button
## The ✕ of a window. `attach` puts it at the top-right corner of a HudPanel without the panel's
## margin layout stretching it: the button lives under a Node2D holder (containers only lay out
## Controls) and follows the panel's size.

const SIZE := 24.0  # design px
const INSET := 6.0


func _init() -> void:
	name = "Close"
	text = "✕"
	flat = true
	focus_mode = Control.FOCUS_NONE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_theme_color_override(&"font_color", HudColors.SOFT)
	add_theme_color_override(&"font_hover_color", Color.WHITE)
	add_theme_color_override(&"font_pressed_color", Color.WHITE)
	for box: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		add_theme_stylebox_override(box, StyleBoxEmpty.new())
	HudSize.track(self)


## Creates the button, adds it to `panel` and keeps it at the top-right corner.
static func attach(panel: HudPanel) -> StaffMapCloseButton:
	var holder := Node2D.new()
	holder.name = "CloseHolder"
	panel.add_child(holder)
	var button := StaffMapCloseButton.new()
	holder.add_child(button)
	panel.resized.connect(func() -> void: button.place(panel.size))
	button.place(panel.size)
	return button


func apply_hud_size() -> void:
	add_theme_font_override(&"font", HudPaint.font(false))
	add_theme_font_size_override(&"font_size", HudSize.font_px(20))
	custom_minimum_size = Vector2.ONE * HudSize.px(SIZE)
	size = custom_minimum_size


func place(panel_size: Vector2) -> void:
	var inset := HudSize.px(INSET)
	position = Vector2(panel_size.x - inset - size.x, inset - HudSize.px(4.0))
