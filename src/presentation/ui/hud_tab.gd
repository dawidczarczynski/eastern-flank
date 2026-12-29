class_name HudTab
extends Button
## A tab at the left end of the HUD v4 ribbon (Forces, Strikes, Politics): plain text, the chosen
## one on an ice fill. The owner sets `button_pressed`; a press only reports.

const HEIGHT := 19.0
const FONT_SIZE := 11


func _init(label := "") -> void:
	text = label
	toggle_mode = true
	action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	focus_mode = Control.FOCUS_NONE
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size.y = HudSize.px(HEIGHT)
	add_theme_font_override(&"font", HudFonts.regular())
	add_theme_font_size_override(&"font_size", HudSize.font_px(FONT_SIZE))
	_state(&"normal", Color(0, 0, 0, 0), HudColors.SOFT)
	_state(&"hover", HudColors.CHOSEN, HudColors.ICE)
	_state(&"pressed", HudColors.ICE, HudColors.INK)
	_state(&"hover_pressed", HudColors.ICE, HudColors.INK)
	_state(&"disabled", Color(0, 0, 0, 0), Color(HudColors.SOFT, HudButton.DISABLED_ALPHA))


func _state(state: StringName, fill: Color, ink: Color) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.draw_center = fill.a > 0.0
	box.set_corner_radius_all(roundi(HudSize.px(HudButton.RADIUS)))
	box.content_margin_left = HudSize.px(6.0)
	box.content_margin_right = HudSize.px(8.0)
	box.content_margin_top = 0.0
	box.content_margin_bottom = 0.0
	add_theme_stylebox_override(state, box)
	var color_name := &"font_color" if state == &"normal" else StringName("font_%s_color" % state)
	add_theme_color_override(color_name, ink)
