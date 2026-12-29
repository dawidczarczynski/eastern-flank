class_name StaffMapForceSlot
extends HudRibbonSlot
## One formation in the Forces tab (HUD v4, TASK-346g): up to three of its unit types one behind
## the other; chosen, the types stand side by side with a drawing per company. Name and strength
## dots under the line as in every ribbon slot.

const STACK_STEP := Vector2(9, 8)
const STACK_SCALE := 6.6
const SHOWN_TYPES := 3
const GROUP_SCALE := 9.2
const GROUP_GAP := 12.0
const BACK_ALPHA := 0.55

var formation_id: StringName
var _groups: Array[Dictionary] = []  # StaffMapForcesModel.groups
var _pictures: Array[TextureRect] = []
var _alphas := PackedFloat32Array()


## Shows `formation` of a NATO or Russian side.
func show_formation(formation: Formation, is_nato: bool) -> void:
	formation_id = formation.id
	nato = is_nato
	caption = StaffMapForcesModel.short_name(formation)
	var groups := StaffMapForcesModel.groups(formation)
	if groups != _groups:
		_groups = groups
	spent = formation.order != null
	set_strength(
		StaffMapFormations.lit_segments(formation.strength(), formation.max_strength()),
		StaffMapFormations.SEGMENTS
	)


func apply_hud_size() -> void:
	for picture in _pictures:
		remove_child(picture)
		picture.queue_free()
	_pictures.clear()
	_alphas.clear()
	var width := _stand_side_by_side() if button_pressed else _stack()
	var text := HudPaint.text_width(caption, FONT_SIZE, true)
	if strength_max > 0:
		text += HudSize.px(DOTS_GAP) + HudPaint.dots_width(strength_max)
	custom_minimum_size = Vector2(
		ceilf(maxf(maxf(HudSize.px(width), HudSize.px(MIN_WIDTH)), text) + HudSize.px(PAD) * 2.0),
		HudSize.px(HudRibbon.HEIGHT)
	)
	queue_redraw()


## One drawing per type, the first in front. Returns the width in design pixels.
func _stack() -> float:
	var types := mini(_groups.size(), SHOWN_TYPES)
	var width := 0.0
	for back in range(types - 1, -1, -1):
		var size_px := _drawing_size(_groups[back]["unit"], STACK_SCALE, STACK_STEP.y * back)
		var at := Vector2((types - 1 - back) * STACK_STEP.x, -back * STACK_STEP.y)
		_add_picture(_groups[back]["unit"], at, size_px, 1.0 if back == 0 else BACK_ALPHA)
		width = maxf(width, at.x + size_px.x)
	return width


## The types side by side, as many drawings as companies left (at most MAX_COPIES each).
func _stand_side_by_side() -> float:
	var x := 0.0
	for group in _groups:
		var drawn := clampi(int(group["companies"]), 0, MAX_COPIES)
		if drawn == 0:
			continue
		var size_px := _drawing_size(group["unit"], GROUP_SCALE, COPY_STEP.y * (drawn - 1))
		for i in drawn:
			var behind := drawn - 1 - i
			var at := Vector2(x + i * COPY_STEP.x, -behind * COPY_STEP.y)
			_add_picture(group["unit"], at, size_px, 1.0 if behind == 0 else COPY_ALPHA)
		x += size_px.x + (drawn - 1) * COPY_STEP.x + GROUP_GAP
	return x - GROUP_GAP


func _drawing_size(unit: StringName, k: float, taken: float) -> Vector2:
	var real := UnitDrawings.metres(unit)
	if UnitDrawings.is_squad(unit):
		k *= SQUAD_ENLARGED
	return real * minf(k, (MAX_HEIGHT - taken) / maxf(real.y, 0.1))


## `at` = the lower left corner on the ribbon's line, design pixels.
func _add_picture(unit: StringName, at: Vector2, size_px: Vector2, alpha: float) -> void:
	var picture := TextureRect.new()
	picture.texture = UnitDrawings.texture(unit)
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.material = UnitDrawings.material(nato)
	picture.size = size_px * HudSize.factor()
	picture.position = (Vector2(PAD, HudRibbon.LINE_Y - size_px.y) + at) * HudSize.factor()
	add_child(picture)
	_pictures.append(picture)
	_alphas.append(alpha)


func _draw() -> void:
	super()
	var shade := SPENT_ALPHA if spent and not button_pressed else 1.0
	for i in _pictures.size():
		_pictures[i].modulate.a = _alphas[i] * shade
