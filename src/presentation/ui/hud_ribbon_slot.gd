class_name HudRibbonSlot
extends BaseButton
## One unit in the HUD v4 ribbon: its drawing standing on the ribbon's line, name and strength dots
## under it. Drawings keep their true proportions to each other (pixels per metre); the selected
## one (button_pressed) grows. `spent` = has acted (pale drawing), disabled = can not be chosen.

const SCALE := 7.2  # px per metre
const SCALE_SELECTED := 11.5
const MAX_HEIGHT := 54.0
const MIN_WIDTH := 88.0
const PAD := 9.0
const CAPTION_Y := 69.0  # middle of the name line
const FONT_SIZE := 11
const DOTS_GAP := 6.0
const SPENT_ALPHA := 0.38
const DISABLED_ALPHA := 0.45

var drawing: Texture2D
var metres := Vector2(8, 3)  # length and height of what the drawing shows
var caption := ""
var strength := 0
var strength_max := 0
## Devtools page only: &"hover" or &"focus" is drawn without the mouse or keyboard.
var pose: StringName = &"":
	set(value):
		pose = value
		queue_redraw()
var spent := false:
	set(value):
		spent = value
		queue_redraw()


func _init(name_text := "", picture: Texture2D = null, size_m := Vector2(8, 3)) -> void:
	caption = name_text
	drawing = picture
	metres = size_m
	toggle_mode = true
	size_flags_vertical = Control.SIZE_FILL
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	toggled.connect(func(_on: bool) -> void: apply_hud_size())
	HudSize.track(self)


func set_strength(filled: int, total: int) -> void:
	strength = filled
	strength_max = total
	apply_hud_size()


## Size of the drawing in design pixels.
func drawing_size() -> Vector2:
	var k := SCALE_SELECTED if button_pressed else SCALE
	return metres * minf(k, MAX_HEIGHT / maxf(metres.y, 0.1))


func apply_hud_size() -> void:
	var text := HudPaint.text_width(caption, FONT_SIZE, true)
	if strength_max > 0:
		text += HudSize.px(DOTS_GAP) + HudPaint.dots_width(strength_max)
	var inner := maxf(HudSize.px(maxf(drawing_size().x, MIN_WIDTH)), text)
	custom_minimum_size = Vector2(
		ceilf(inner + HudSize.px(PAD) * 2.0), HudSize.px(HudRibbon.HEIGHT)
	)
	queue_redraw()


func _draw() -> void:
	var selected := button_pressed
	self_modulate.a = DISABLED_ALPHA if disabled else 1.0
	if selected or ((is_hovered() or pose == &"hover") and not disabled):
		_draw_glow(HudColors.CHOSEN if selected else Color(HudColors.CHOSEN, 0.22))
	var left := HudSize.px(PAD)
	if drawing != null:
		var box := drawing_size() * HudSize.factor()
		var at := Vector2(left, HudSize.px(HudRibbon.LINE_Y) - box.y)
		var alpha := SPENT_ALPHA if spent and not selected else 1.0
		draw_texture_rect(drawing, Rect2(at, box), false, Color(1, 1, 1, alpha))
	var ink := HudColors.ICE if selected else HudColors.SOFT
	var middle := HudSize.px(CAPTION_Y)
	var baseline := HudPaint.centred_baseline(middle, FONT_SIZE, selected)
	HudPaint.text(
		self, Vector2(left, baseline), caption, FONT_SIZE, ink, selected, HudPaint.Align.LEFT, false
	)
	left += HudPaint.text_width(caption, FONT_SIZE, selected) + HudSize.px(DOTS_GAP)
	HudPaint.dots(
		self, Vector2(left, middle), strength, strength_max, HudColors.ICE, HudColors.SOFT
	)
	if has_focus() or pose == &"focus":
		draw_rect(Rect2(Vector2.ZERO, size).grow(-2.5), HudColors.ICE, false, 1.0)


## Light rising from the bottom edge.
func _draw_glow(color: Color) -> void:
	var clear := Color(color, 0.0)
	draw_polygon(
		PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]),
		PackedColorArray([clear, clear, color, color])
	)
