class_name StaffMapPlaceLayer
extends Control
## Place-name labels of the staff map (TASK-112) in screen space, drawn in one pass with a dark
## halo. The visible set (StaffMapPlaceFilter) is recomputed only when the camera, the viewport,
## the zoom level or the toggle changed; idle frames cost nothing. Sits below the counters.

const FONT_FILE := "IBMPlexSansCondensed-SemiBold"
const TEXT := Color("fbfdf4")
## Label colour by rank (city, town, village): only the big places are white, the smaller ones are
## a little greyer.
const TEXT_BY_RANK: Array[Color] = [Color("fbfdf4"), Color("d8ddd0"), Color("bfc6b8")]
const LATIN_SCALE := 0.85
const HALO := Color("111411")
const HALO_PX := 4
## HUD v4: sizes by rank in design pixels, the cities bold white.
const SIZES_V4: Array[int] = [13, 11, 10]
const TEXT_V4_BY_RANK: Array[Color] = [Color.WHITE, Color("d4e6f6"), Color("a9c4dc")]
## A city, town, village is named when things there are drawn at least this large.
const LEAST_NEARNESS: Array[float] = [0.0, 0.72, 0.85]

## Set before build().
var hud_v4 := false
## The drawn land (hex units); places beyond its cut edge have no name. No area = everywhere.
var land := Rect2()

## How many times the visible set was recomputed (tests).
var rebuild_count := 0

var _font: Font
var _city_font: Font
var _names := PackedStringArray()
var _latin := PackedStringArray()  # transliteration of a Cyrillic name, else ""
var _ranks := PackedInt32Array()
var _anchors := PackedVector3Array()  # on the relief
var _sizes := PackedVector2Array()
var _measured_at := 1.0  # HUD size factor of _sizes
var _shown := PackedInt32Array()
var _points := PackedVector2Array()  # label centres on screen
var _enabled := true
var _key: Variant = null


func _init() -> void:
	name = "PlaceNames"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## IBM Plex Sans Condensed has no Cyrillic, so the data face (JetBrains Mono) backs it up for
## Belarusian / Russian names.
static func label_font() -> Font:
	var font := FontVariation.new()
	font.base_font = HudTheme.font(FONT_FILE)
	font.fallbacks = [HudTheme.mono(500).base_font]
	return font


## Reads the map's places; `relief` gives the height under each anchor.
func build(map: ImportedMap, relief: StaffMapRelief) -> void:
	_font = label_font() if not hud_v4 else label_font_v4(false)
	_city_font = _font if not hud_v4 else label_font_v4(true)
	for i in map.place_count():
		var place := map.place_at(i)
		var rank: int = place["rank"]
		var text: String = place["name"]
		var latin := PlaceTransliteration.latin(text)
		_names.append(text)
		_latin.append(latin)
		_ranks.append(rank)
		_anchors.append(relief.surface_point(place["position"]))
	_measure()


## The room each name takes, again after a change of the HUD size.
func _measure() -> void:
	_measured_at = HudSize.factor()
	_sizes.clear()
	for i in _names.size():
		var rank := _ranks[i]
		var font := _font_of(rank)
		var size := font.get_string_size(_names[i], HORIZONTAL_ALIGNMENT_LEFT, -1, _size_of(rank))
		var height := font.get_height(_size_of(rank))
		if not _latin[i].is_empty():
			var small := _latin_size(rank)
			size.x = maxf(size.x, font.get_string_size(_latin[i], 0, -1, small).x)
			height += font.get_height(small)
		_sizes.append(Vector2(size.x, height))
	_key = null


func _size_of(rank: int) -> int:
	return HudSize.font_px(SIZES_V4[rank]) if hud_v4 else StaffMapPlaceFilter.FONT_SIZES[rank]


func _latin_size(rank: int) -> int:
	return maxi(int(_size_of(rank) * LATIN_SCALE), 9)


## B612 with the data face behind it for Cyrillic.
static func label_font_v4(bold: bool) -> Font:
	var font := FontVariation.new()
	font.base_font = HudFonts.bold() if bold else HudFonts.regular()
	font.fallbacks = [HudTheme.mono(500).base_font]
	return font


func place_count() -> int:
	return _names.size()


func is_enabled() -> bool:
	return _enabled


func set_enabled(value: bool) -> void:
	_enabled = value
	visible = value
	if not value:
		_key = null  # recompute on the next layout


## Indices of the labels currently drawn.
func shown() -> PackedInt32Array:
	return _shown


func label_text(index: int) -> String:
	return _names[index]


## Recomputes the visible set when `camera_key` (anything that changes with the camera),
## `viewport`, `zoom_level` or the `obstacles` (screen rects of counters) differ from the last
## call. `view` maps a relief point to the screen; in the distance small places have no name.
func layout(
	view: StaffMapProjector,
	viewport: Vector2,
	zoom_level: int,
	camera_key: Variant,
	obstacles: Array[Rect2] = []
) -> void:
	if not _enabled or _names.is_empty():
		return
	if hud_v4 and _measured_at != HudSize.factor():
		_measure()
	var key := [camera_key, viewport, zoom_level, obstacles]
	if key == _key:
		return
	_key = key
	rebuild_count += 1
	var screen := PackedVector2Array()
	screen.resize(_anchors.size())
	for i in _anchors.size():
		screen[i] = Vector2.INF  # not a candidate
		if _ranks[i] > maxi(zoom_level, 1):
			continue
		if land.has_area() and not land.has_point(Vector2(_anchors[i].x, _anchors[i].z)):
			continue
		if zoom_level > 0 and view.nearness(_anchors[i]) < LEAST_NEARNESS[_ranks[i]]:
			continue
		screen[i] = view.project(_anchors[i])
	var shifts := {}
	_shown = StaffMapPlaceFilter.visible_places(
		_ranks, screen, _sizes, zoom_level, Rect2(Vector2.ZERO, viewport), obstacles, shifts
	)
	for i in shifts:
		screen[i] += shifts[i]
	_points = screen
	queue_redraw()


func _font_of(rank: int) -> Font:
	return _city_font if rank == 0 else _font


func _draw() -> void:
	for i in _shown:
		var rank := _ranks[i]
		var size := _size_of(rank)
		var top := _points[i] - _sizes[i] * 0.5
		var colour := TEXT_V4_BY_RANK[rank] if hud_v4 else TEXT_BY_RANK[rank]
		_text_line(_font_of(rank), _names[i], size, top, _sizes[i].x, colour)
		if not _latin[i].is_empty():
			var small := _latin_size(rank)
			var second := top + Vector2(0.0, _font_of(rank).get_height(size))
			_text_line(_font_of(rank), _latin[i], small, second, _sizes[i].x, colour)


## One centred line of text whose top-left box corner is `top`, with the halo underneath.
func _text_line(
	font: Font, text: String, size: int, top: Vector2, width: float, colour: Color
) -> void:
	var line_w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var origin := top + Vector2((width - line_w) * 0.5, font.get_ascent(size))
	var halo := HudColors.TEXT_OUTLINE if hud_v4 else HALO
	draw_string_outline(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, HALO_PX, halo)
	draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, colour)
