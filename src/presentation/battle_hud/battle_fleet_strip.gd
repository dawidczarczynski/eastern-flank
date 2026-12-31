class_name BattleFleetStrip
extends Control
## One side's units on the result screen (TASK-346f): a drawing per type standing on a line, up to
## MAX_COPIES of it one behind the other with the lost ones pale, and "n of m" with the type's name
## under it. The enemy's strip is mirrored and starts at the right.

const HEIGHT := 112.0
const LABELS := 34.0
const STEP := Vector2(11, 7)
const GAP := 8.0
const MIN_COLUMN := 62.0
const MOST_PX_PER_METRE := 9.0
const MAX_COPIES := 4
const COPY_ALPHA := 0.6
const LOST_ALPHA := 0.17
const FONT_SIZE := 11
const OF_TEXT := "%d of %d"

## Off: only the drawings, without "n of m" and the names (the battle begins).
var labelled := true:
	set(value):
		labelled = value
		apply_hud_size()
var _types: Array = []  # {"type", "total", "left"}
var _nato := true
var _mirrored := false
var _shrink := 1.0
var _columns: Array[Vector2] = []  # left and width of each type, filled by _lay_out


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudSize.track(self)
	resized.connect(_lay_out)


func apply_hud_size() -> void:
	custom_minimum_size.y = (HEIGHT + (LABELS if labelled else 1.0)) * HudSize.factor() * _shrink
	_lay_out()


func shrink() -> float:
	return _shrink


func set_shrink(shrink: float) -> void:
	_shrink = shrink
	apply_hud_size()


func show_types(types: Array, nato: bool, mirrored: bool) -> void:
	_types = types
	_nato = nato
	_mirrored = mirrored
	_lay_out()


## How many drawings stand for `total` units and how many of them are pale: a type with losses
## shows at least one pale drawing, one with units left at least one solid.
static func copies(total: int, left: int) -> Vector2i:
	var drawn := mini(total, MAX_COPIES)
	var pale := roundi(drawn * (total - left) / float(maxi(total, 1)))
	if left < total:
		pale = maxi(pale, 1)
	if left > 0:
		pale = mini(pale, drawn - 1)
	return Vector2i(drawn, pale)


func words_of(index: int) -> String:
	return tr(OF_TEXT) % [_types[index]["left"], _types[index]["total"]]


func _lay_out() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_columns.clear()
	if _types.is_empty() or size.x <= 0.0:
		return
	var k := HudSize.factor() * _shrink
	var metres := 0.0
	var fixed := GAP * (_types.size() - 1) * k
	var sizes: Array[Vector2] = []
	var tallest := MOST_PX_PER_METRE
	for data: Dictionary in _types:
		var one := UnitDrawings.metres(data["type"])
		if UnitDrawings.is_squad(data["type"]):
			one *= HudRibbonSlot.SQUAD_ENLARGED
		var drawn := copies(data["total"], data["left"]).x
		sizes.append(one)
		metres += one.x
		fixed += (drawn - 1) * STEP.x * k
		tallest = minf(tallest, (HEIGHT - (drawn - 1) * STEP.y) / maxf(one.y, 0.1))
	var scale_px := minf(tallest * k, maxf(size.x - fixed, 0.0) / maxf(metres, 0.1))
	var widths: Array[float] = []
	var sum := GAP * (_types.size() - 1) * k
	for i in _types.size():
		var drawn := copies(_types[i]["total"], _types[i]["left"]).x
		var drawing := sizes[i].x * scale_px + (drawn - 1) * STEP.x * k
		var text := maxf(_text_width(words_of(i), true), _text_width(_name_of(i), false))
		widths.append(maxf(maxf(drawing, text), MIN_COLUMN * k) if labelled else drawing)
		sum += widths[i]
	# Columns wider than the strip give the room back evenly (the words may then touch).
	var squeeze := minf(1.0, size.x / maxf(sum, 1.0))
	var at := 0.0
	for i in _types.size():
		var width := widths[i] * squeeze
		var left := size.x - at - width if _mirrored else at
		_columns.append(Vector2(left, width))
		_add_drawings(i, sizes[i] * scale_px, left, width, k)
		at += width + GAP * k * squeeze
	queue_redraw()


func _add_drawings(index: int, one: Vector2, left: float, width: float, k: float) -> void:
	var data: Dictionary = _types[index]
	var count := copies(data["total"], data["left"])
	var row := one.x + (count.x - 1) * STEP.x * k
	var start := left + width - row if _mirrored else left
	for i in count.x:  # the first is furthest back
		var picture := TextureRect.new()
		picture.texture = UnitDrawings.texture(data["type"])
		picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		picture.material = UnitDrawings.material(_nato)
		picture.flip_h = _mirrored
		picture.size = one
		var step := i if not _mirrored else count.x - 1 - i
		picture.position = Vector2(
			start + step * STEP.x * k, HEIGHT * k - one.y - (count.x - 1 - i) * STEP.y * k
		)
		picture.modulate.a = (
			LOST_ALPHA if i < count.y else (1.0 if i == count.x - 1 else COPY_ALPHA)
		)
		picture.set_meta(&"lost", i < count.y)
		add_child(picture)


func _name_of(index: int) -> String:
	return UnitDrawings.short_name(_types[index]["type"])


func _text_width(words: String, bold: bool) -> float:
	var size_px := roundi(FONT_SIZE * HudSize.factor() * _shrink)
	return HudPaint.font(bold).get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x


func _draw() -> void:
	var k := HudSize.factor() * _shrink
	draw_rect(Rect2(0.0, HEIGHT * k, size.x, 1.0), HudColors.LINE)
	if not labelled:
		return
	var size_px := roundi(FONT_SIZE * k)
	for i in _columns.size():
		for line in 2:
			var bold := line == 0
			var text := words_of(i) if bold else _name_of(i)
			var x := _columns[i].x
			if _mirrored:
				x += _columns[i].y - _text_width(text, bold)
			var at := Vector2(x, (HEIGHT + 15.0 + 14.0 * line) * k)
			var face := HudPaint.font(bold)
			draw_string_outline(
				face, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, 3, HudColors.TEXT_OUTLINE
			)
			draw_string(
				face,
				at,
				text,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				size_px,
				Color.WHITE if bold else HudColors.SOFT
			)
