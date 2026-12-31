class_name BrigadeDrawing
extends TextureRect
## A unit drawing fitted into a box of the brigade builder, in the colour of its side. Ignores the
## mouse. The caller places it; its size is the picture's.

var unit_id: StringName


func _init() -> void:
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Shows `id` as large as `box` (real pixels) allows.
func show_unit(id: StringName, nato: bool, box: Vector2, view := UnitDrawings.View.SIDE) -> void:
	unit_id = id
	texture = UnitDrawings.texture(id, view) if id != &"" else null
	material = UnitDrawings.material(nato)
	if texture == null:
		size = Vector2.ZERO
		return
	var drawn := texture.get_size()
	size = drawn * minf(box.x / drawn.x, box.y / drawn.y)
