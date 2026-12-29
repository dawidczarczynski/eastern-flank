class_name HudMapText
extends Control
## One line of HUD v4 text that stands directly on the map: dark outline, no panel.

var text := "":
	set(value):
		text = value
		apply_hud_size()
var font_size := 12:
	set(value):
		font_size = value
		apply_hud_size()
var bold := false:
	set(value):
		bold = value
		apply_hud_size()
## Off for text on a filled surface such as the ribbon.
var outlined := true:
	set(value):
		outlined = value
		queue_redraw()
var color := HudColors.ICE:
	set(value):
		color = value
		queue_redraw()


func _init(words := "", size_100 := 12, ink := HudColors.ICE, is_bold := false) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	text = words
	font_size = size_100
	color = ink
	bold = is_bold
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = Vector2(
		ceilf(HudPaint.text_width(text, font_size, bold)),
		ceilf(HudPaint.font(bold).get_height(HudSize.font_px(font_size)))
	)
	queue_redraw()


func _draw() -> void:
	var baseline := HudPaint.centred_baseline(size.y * 0.5, font_size, bold)
	HudPaint.text(
		self, Vector2(0.0, baseline), text, font_size, color, bold, HudPaint.Align.LEFT, outlined
	)
