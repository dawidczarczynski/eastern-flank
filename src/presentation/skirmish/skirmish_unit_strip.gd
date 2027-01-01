class_name SkirmishUnitStrip
extends Control
## What a brigade is made of, in one line: a small drawing of each detachment type with its number
## of units under it. Ignores the mouse; the drawings shrink when there is little room.

const GAP := 10.0

var counts: Dictionary = {}  # detachment id -> units
var nato := true
## Height of the drawings, design pixels; each may be as wide as `slot`.
var drawing_height: float
var slot: float
## With the unit's name beside the number ("16 Abrams"), else "× 16".
var named: bool
## Dark drawings and words, for a chosen (ice) row.
var inked := false:
	set(value):
		inked = value
		_lay_out()
var _pictures: Array[BrigadeDrawing] = []


func _init(height_100: float, slot_100: float, with_names: bool) -> void:
	drawing_height = height_100
	slot = slot_100
	named = with_names
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(_lay_out)
	HudSize.track(self)


func show_counts(units: Dictionary, is_nato: bool) -> void:
	counts = units
	nato = is_nato
	for picture in _pictures:
		remove_child(picture)
		picture.queue_free()
	_pictures.clear()
	for _i in counts.size():
		var picture := BrigadeDrawing.new()
		add_child(picture)
		_pictures.append(picture)
	_lay_out()


func apply_hud_size() -> void:
	custom_minimum_size.y = HudSize.px(drawing_height + 17.0)
	_lay_out()


## The words under the drawings, in their order.
func words() -> PackedStringArray:
	var result := PackedStringArray()
	for id: StringName in counts:
		result.append(
			"%d %s" % [counts[id], UnitDrawings.short_name(id)] if named else "× %d" % counts[id]
		)
	return result


func _step() -> float:
	return minf(HudSize.px(slot + GAP), size.x / maxf(counts.size(), 1.0))


func _lay_out() -> void:
	var box := Vector2(_step() - HudSize.px(GAP), HudSize.px(drawing_height))
	var ids := counts.keys()
	for i in _pictures.size():
		if box.x > 0.0:
			_pictures[i].show_unit(ids[i], nato, box)
		_pictures[i].position = Vector2(i * _step(), box.y - _pictures[i].size.y).round()
		if inked:  # a dark silhouette: on ice the pale lines would vanish
			_pictures[i].material = null
		_pictures[i].modulate = Color(0.12, 0.26, 0.4) if inked else Color.WHITE
	queue_redraw()


func _draw() -> void:
	var shown := words()
	var ink := HudColors.INK if inked else HudColors.SOFT
	for i in shown.size():
		var at := Vector2(i * _step(), HudSize.px(drawing_height + 13.0))
		HudPaint.text(self, at, shown[i], 11, ink, false, HudPaint.Align.LEFT, false)
