class_name MenuMapOverlay
extends Control
## What a page of the main menu draws on the map behind it: town and country names, formations with
## their symbols, and the two sides' routes. It only shows; nothing on it can be clicked.

const NAMES_FROM := 600.0  # the page stands to the left of this (design pixels)
const NAME_EDGE := 50.0
const TOP_FREE := 70.0
const PLACE_INK := Color("#cfe4f7")
const COUNTRY_INK := Color(222 / 255.0, 241 / 255.0, 1.0, 0.42)
const EASTERN_INK := Color(1.0, 160 / 255.0, 146 / 255.0, 0.5)
## Room a formation's symbol and name take from the town names, around its foot.
const UNIT_ROOM := Rect2(-22, -44, 122, 48)
const STEPS_PER_SPAN := 12
const ROUTE_WIDTH := 5.0
const FAINT_WIDTH := 2.0
const FAINT_ALPHA := 0.55
const DASH := Vector2(3, 9)  # length and step of the faint route's dashes

var show_names := false
## The side whose route is drawn strong: 0 NATO, 1 Russia; -1 draws no routes.
var route_side := -1
var _backdrop: MenuBackdrop
var _symbols: Array[HudUnitSymbol] = []
var _places := PackedVector2Array()  # world place of each symbol


func _init(backdrop: MenuBackdrop) -> void:
	_backdrop = backdrop
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(refresh)
	HudSize.track(self)


func apply_hud_size() -> void:
	refresh.call_deferred()  # after the backdrop has moved


## Replaces the formations: symbols at the world places `places`.
func show_symbols(symbols: Array[HudUnitSymbol], places: PackedVector2Array) -> void:
	for symbol in _symbols:
		remove_child(symbol)
		symbol.queue_free()
	_symbols = symbols
	_places = places
	for symbol in _symbols:
		symbol.mouse_filter = Control.MOUSE_FILTER_IGNORE
		symbol.focus_mode = Control.FOCUS_NONE
		add_child(symbol)
	refresh()


func symbols() -> Array[HudUnitSymbol]:
	return _symbols


func refresh() -> void:
	if size.x <= 0.0:
		return
	for i in _symbols.size():
		_symbols[i].size = _symbols[i].custom_minimum_size
		_symbols[i].position = (_backdrop.map_point(_places[i]) - _symbols[i].foot()).round()
		_symbols[i].visible = fits(_symbols[i].get_rect(), size)
	queue_redraw()


## Whether a symbol stands whole on the visible map: not cut by an edge or by the ribbon.
static func fits(box: Rect2, view: Vector2) -> bool:
	return Rect2(Vector2.ZERO, view - Vector2(0.0, HudSize.px(HudRibbon.HEIGHT))).encloses(box)


## A smooth line through `points` (Catmull-Rom, as in the mock-up).
static func smooth(points: PackedVector2Array) -> PackedVector2Array:
	var line := PackedVector2Array()
	var last := points.size() - 1
	for i in last:
		for step in STEPS_PER_SPAN:
			line.append(
				points[i].cubic_interpolate(
					points[i + 1],
					points[maxi(i - 1, 0)],
					points[mini(i + 2, last)],
					float(step) / STEPS_PER_SPAN
				)
			)
	line.append(points[last])
	return line


func _draw() -> void:
	if show_names:
		_draw_names()
	if route_side >= 0:
		var data := _backdrop.data
		_draw_route(data.russia_route, HudColors.RUSSIA, route_side == 1)
		_draw_route(data.nato_route, HudColors.NATO, route_side == 0)
		_draw_route_names(data.nato_route, data.nato_route_names, Color.WHITE)
		_draw_route_names(data.russia_route, data.russia_route_names, HudColors.RUSSIA_TEXT)


