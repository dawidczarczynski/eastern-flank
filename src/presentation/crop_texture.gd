class_name CropTexture
extends RefCounted
## The procedural card atlas of the standing crops (TASK-217d, CropPlantField): one RGBA8 image,
## rows = CropKind.PlantTexture (ears of cereals, rape pods and flowers, broad maize leaves, cut
## stubble), two columns per row: the vertical strip card (a 1.5 m long fringe of stalks seen from
## the side, ragged top edge) and the canopy card (the heads seen from above, with gaps). Red is
## the shading (root dark, heads bright), green the head mask (heads and flowers take the crop's
## colour, the rest its stem colour; the shader mixes), alpha the cut-out. Colours come from the
## CropKind in the shader, so the atlas has none of its own.

const SIZE := 512
const CELL_W := 256
const CELL_H := 128
const STYLES := 4
const COLUMNS := 2

var _data := PackedByteArray()
var _rng := RandomNumberGenerator.new()


## The atlas image (RGBA8, mipmaps made).
static func atlas(seed_value: int) -> Image:
	var texture := CropTexture.new()
	texture._rng.seed = seed_value
	texture._data.resize(SIZE * SIZE * 4)
	texture._data.fill(0)
	texture._ears(0)
	texture._rape(1)
	texture._leaves(2)
	texture._stubble(3)
	var image := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, texture._data)
	image.generate_mipmaps()
	return image


## The pixel rectangle of the (style, column) cell.
static func cell_origin(style: int, column: int) -> Vector2i:
	return Vector2i(column * CELL_W, style * CELL_H)


func _put(origin: Vector2i, x: int, y: int, shade: float, head: float) -> void:
	if x < 0 or y < 0 or x >= CELL_W or y >= CELL_H:
		return
	var at := ((origin.y + y) * SIZE + origin.x + x) * 4
	_data[at] = roundi(clampf(shade, 0.0, 1.0) * 255.0)
	_data[at + 1] = roundi(clampf(head, 0.0, 1.0) * 255.0)
	_data[at + 2] = 0
	_data[at + 3] = 255


## A rotated ellipse of half sizes (rx, ry) at (cx, cy), `angle` radians.
func _ellipse(
	origin: Vector2i,
	cx: float,
	cy: float,
	rx: float,
	ry: float,
	angle: float,
	shade: float,
	head: float
) -> void:
	var c := cos(angle)
	var s := sin(angle)
	var r := maxf(rx, ry) + 1.0
	for y in range(int(cy - r), int(cy + r) + 1):
		for x in range(int(cx - r), int(cx + r) + 1):
			var dx := x + 0.5 - cx
			var dy := y + 0.5 - cy
			var u := (dx * c + dy * s) / rx
			var v := (-dx * s + dy * c) / ry
			if u * u + v * v <= 1.0:
				_put(origin, x, y, shade * (0.9 + 0.1 * clampf(0.5 - v * 0.5, 0.0, 1.0)), head)


## A line of half width `half` from (x0, y0) to (x1, y1), its shade from `shade0` to `shade1`.
func _stroke(
	origin: Vector2i,
	p0: Vector2,
	p1: Vector2,
	half: float,
	shade0: float,
	shade1: float,
	head: float
) -> void:
	var steps := maxi(2, ceili(p0.distance_to(p1) * 1.5))
	for i in steps + 1:
		var t := float(i) / steps
		var at := p0.lerp(p1, t)
		var h := half * (1.0 - 0.4 * t)
		for y in range(int(at.y - h - 1.0), int(at.y + h + 2.0)):
			for x in range(int(at.x - h - 1.0), int(at.x + h + 2.0)):
				if Vector2(x + 0.5, y + 0.5).distance_to(at) <= h:
					_put(origin, x, y, lerpf(shade0, shade1, t), head)


