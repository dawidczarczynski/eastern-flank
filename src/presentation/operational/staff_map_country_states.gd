class_name StaffMapCountryStates
extends Control
## The countries while the Politics tab is open (HUD v4, docs/design/hud_v4/hud_and_map.html
## "politics"): the map darkens and each country has its name with its state in small letters
## under it; the one the chosen decision is about is white. Drawn on the screen over the map, in the
## place of the names lying on it. Shows `rows`, reads the state only.

const DIM_POLITICS := 0.38  # the mock-up's brightness .62
const DIM_STRIKES := 0.14  # .86
const NAME_SIZE := 17
const SMALL := 11
const LINE := 14.0
const STEPS: Array[Vector2] = [
	Vector2(0, 0),
	Vector2(0, -40),
	Vector2(0, 40),
	Vector2(-70, 0),
	Vector2(70, 0),
	Vector2(0, -80),
	Vector2(0, 80),
	Vector2(-140, 0),
	Vector2(140, 0),
	Vector2(-80, -60),
	Vector2(80, -60),
	Vector2(-80, 60),
	Vector2(80, 60),
]

var _rows: Array[Dictionary] = []
var _hot: StringName = &""
var _places: Array[Vector2] = []  # the middle of each block, by row


func _init() -> void:
	name = "CountryStates"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	HudSize.track(self)


func apply_hud_size() -> void:
	queue_redraw()


## Per country: {id, iso, name, side (-1 neutral), lines [words]} as seen by `viewer`.
static func build(state: OperationalState, viewer: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for country in StaffMapOverviewModel.country_rows(state, viewer):
		var info := StaffMapCountryCard.info(state, viewer, country["id"])
		var open := _t("open to you") if country["open"] else _t("closed to you")
		var lines: Array[String] = ["%s, %s" % [_t(info["stance"]), open]]
		if int(country["own"]) + int(country["enemy"]) > 0:
			lines.append(
				_t("Brigades there: yours %d, enemy %d") % [country["own"], country["enemy"]]
			)
		if int(country["pending"]) > 0:
			lines.append(_t("Brigades that come if it joins: %d") % country["pending"])
		(
			rows
			. append(
				{
					"id": country["id"],
					"iso": info["iso"],
					"name": country["name"],
					"side": info["side"],
					"lines": lines,
				}
			)
		)
	return rows


## `hot`: the country of the chosen decision. No rows hide the names.
func show_countries(rows: Array[Dictionary], hot: StringName) -> void:
	_rows = rows
	_places.clear()  # placed by the next layout
	_hot = hot
	queue_redraw()


func rows() -> Array[Dictionary]:
	return _rows


func hot() -> StringName:
	return _hot


## `anchors`: iso code -> screen point. A block moves aside for `taken` and stays inside `clear`;
## a country out of view has none.
func layout(anchors: Dictionary, clear: Rect2, taken: Array[Rect2]) -> void:
	_places.clear()
	clear = clear.grow(-HudSize.px(8.0))
	var rects := taken.duplicate()
	for row in _rows:
		var at: Vector2 = anchors.get(row["iso"], Vector2.INF)
		if not clear.has_point(at):
			_places.append(Vector2.INF)
			continue
		var block := _block(row)
		var best := Vector2.INF
		var least := INF
		for step in STEPS:
			var rect := _inside(Rect2(at + step * HudSize.factor() - block * 0.5, block), clear)
			var overlap := 0.0
			for other: Rect2 in rects:
				overlap += rect.intersection(other).get_area()
			if overlap < least:
				least = overlap
				best = rect.get_center()
			if overlap == 0.0:
				break
		_places.append(best)
		rects.append(Rect2(best - block * 0.5, block))
	queue_redraw()


## The rects of the names, for the place names to keep clear of.
func covered_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for i in _places.size():
		if _places[i] != Vector2.INF:
			var block := _block(_rows[i])
			rects.append(Rect2(_places[i] - block * 0.5, block))
	return rects


static func _inside(rect: Rect2, clear: Rect2) -> Rect2:
	rect.position = rect.position.clamp(clear.position, (clear.end - rect.size).max(clear.position))
	return rect


func _block(row: Dictionary) -> Vector2:
	var width := HudPaint.text_width(row["name"], NAME_SIZE, row["id"] == _hot)
	for words: String in row["lines"]:
		width = maxf(width, HudPaint.text_width(words, SMALL))
	var lines: Array = row["lines"]
	return Vector2(width, HudSize.px(NAME_SIZE + 4.0 + lines.size() * LINE))


func _draw() -> void:
	for i in mini(_rows.size(), _places.size()):
		if _places[i] == Vector2.INF:
			continue
		var row := _rows[i]
		var is_hot: bool = row["id"] == _hot
		var side: int = row["side"]
		var ink := HudColors.SOFT if side < 0 else HudColors.side(side == 0)
		if is_hot:
			ink = Color.WHITE
		var top := _places[i] - Vector2(0.0, _block(row).y * 0.5)
		var at := top + Vector2(0.0, HudSize.px(NAME_SIZE - 1.0))
		HudPaint.text(self, at, row["name"], NAME_SIZE, ink, is_hot, HudPaint.Align.CENTER)
		for words: String in row["lines"]:
			at.y += HudSize.px(LINE)
			var small := HudColors.ICE if is_hot else HudColors.SOFT
			HudPaint.text(self, at, words, SMALL, small, false, HudPaint.Align.CENTER)


static func _t(key: String) -> String:
	return String(TranslationServer.translate(key))
