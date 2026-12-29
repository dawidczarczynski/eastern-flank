class_name HudLabel
extends Label
## Text of the HUD v4 look that may wrap to several lines (HudMapText is one line): dark outline,
## no panel. The text is set verbatim, translated by the caller.

const LINE_GAP := 2.0

## Font size and wrap width in design pixels; a width of 0 keeps the text on one line.
var font_size: int
var bold: bool
var wrap_width: float
## Off for text on a panel.
var outlined := true


func _init(
	words := "", size_100 := 12, ink := HudColors.ICE, is_bold := false, width_100 := 0.0
) -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	text = words
	font_size = size_100
	bold = is_bold
	wrap_width = width_100
	if wrap_width > 0.0:
		autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	set_ink(ink)
	add_theme_color_override(&"font_outline_color", HudColors.TEXT_OUTLINE)
	HudSize.track(self)


## Text without the outline, for a window or a card.
static func plain(
	words := "", size_100 := 12, ink := HudColors.ICE, is_bold := false, width_100 := 0.0
) -> HudLabel:
	var label := HudLabel.new(words, size_100, ink, is_bold, width_100)
	label.outlined = false
	label.apply_hud_size()
	return label


func set_ink(ink: Color) -> void:
	add_theme_color_override(&"font_color", ink)


func apply_hud_size() -> void:
	add_theme_font_override(&"font", HudPaint.font(bold))
	add_theme_font_size_override(&"font_size", HudSize.font_px(font_size))
	var outline := maxi(1, roundi(HudSize.px(HudPaint.OUTLINE))) if outlined else 0
	add_theme_constant_override(&"outline_size", outline)
	add_theme_constant_override(&"line_spacing", roundi(HudSize.px(LINE_GAP)))
	if wrap_width > 0.0:
		custom_minimum_size.x = HudSize.px(wrap_width)
