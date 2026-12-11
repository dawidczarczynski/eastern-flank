class_name RoadSignAtlas
extends RefCounted
## The picture atlas of the road signs (TASK-218a): COLUMNS x ROWS tiles of TILE px, drawn per pixel
## (no font, no import): speed limits (numbers only), give way, stop (no word), pedestrian
## crossing, warning triangle, a town plate and a direction plate. Tile ids are
## RoadFurnitureRules.SignType. Pure; the Image is made once per process.

const TILE := 64
const COLUMNS := 4
const ROWS := 3
const RED := Color(0.78, 0.07, 0.07)
const WHITE := Color(0.93, 0.93, 0.9)
const BLACK := Color(0.08, 0.08, 0.09)
const BLUE := Color(0.05, 0.25, 0.6)
const GREEN := Color(0.05, 0.4, 0.2)
const YELLOW := Color(0.95, 0.78, 0.1)
## 3 x 5 pixel digits, one row of 3 bits per line.
const DIGITS := {
	0: [7, 5, 5, 5, 7],
	1: [2, 6, 2, 2, 7],
	2: [7, 1, 7, 4, 7],
	3: [7, 1, 7, 1, 7],
	5: [7, 4, 7, 1, 7],
	7: [7, 1, 1, 2, 2],
	9: [7, 5, 7, 1, 7],
}
## The speed shown by SPEED_* tiles.
const SPEEDS := [30, 50, 70, 90, 120]

static var _image: Image


static func image() -> Image:
	if _image == null:
		_image = _draw()
	return _image


static func texture() -> ImageTexture:
	return ImageTexture.create_from_image(image())


static func _draw() -> Image:
	var result := Image.create(TILE * COLUMNS, TILE * ROWS, true, Image.FORMAT_RGBA8)
	result.fill(Color(0.5, 0.5, 0.5, 1.0))
	for type in RoadFurnitureRules.SignType.size():
		for y in TILE:
			for x in TILE:
				var u := (float(x) + 0.5) / TILE * 2.0 - 1.0
				var v := (float(y) + 0.5) / TILE * 2.0 - 1.0
				result.set_pixel(
					(type % COLUMNS) * TILE + x, (type / COLUMNS) * TILE + y, _pixel(type, u, v)
				)
	result.generate_mipmaps()
	return result


## Colour of tile `type` at (u, v) in -1..1, v down.
static func _pixel(type: int, u: float, v: float) -> Color:
	match type:
		RoadFurnitureRules.SignType.GIVE_WAY:
			return _give_way(u, v)
		RoadFurnitureRules.SignType.STOP:
			return _stop(u, v)
		RoadFurnitureRules.SignType.PEDESTRIAN:
			return _pedestrian(u, v)
		RoadFurnitureRules.SignType.WARNING:
			return _warning(u, v)
		RoadFurnitureRules.SignType.TOWN:
			return _plate(u, v, WHITE, BLACK, false)
		RoadFurnitureRules.SignType.DIRECTION:
			return _plate(u, v, BLUE, WHITE, true)
	return _speed(u, v, SPEEDS[clampi(type, 0, SPEEDS.size() - 1)])


static func _speed(u: float, v: float, speed: int) -> Color:
	var r := Vector2(u, v).length()
	if r > 0.96:
		return Color(0, 0, 0, 0.0)
	if r > 0.68:
		return RED
	var text := str(speed)
	var scale := 0.2 if text.length() < 3 else 0.14
	var width := text.length() * 4.0 - 1.0
	var px := (u / scale) + width * 0.5
	var py := (v / scale) + 2.5
	if py >= 0.0 and py < 5.0 and px >= 0.0 and px < width:
		var digit_index := int(px) / 4
		var inside := int(px) - digit_index * 4
		if inside < 3:
			var digit := int(text[digit_index])
			var rows: Array = DIGITS[digit]
			if (int(rows[int(py)]) >> (2 - inside)) & 1 == 1:
				return BLACK
	return WHITE


static func _in_triangle(u: float, v: float, up: bool, size: float) -> bool:
	var apex := -size if up else size
	var base := size * 0.8 if up else -size * 0.8
	var t := (v - apex) / (base - apex)
	return t >= 0.0 and t <= 1.0 and absf(u) <= t * size


static func _give_way(u: float, v: float) -> Color:
	if not _in_triangle(u, v, false, 0.95):
		return Color(0, 0, 0, 0.0)
	return WHITE if _in_triangle(u, v, false, 0.55) else RED


static func _warning(u: float, v: float) -> Color:
	if not _in_triangle(u, v, true, 0.95):
		return Color(0, 0, 0, 0.0)
	if not _in_triangle(u, v + 0.05, true, 0.6):
		return RED
	if absf(u) < 0.07 and v > -0.1 and v < 0.35:
		return BLACK
	if absf(u) < 0.08 and v > 0.45 and v < 0.6:
		return BLACK
	return YELLOW


static func _stop(u: float, v: float) -> Color:
	var a := maxf(absf(u), absf(v))
	var d := (absf(u) + absf(v)) * 0.7071
	if maxf(a, d) > 0.95:
		return Color(0, 0, 0, 0.0)
	if maxf(a, d) > 0.85:
		return WHITE
	if absf(v) < 0.1 and absf(u) < 0.6:
		return WHITE
	return RED


static func _pedestrian(u: float, v: float) -> Color:
	if maxf(absf(u), absf(v)) > 0.96:
		return Color(0, 0, 0, 0.0)
	if not _in_triangle(u, v + 0.05, true, 0.7):
		return BLUE
	# A walking figure from a head and a body, on stripes.
	if Vector2(u, v + 0.05).distance_to(Vector2(0.0, -0.15)) < 0.1:
		return BLACK
	if absf(u) < 0.07 and v > -0.05 and v < 0.3:
		return BLACK
	if v > 0.4 and v < 0.62 and int(floor((u + 1.0) * 5.0)) % 2 == 0:
		return BLACK
	return WHITE


## A plate (town name or direction): a border, bars that stand for lines of text (nothing legible),
## and for a direction plate an arrow.
static func _plate(u: float, v: float, fill: Color, ink: Color, arrow: bool) -> Color:
	if absf(u) > 0.96 or absf(v) > 0.7:
		return Color(0, 0, 0, 0.0)
	if absf(u) > 0.88 or absf(v) > 0.6:
		return ink
	if arrow:
		if absf(v) < 0.08 and u > -0.7 and u < 0.55:
			return ink
		var head := u - 0.45
		if head > 0.0 and head < 0.35 and absf(v) < 0.4 * (1.0 - head / 0.35):
			return ink
		return fill
	if absf(v + 0.22) < 0.13 and absf(u) < 0.7:
		return ink
	if absf(v - 0.2) < 0.06 and absf(u) < 0.5:
		return ink
	return fill
