class_name HudRow
extends HBoxContainer
## One line of a HUD v4 window or card: a soft caption at the left, a bold value at the right.

const HEIGHT := 22.0
const GAP := 14.0

var caption := HudLabel.plain("", 12, HudColors.SOFT)
var value := HudLabel.plain("", 12, HudColors.ICE, true)


func _init(words := "", bold_words := "") -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.text = words
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.name = "Value"
	value.text = bold_words
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(caption)
	add_child(value)
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size.y = HudSize.px(HEIGHT)
	add_theme_constant_override(&"separation", roundi(HudSize.px(GAP)))
