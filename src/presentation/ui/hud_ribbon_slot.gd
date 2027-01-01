class_name HudRibbonSlot
extends BaseButton
## One unit in the HUD v4 ribbon: its drawing standing on the ribbon's line, name and strength dots
## under it. Drawings keep their true proportions to each other (pixels per metre); the selected
## one (button_pressed) grows. `spent` = has acted (pale drawing), disabled = can not be chosen.

const SCALE := 7.2  # px per metre
const SCALE_SELECTED := 11.5
## Infantry is drawn larger than true to scale and in the middle of its slot, else it is too small.
const SQUAD_ENLARGED := 2.0
const MAX_HEIGHT := 54.0
const MIN_WIDTH := 88.0
const PAD := 9.0
const CAPTION_Y := 69.0  # middle of the name line
## The same for a name with a second line under it.
const TWO_LINES_Y := Vector2(66, 79)
const FONT_SIZE := 11
const DOTS_GAP := 6.0
const SPENT_ALPHA := 0.38
const DISABLED_ALPHA := 0.45
## A row of the same drawing, one behind the other: step to the right and up, the ones behind pale.
const COPY_STEP := Vector2(11, 7)
const COPY_ALPHA := 0.6
const MAX_COPIES := 3

var drawing: Texture2D
## Side of the unit: the drawing is blue for NATO, red for Russia.
var nato := true:
	set(value):
		nato = value
		_picture.material = UnitDrawings.material(nato)
		for picture in _behind:
			picture.material = _picture.material
var metres := Vector2(8, 3)  # length and height of what the drawing shows
var caption := ""
## Under the name ("2nd platoon"); "" = one line. Set before set_strength, which lays out.
var second := ""
var squad := false:
	set(value):
		squad = value
		apply_hud_size()
var strength := 0
var strength_max := 0
## Devtools page only: &"hover" or &"focus" is drawn without the mouse or keyboard.
var pose: StringName = &"":
	set(value):
		pose = value
		queue_redraw()
## How many of the unit are drawn (up to MAX_COPIES).
var copies := 1:
	set(value):
		copies = clampi(value, 1, MAX_COPIES)
		_make_copies()
		apply_hud_size()
var spent := false:
	set(value):
		spent = value
		queue_redraw()
var _picture := TextureRect.new()
var _behind: Array[TextureRect] = []


func _init(name_text := "", picture: Texture2D = null, size_m := Vector2(8, 3)) -> void:
	caption = name_text
	drawing = picture
	metres = size_m
	toggle_mode = true
	size_flags_vertical = Control.SIZE_FILL
	_picture.texture = drawing
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_picture)
	toggled.connect(func(_on: bool) -> void: apply_hud_size())
	HudSize.track(self)


## A slot with the unit's own drawing (UnitDrawings).
static func for_unit(name_text: String, unit_id: StringName, is_nato := true) -> HudRibbonSlot:
	var slot := HudRibbonSlot.new(
		name_text, UnitDrawings.texture(unit_id), UnitDrawings.metres(unit_id)
	)
	slot.nato = is_nato
	slot.squad = UnitDrawings.is_squad(unit_id)
	return slot


func set_strength(filled: int, total: int) -> void:
	strength = filled
	strength_max = total
	apply_hud_size()


## Size of the drawing in design pixels.
func drawing_size() -> Vector2:
	var k := SCALE_SELECTED if button_pressed else SCALE
	if squad:
		k *= SQUAD_ENLARGED
	var room := MAX_HEIGHT - (copies - 1) * COPY_STEP.y
	return metres * minf(k, room / maxf(metres.y, 0.1))


func apply_hud_size() -> void:
	var text := HudPaint.text_width(caption, FONT_SIZE, true)
	if strength_max > 0:
		text += HudSize.px(DOTS_GAP) + HudPaint.dots_width(strength_max)
	text = maxf(text, HudPaint.text_width(second, FONT_SIZE, true))
	var row := (copies - 1) * COPY_STEP.x
	var inner := maxf(HudSize.px(maxf(drawing_size().x + row, MIN_WIDTH)), text)
	custom_minimum_size = Vector2(
		ceilf(inner + HudSize.px(PAD) * 2.0), HudSize.px(HudRibbon.HEIGHT)
	)
	_picture.size = drawing_size() * HudSize.factor()
	_picture.position = Vector2(HudSize.px(PAD), HudSize.px(HudRibbon.LINE_Y) - _picture.size.y)
	if squad:
		_picture.position.x = roundf(
			(custom_minimum_size.x - _picture.size.x - HudSize.px(row)) * 0.5
		)
	for i in _behind.size():  # the last one stands furthest back, highest and to the left
		var back := _behind.size() - i
		_behind[i].size = _picture.size
		_behind[i].position = (
			_picture.position
			+ Vector2(HudSize.px(i * COPY_STEP.x), -HudSize.px(back * COPY_STEP.y))
		)
	_picture.position.x += HudSize.px(row)
	queue_redraw()


func _make_copies() -> void:
	for picture in _behind:
		remove_child(picture)
		picture.queue_free()
	_behind.clear()
	for i in copies - 1:
		var picture := _picture.duplicate() as TextureRect
		picture.modulate.a = COPY_ALPHA
		add_child(picture)
		move_child(picture, i)
		_behind.append(picture)


func _draw() -> void:
	var selected := button_pressed
	self_modulate.a = DISABLED_ALPHA if disabled else 1.0
	if selected or ((is_hovered() or pose == &"hover") and not disabled):
		_draw_glow(HudColors.CHOSEN if selected else Color(HudColors.CHOSEN, 0.22))
	var left := HudSize.px(PAD)
	_picture.modulate.a = self_modulate.a * (SPENT_ALPHA if spent and not selected else 1.0)
	var ink := HudColors.ICE if selected else HudColors.SOFT
	var middle := HudSize.px(CAPTION_Y if second == "" else TWO_LINES_Y.x)
	var baseline := HudPaint.centred_baseline(middle, FONT_SIZE, selected)
	HudPaint.text(
		self, Vector2(left, baseline), caption, FONT_SIZE, ink, selected, HudPaint.Align.LEFT, false
	)
	left += HudPaint.text_width(caption, FONT_SIZE, selected) + HudSize.px(DOTS_GAP)
	HudPaint.dots(
		self, Vector2(left, middle), strength, strength_max, HudColors.ICE, HudColors.SOFT
	)
	if second != "":
		var below := HudPaint.centred_baseline(HudSize.px(TWO_LINES_Y.y), FONT_SIZE, selected)
		var at := Vector2(HudSize.px(PAD), below)
		HudPaint.text(self, at, second, FONT_SIZE, ink, selected, HudPaint.Align.LEFT, false)
	if has_focus() or pose == &"focus":
		draw_rect(Rect2(Vector2.ZERO, size).grow(-2.5), HudColors.ICE, false, 1.0)


## Light rising from the bottom edge.
func _draw_glow(color: Color) -> void:
	var clear := Color(color, 0.0)
	draw_polygon(
		PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]),
		PackedColorArray([clear, clear, color, color])
	)
