class_name BattleRibbonTiles
extends Control
## The middle of the battle ribbon (TASK-361): the tiles of the brigade by type, each type under its
## drawing and name. Everything always fits: with little room the tiles get narrower, and the owner
## is told when they would like more (`is_tight`). Nothing scrolls or changes its place.

signal chosen(key: String)
signal pointed_at(key: String, on: bool)

const GAP := 4.0
const SIDE := 8.0  # least room beside a type
const TOP := 5.0
const HEADING := 16.0
const HEADING_SIZE := 11
const TILES_TOP := 23.0
const DRAWING := Vector2(44, 14)
const NARROW := 40.0  # a tile is narrower only when nothing else is left to give

var _tiles: Array[PlatoonTile] = []
var _types: Array[Dictionary] = []  # {"type", "words", "count", "drawing" (BrigadeDrawing), "x"}
var _keys: Array = []
var _nato := true


func _init() -> void:
	name = "Tiles"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resized.connect(_arrange)
	HudSize.track(self)


func apply_hud_size() -> void:
	_arrange()


## The tiles of BattleRibbonModel.build.
func show_tiles(list: Array[Dictionary], nato: bool) -> void:
	var keys := list.map(
		func(t: Dictionary) -> Array: return [t["key"], t["type"], t["type_words"]]
	)
	if keys != _keys or nato != _nato:
		_keys = keys
		_nato = nato
		_build(list)
	for i in list.size():
		_tiles[i].show_tile(list[i])


func tiles() -> Array[PlatoonTile]:
	return _tiles


func tile_of(key: String) -> PlatoonTile:
	for tile in _tiles:
		if tile.key == key:
			return tile
	return null


## Whether the tiles would be narrower than NARROW in a width of `room` px.
func is_tight(room: float) -> bool:
	return _tile_width(room) < HudSize.px(NARROW)


func _build(list: Array[Dictionary]) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_tiles.clear()
	_types.clear()
	for data in list:
		if _types.is_empty() or _types[-1]["type"] != data["type"]:
			var drawing := BrigadeDrawing.new()
			add_child(drawing)
			_types.append(
				{"type": data["type"], "words": data["type_words"], "count": 0, "drawing": drawing}
			)
		_types[-1]["count"] += 1
		var tile := PlatoonTile.new()
		tile.pressed.connect(func(key: String) -> void: chosen.emit(key))
		tile.pointed_at.connect(func(key: String, on: bool) -> void: pointed_at.emit(key, on))
		add_child(tile)
		_tiles.append(tile)
	_arrange()


## The widest tile, 52 px at most, with which all types fit.
func _tile_width(room: float) -> float:
	if _tiles.is_empty():
		return HudSize.px(PlatoonTile.SIZE.x)
	var gaps := (_tiles.size() - _types.size()) * GAP + (_types.size() + 1) * SIDE
	return minf(HudSize.px(PlatoonTile.SIZE.x), (room - HudSize.px(gaps)) / _tiles.size())


func _arrange() -> void:
	if _types.is_empty():
		return
	var width := floorf(_tile_width(size.x))
	var gap := HudSize.px(GAP)
	var used := width * _tiles.size() + gap * (_tiles.size() - _types.size())
	var beside := maxf(0.0, (size.x - used) / (_types.size() + 1))
	var x := beside
	var at := 0
	for type in _types:
		type["x"] = roundf(x)
		for i: int in type["count"]:
			var tile := _tiles[at]
			tile.position = Vector2(roundf(x), HudSize.px(TILES_TOP))
			tile.size = Vector2(width, HudSize.px(PlatoonTile.SIZE.y))
			tile.queue_redraw()
			x += width + gap
			at += 1
		x += beside - gap
		type["room"] = x - type["x"] - HudSize.px(GAP)
		var drawing: BrigadeDrawing = type["drawing"]
		drawing.show_unit(type["type"], _nato, DRAWING * HudSize.factor())
		drawing.position = Vector2(type["x"], HudSize.px(TOP + HEADING - 2.0) - drawing.size.y)
	queue_redraw()


func _draw() -> void:
	var font := HudPaint.font(false)
	for type in _types:
		var left: float = type["x"] + (type["drawing"] as Control).size.x + HudSize.px(7.0)
		var room: float = type["room"] - (left - type["x"])
		if HudPaint.text_width(type["words"], HEADING_SIZE) > room:
			continue  # the drawing says it
		var middle := HudSize.px(TOP + HEADING * 0.5)
		font.draw_string(
			get_canvas_item(),
			Vector2(left, HudPaint.centred_baseline(middle, HEADING_SIZE)),
			type["words"],
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			HudSize.font_px(HEADING_SIZE),
			HudColors.SOFT
		)
