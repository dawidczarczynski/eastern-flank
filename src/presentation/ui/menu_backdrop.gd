class_name MenuBackdrop
extends Control
## The picture behind the main menu (docs/design/hud_v4/main_menu.html, screens.html): the moving
## map (MenuLivingMap), darker while a page is open, or the same theatre seen straight from above
## and standing still for the pages that show something on it (Continue, Campaign). Those place
## things with `map_point`.

const MAP_DIM := 0.72
## The flat map gives way to the menu: it starts this far to the right (design pixels).
const MAP_SHIFT := 300.0
## Share of the spare height above the map: its lower part matters more.
const MAP_LOWER := 0.75
## Darkness from the left edge: full, then `SHADE_MIDDLE` at 42 %, gone at 72 % of the width.
const SHADE_MIDDLE := 0.7
const SHADE_AT := Vector2(0.42, 0.72)
const FADE_TIME := 0.5

var data: MenuMapData
var living: MenuLivingMap
var _flat := Control.new()
var _picture := TextureRect.new()
var _on_map := false
var _fade: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	data = MenuMapData.shipped()
	living = MenuLivingMap.new(data)
	add_child(living)
	_flat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flat.modulate.a = 0.0
	_flat.hide()
	_flat.draw.connect(_draw_shade)
	add_child(_flat)
	_picture.texture = data.picture
	_picture.modulate = Color(MAP_DIM, MAP_DIM, MAP_DIM)
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.show_behind_parent = true
	_flat.add_child(_picture)
	resized.connect(_layout)
	HudSize.track(self)


func apply_hud_size() -> void:
	_layout()


## True while the flat map shows.
func shows_map() -> bool:
	return _on_map


## The menu alone: the moving map in full light.
func show_home() -> void:
	living.dim(false)
	_show_flat(false)


## Behind a page: the flat map when the page draws on it, else the moving map, darker.
func show_page(on_map: bool) -> void:
	living.dim(true)
	_show_flat(on_map)


func _show_flat(on: bool) -> void:
	_on_map = on
	if _fade != null:
		_fade.kill()
	living.show()
	_flat.show()
	if not is_inside_tree():
		_settle()
		return
	_fade = create_tween()
	_fade.tween_property(_flat, "modulate:a", 1.0 if on else 0.0, FADE_TIME)
	_fade.tween_callback(_settle)


## Only one of the two is drawn once the change is over.
func _settle() -> void:
	_flat.modulate.a = 1.0 if _on_map else 0.0
	_flat.visible = _on_map
	living.visible = not _on_map


## The screen pixel of a world place (MenuMapData).
func map_point(place: Vector2) -> Vector2:
	var frame := map_frame(size)
	return frame.position + data.pixel(place) * frame.size.x / data.picture.get_width()


## Where the whole map picture lies on a screen of size `view`.
func map_frame(view: Vector2) -> Rect2:
	var image := data.picture.get_size()
	var frame := cover(image, view)
	frame.position = Vector2(
		(view.x - frame.size.x) * 0.5 + HudSize.px(MAP_SHIFT), (view.y - frame.size.y) * MAP_LOWER
	)
	return frame


## Screen-covering rectangle for an image of `image` size in a `view` (centred, aspect kept).
static func cover(image: Vector2, view: Vector2) -> Rect2:
	var factor := maxf(view.x / image.x, view.y / image.y)
	var filled := image * factor
	return Rect2((view - filled) * 0.5, filled)


func _layout() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var frame := map_frame(size)
	_picture.position = frame.position
	_picture.size = frame.size
	_flat.queue_redraw()


func _draw_shade() -> void:
	var dark := HudColors.BACKGROUND
	var from := HudSize.px(MAP_SHIFT)
	var middle := maxf(size.x * SHADE_AT.x, from + 1.0)
	var to := maxf(size.x * SHADE_AT.y, middle + 1.0)
	_flat.draw_rect(Rect2(0, 0, from, size.y), dark)
	_shade(from, middle, dark, Color(dark, SHADE_MIDDLE))
	_shade(middle, to, Color(dark, SHADE_MIDDLE), Color(dark, 0.0))


func _shade(from: float, to: float, left: Color, right: Color) -> void:
	var corners := PackedVector2Array(
		[Vector2(from, 0), Vector2(to, 0), Vector2(to, size.y), Vector2(from, size.y)]
	)
	_flat.draw_polygon(corners, PackedColorArray([left, right, right, left]))
