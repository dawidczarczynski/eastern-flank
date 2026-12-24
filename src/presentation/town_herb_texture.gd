class_name TownHerbTexture
extends RefCounted
## The cards of the town weeds and flowers (TASK-274c), painted once: a row of TILES square tiles -
## goldenrod in bloom, dry weeds with nettles, and red, yellow and violet bedding flowers. Colours
## as seen (sRGB), alpha 0 / 1 (alpha scissor); no CC0 cards of these plants were at hand.

const TILES := 5
const SIZE := 128
const SEED := 2741

static var _texture: ImageTexture
static var _image: Image


## Paints the cards (a worker, ahead of `texture`).
static func prepare() -> void:
	if _image == null:
		_image = card()


static func texture() -> ImageTexture:
	if _texture == null:
		prepare()
		_texture = ImageTexture.create_from_image(_image)
	return _texture


static func card() -> Image:
	var image := Image.create_empty(SIZE * TILES, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.3, 0.33, 0.14, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	for k in 11:
		_goldenrod(image, 0, (k + 0.5) / 11.0, rng)
	for k in 13:
		_weed(image, SIZE, (k + 0.5) / 13.0, rng)
	var blooms: Array[Color] = [
		Color(0.72, 0.1, 0.09), Color(0.9, 0.66, 0.1), Color(0.5, 0.24, 0.56)
	]
	for n in blooms.size():
		for k in 10:
			_flower(image, SIZE * (2 + n), (k + 0.5) / 10.0, blooms[n], rng)
	image.generate_mipmaps()
	return image


static func _dot(image: Image, left: int, at: Vector2, radius: Vector2, colour: Color) -> void:
	for y in range(maxi(floori(at.y - radius.y), 0), mini(ceili(at.y + radius.y), SIZE - 1) + 1):
		for x in range(
			maxi(floori(at.x - radius.x), 0), mini(ceili(at.x + radius.x), SIZE - 1) + 1
		):
			var d := (Vector2(x + 0.5, y + 0.5) - at) / radius
			if d.length_squared() <= 1.0:
				image.set_pixel(left + x, y, colour)


## A stem from the bottom to `tall` (share of the card) with narrow leaves; returns its tip.
static func _stem(
	image: Image, left: int, x: float, tall: float, colour: Color, rng: RandomNumberGenerator
) -> Vector2:
	var foot := Vector2((0.12 + 0.76 * x) * SIZE, SIZE)
	var lean := (x - 0.5) * 0.35 + rng.randf_range(-0.08, 0.08)
	var tip := foot + Vector2(lean * SIZE * tall, -tall * SIZE)
	var steps := int(tall * SIZE)
	for n in steps:
		var t := float(n) / steps
		var at := foot.lerp(tip, t)
		at.x += (t * t - t) * lean * SIZE * 0.3
		var shade := colour.darkened(0.35 * (1.0 - t))
		_dot(image, left, at, Vector2(1.5, 1.0), shade)
		if n % 7 == 0 and t < 0.85:
			var way := -1.0 if (n / 7) % 2 == 0 else 1.0
			var long := rng.randf_range(7.0, 13.0) * (1.1 - t * 0.6)
			for k in int(long):
				var fall := Vector2(way * k, -k * 0.35 + k * k * 0.03)
				_dot(
					image,
					left,
					at + fall,
					Vector2(1.2, 2.2 * (1.0 - k / long) + 0.6),
					shade.lightened(0.06)
				)
	return tip


static func _goldenrod(image: Image, left: int, x: float, rng: RandomNumberGenerator) -> void:
	var tip := _stem(image, left, x, rng.randf_range(0.6, 0.86), Color(0.31, 0.38, 0.15), rng)
	for n in 9:
		var y := n * 3.2
		var wide := 3.0 + y * 0.42
		for way: float in [-1.0, 1.0]:
			for k in 4:
				var at := tip + Vector2(way * wide * k / 3.0, y - 8.0 + k * k * 0.5)
				var bright := rng.randf_range(0.75, 1.0)
				_dot(
					image,
					left,
					at,
					Vector2(2.0, 1.6),
					Color(0.7 * bright, 0.57 * bright, 0.15 * bright)
				)


static func _weed(image: Image, left: int, x: float, rng: RandomNumberGenerator) -> void:
	var dry := rng.randf()
	var colour := Color(0.27, 0.35, 0.15).lerp(Color(0.52, 0.45, 0.27), dry)
	var tip := _stem(image, left, x, rng.randf_range(0.45, 0.95), colour, rng)
	for n in 6 if dry > 0.4 else 0:
		_dot(
			image,
			left,
			tip + Vector2(rng.randf_range(-2.0, 2.0), n * 2.6),
			Vector2(2.4, 1.8),
			Color(0.42, 0.31, 0.19).lightened(rng.randf() * 0.15)
		)


static func _flower(
	image: Image, left: int, x: float, bloom: Color, rng: RandomNumberGenerator
) -> void:
	var tip := _stem(image, left, x, rng.randf_range(0.5, 0.85), Color(0.22, 0.36, 0.14), rng)
	var size := rng.randf_range(5.0, 8.0)
	_dot(image, left, tip, Vector2(size, size * 0.75), bloom.darkened(0.25))
	_dot(image, left, tip + Vector2(0, -1.5), Vector2(size * 0.75, size * 0.5), bloom)
	_dot(image, left, tip + Vector2(0, -1), Vector2(1.6, 1.3), bloom.lightened(0.4))