func _draw_names() -> void:
	var data := _backdrop.data
	var taken: Array[Rect2] = []
	for i in _symbols.size():
		if not _symbols[i].visible:
			continue
		var foot := _backdrop.map_point(_places[i])
		taken.append(
			Rect2(foot + UNIT_ROOM.position * HudSize.factor(), UNIT_ROOM.size * HudSize.factor())
		)
	var area := Rect2(
		HudSize.px(NAMES_FROM),
		TOP_FREE,
		size.x - HudSize.px(NAMES_FROM) - NAME_EDGE,
		size.y - TOP_FREE - HudSize.px(HudRibbon.HEIGHT + 16.0)
	)
	for i in data.country_names.size():
		var eastern := i >= data.country_names.size() - data.eastern_countries
		_name(
			tr(data.country_names[i]),
			_backdrop.map_point(data.country_points[i]),
			17,
			EASTERN_INK if eastern else COUNTRY_INK,
			area,
			taken
		)
	for i in data.place_names.size():
		var large := i < data.large_places
		var at := _backdrop.map_point(data.place_points[i])
		var ink := Color.WHITE if large else PLACE_INK
		for beside: float in [13.0, -12.0]:
			var middle := at + Vector2(0.0, HudSize.px(beside))
			if _name(data.place_names[i], middle, 13 if large else 11, ink, area, taken):
				break


## Writes a name with its middle at `middle` when it is inside `area` and free; true when written.
func _name(
	words: String, middle: Vector2, font_size: int, ink: Color, area: Rect2, taken: Array[Rect2]
) -> bool:
	var bold := font_size == 13
	var extent := Vector2(HudPaint.text_width(words, font_size, bold), HudSize.px(font_size + 4.0))
	var box := Rect2(middle - extent * 0.5, extent)
	if not area.encloses(box):
		return false
	var room := box.grow(HudSize.px(5.0))
	for other in taken:
		if other.intersects(room):
			return false
	taken.append(room)
	var baseline := HudPaint.centred_baseline(middle.y, font_size, bold)
	HudPaint.text(
		self,
		Vector2(middle.x, baseline),
		words,
		font_size,
		ink,
		bold,
		HudPaint.Align.CENTER,
		font_size < 17
	)
	return true


func _draw_route(places: PackedVector2Array, color: Color, strong: bool) -> void:
	var points := PackedVector2Array()
	for place in places:
		points.append(_backdrop.map_point(place))
	var line := smooth(points)
	if strong:
		draw_polyline(line, color, HudSize.px(ROUTE_WIDTH), true)
		_draw_head(line, color)
		return
	var faint := Color(color, FAINT_ALPHA)
	var curve := Curve2D.new()
	for point in line:
		curve.add_point(point)
	var at := 0.0
	while at < curve.get_baked_length():
		var end := curve.sample_baked(at + HudSize.px(DASH.x))
		draw_line(curve.sample_baked(at), end, faint, HudSize.px(FAINT_WIDTH), true)
		at += HudSize.px(DASH.y)


func _draw_head(line: PackedVector2Array, color: Color) -> void:
	var tip := line[line.size() - 1]
	var ahead := (tip - line[line.size() - 2]).normalized()
	var across := ahead.orthogonal()
	var head := PackedVector2Array(
		[
			tip + ahead * HudSize.px(16.0),
			tip - ahead * HudSize.px(5.0) + across * HudSize.px(8.5),
			tip - ahead * HudSize.px(5.0) - across * HudSize.px(8.5),
		]
	)
	draw_colored_polygon(head, color)


func _draw_route_names(places: PackedVector2Array, names: PackedStringArray, color: Color) -> void:
	var from := _backdrop.map_point(places[0]) + Vector2(HudSize.px(-10.0), HudSize.px(5.0))
	var to := (
		_backdrop.map_point(places[places.size() - 1]) + Vector2(HudSize.px(14.0), HudSize.px(5.0))
	)
	HudPaint.text(self, from, tr(names[0]), 13, color, true, HudPaint.Align.RIGHT)
	HudPaint.text(self, to, tr(names[1]), 13, color, true)