func _ears(style: int) -> void:
	var strip := cell_origin(style, 0)
	var stalks := 30
	for i in stalks:
		var x := (i + 0.5) * CELL_W / stalks + _rng.randf_range(-3.0, 3.0)
		var top := 10.0 + _rng.randf_range(0.0, 20.0)
		var lean := _rng.randf_range(-6.0, 6.0)
		_stroke(strip, Vector2(x, CELL_H), Vector2(x + lean, top + 12.0), 1.3, 0.5, 0.85, 0.0)
		if i % 2 == 0:
			var side := 1.0 if _rng.randf() < 0.5 else -1.0
			var y0 := _rng.randf_range(60.0, 100.0)
			_stroke(strip, Vector2(x, y0), Vector2(x + side * 20.0, y0 - 16.0), 1.6, 0.7, 0.8, 0.0)
	for i in stalks:
		var x := (i + 0.5) * CELL_W / stalks + _rng.randf_range(-3.0, 3.0)
		var top := 8.0 + _rng.randf_range(0.0, 20.0)
		_ellipse(strip, x, top + 9.0, 3.4, 10.0, _rng.randf_range(-0.2, 0.2), 0.95, 1.0)
		_stroke(strip, Vector2(x, top - 1.0), Vector2(x, top - 8.0), 0.5, 1.0, 1.0, 1.0)
	var canopy := cell_origin(style, 1)
	for i in 260:
		_ellipse(
			canopy,
			_rng.randf_range(0.0, CELL_W),
			_rng.randf_range(0.0, CELL_H),
			9.0,
			3.0,
			_rng.randf_range(-0.5, 0.5),
			_rng.randf_range(0.7, 1.0),
			1.0
		)


func _rape(style: int) -> void:
	var strip := cell_origin(style, 0)
	var stems := 16
	for i in stems:
		var x := (i + 0.5) * CELL_W / stems + _rng.randf_range(-4.0, 4.0)
		var top := 10.0 + _rng.randf_range(0.0, 14.0)
		_stroke(strip, Vector2(x, CELL_H), Vector2(x, top + 20.0), 1.6, 0.45, 0.8, 0.0)
		for b in 4:
			var side := 1.0 if b % 2 == 0 else -1.0
			var y0 := top + 18.0 + b * 10.0
			_stroke(
				strip,
				Vector2(x, y0 + 14.0),
				Vector2(x + side * _rng.randf_range(8.0, 16.0), y0),
				1.0,
				0.6,
				0.8,
				0.0
			)
	for i in 110:
		var x := _rng.randf_range(0.0, CELL_W)
		var y := _rng.randf_range(4.0, 62.0)
		_ellipse(strip, x, y, 5.0, 4.0, 0.0, _rng.randf_range(0.8, 1.0), 1.0)
	var canopy := cell_origin(style, 1)
	for i in 190:
		_ellipse(
			canopy,
			_rng.randf_range(0.0, CELL_W),
			_rng.randf_range(0.0, CELL_H),
			6.0,
			5.0,
			0.0,
			_rng.randf_range(0.8, 1.0),
			1.0
		)


func _leaves(style: int) -> void:
	var strip := cell_origin(style, 0)
	var plants := 4
	for p in plants:
		var x0 := (p + 0.5) * CELL_W / plants + _rng.randf_range(-6.0, 6.0)
		_stroke(strip, Vector2(x0, CELL_H), Vector2(x0, 14.0), 2.6, 0.45, 0.75, 0.0)
		for l in 8:
			var side := 1.0 if l % 2 == 0 else -1.0
			var y0 := CELL_H - 18.0 - l * 11.0
			var length := _rng.randf_range(34.0, 52.0) * (1.0 - 0.04 * l)
			var steps := 10
			for i in 1 + steps:
				var t := float(i) / steps
				var at := Vector2(
					x0 + side * t * length * 0.95, y0 - t * length * 0.55 + t * t * length * 0.5
				)
				var half := 6.0 * sin(PI * (0.15 + 0.85 * t)) * (1.0 - 0.1 * l * 0.3)
				_ellipse(
					strip,
					at.x,
					at.y,
					maxf(half, 1.0),
					maxf(half * 0.7, 1.0),
					0.0,
					0.65 + 0.3 * t,
					1.0
				)
	for p in plants:
		var x0 := (p + 0.5) * CELL_W / plants
		for t in 5:
			_stroke(strip, Vector2(x0, 14.0), Vector2(x0 + (t - 2) * 3.0, 2.0), 0.7, 0.9, 1.0, 1.0)
	var canopy := cell_origin(style, 1)
	for i in 10:
		_ellipse(
			canopy,
			_rng.randf_range(0.0, CELL_W),
			_rng.randf_range(0.0, CELL_H),
			22.0,
			6.0,
			_rng.randf_range(-0.7, 0.7),
			_rng.randf_range(0.6, 1.0),
			1.0
		)


func _stubble(style: int) -> void:
	var strip := cell_origin(style, 0)
	for i in 70:
		var x := _rng.randf_range(2.0, CELL_W - 2.0)
		var top := _rng.randf_range(24.0, 70.0)
		_stroke(
			strip,
			Vector2(x, CELL_H),
			Vector2(x + _rng.randf_range(-3.0, 3.0), CELL_H - top),
			1.2,
			0.55,
			0.95,
			0.6
		)
