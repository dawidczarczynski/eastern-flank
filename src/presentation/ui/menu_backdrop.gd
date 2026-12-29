class_name MenuBackdrop
extends Control
## The picture behind the main menu (docs/design/hud_v4/screens.html): the theatre map, or the
## blurred battle, dimmed and dark towards the left where the menu stands. It stands still;
## TASK-346i lets it move. Pages place things on the map with `map_point`.

const BATTLE_PATH := "res://assets/menu/battle_blurred.webp"
const MAP_DIM := 0.72
const BATTLE_DIM := 0.62
## The map gives way to the menu: it starts this far to the right (design pixels).
const MAP_SHIFT := 300.0
## Share of the spare height above the map: its lower part matters more.
const MAP_LOWER := 0.75
## Darkness from the left edge: full, then `SHADE_MIDDLE` at 42 %, gone at 72 % of the width.
const SHADE_MIDDLE := 0.7
const SHADE_AT := Vector2(0.42, 0.72)
const FADE_TIME := 0.5

var data: MenuMapData
var _picture := TextureRect.new()
var _on_map := true


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	data = MenuMapData.shipped()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.show_behind_parent = true
	add_child(_picture)
	resized.connect(_layout)
	HudSize.track(self)


func _ready() -> void:
	show_map(true)
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, FADE_TIME)


func apply_hud_size() -> void:
	_layout()


func shows_map() -> bool:
	return _on_map


## The theatre map (true) or the blurred battle.
func show_map(on_map: bool) -> void:
	_on_map = on_map
	_picture.texture = data.picture if on_map else load(BATTLE_PATH) as Texture2D
	var dim := MAP_DIM if on_map else BATTLE_DIM
	_picture.modulate = Color(dim, dim, dim)
	_layout()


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
	if size.x <= 0.0 or size.y <= 0.0 or _picture.texture == null:
		return
	var frame := map_frame(size) if _on_map else cover(_picture.texture.get_size(), size)
	_picture.position = frame.position
	_picture.size = frame.size
	queue_redraw()


func _draw() -> void:
	var dark := HudColors.BACKGROUND
	var from := HudSize.px(MAP_SHIFT) if _on_map else 0.0
	var middle := maxf(size.x * SHADE_AT.x, from + 1.0)
	var to := maxf(size.x * SHADE_AT.y, middle + 1.0)
	if from > 0.0:
		draw_rect(Rect2(0, 0, from, size.y), dark)
	_shade(from, middle, dark, Color(dark, SHADE_MIDDLE))
	_shade(middle, to, Color(dark, SHADE_MIDDLE), Color(dark, 0.0))


func _shade(from: float, to: float, left: Color, right: Color) -> void:
	var corners := PackedVector2Array(
		[Vector2(from, 0), Vector2(to, 0), Vector2(to, size.y), Vector2(from, size.y)]
	)
	draw_polygon(corners, PackedColorArray([left, right, right, left]))
