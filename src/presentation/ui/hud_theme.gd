class_name HudTheme
extends RefCounted
## Godot's stock controls (labels, buttons, pickers, number fields, check boxes) in the HUD v4
## colours and font, for the developer panels: the arena, the debug panels of the staff map. The
## game's own HUD is built from the Hud* parts.

const FONT_SIZE := 12


static func build() -> Theme:
	var theme := Theme.new()
	theme.default_font = HudFonts.regular()
	theme.default_font_size = FONT_SIZE
	theme.set_color(&"font_color", &"Label", HudColors.ICE)
	var clear := Color(0, 0, 0, 0)
	for kind: StringName in [&"Button", &"OptionButton", &"LineEdit"]:
		theme.set_stylebox(&"normal", kind, _box(clear, HudColors.LINE))
		theme.set_stylebox(&"read_only", kind, _box(clear, HudColors.LINE))
		theme.set_stylebox(&"hover", kind, _box(HudColors.CHOSEN, HudColors.LINE))
		theme.set_stylebox(&"pressed", kind, _box(HudColors.CHOSEN, HudColors.LINE))
		theme.set_stylebox(&"disabled", kind, _box(clear, Color(HudColors.LINE, 0.2)))
		theme.set_stylebox(&"focus", kind, _box(clear, HudColors.ICE))
		theme.set_color(&"font_color", kind, HudColors.ICE)
		theme.set_color(&"font_disabled_color", kind, Color(HudColors.SOFT, 0.45))
	theme.set_color(&"font_color", &"CheckBox", HudColors.ICE)
	return theme


static func _box(fill: Color, line: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.draw_center = fill.a > 0.0
	box.border_color = line
	box.set_border_width_all(1)
	box.set_corner_radius_all(roundi(HudButton.RADIUS))
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 3
	box.content_margin_bottom = 3
	return box
