class_name LeafTexture
extends RefCounted
## Procedural alpha cards for the real-size tree crowns (TASK-060, TASK-135: a card is metres
## wide): `small_leaves` many small broad leaves over a disc (birch, oak, alder), `small_needles`
## many short needle twigs (pine, spruce). Alpha is 0 or 1 (alpha scissor).
## The colour is a neutral grey luminance: the hue comes from the species colour and the
## per-instance variation in foliage.gdshader. Transparent pixels carry the mean leaf grey so
## filtering and mipmaps do not darken or lighten the cut edges.

const SMALL_LEAVES := 140
const SMALL_TWIGS := 44
const BACKGROUND := 0.8


## An RGBA8 card of many small leaves (real-size crowns, TASK-135: a card is metres wide there),
## scattered over a disc, `size` x `size` pixels with mipmaps.
static func small_leaves(size: int, seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := _blank(size)
	var n := float(size)
	for i in SMALL_LEAVES:
		var r := sqrt(rng.randf()) * 0.4 * n
		var angle := rng.randf() * TAU
		var base := Vector2(n * 0.5, n * 0.5) + Vector2(cos(angle), sin(angle)) * r
		var direction := angle + (rng.randf() * 2.0 - 1.0) * 1.2
		var length := (0.07 + 0.05 * rng.randf()) * n
		var width := length * (0.45 + 0.15 * rng.randf())
		# A wide spread of shades: leaves deeper in the spray are darker.
		var shade := 0.55 + 0.45 * rng.randf()
		_leaf(image, base, Vector2(cos(direction), sin(direction)), length, width, shade)
	image.generate_mipmaps()
	return image


## An RGBA8 card of many short needle twigs (real-size conifer crowns, TASK-135), `size` x `size`
## pixels with mipmaps.
static func small_needles(size: int, seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := _blank(size)
	var n := float(size)
	for s in SMALL_TWIGS:
		var r := sqrt(rng.randf()) * 0.38 * n
		var angle := rng.randf() * TAU
		var p := Vector2(n * 0.5, n * 0.5) + Vector2(cos(angle), sin(angle)) * r
		var heading := rng.randf() * TAU
		var bend := (rng.randf() * 2.0 - 1.0) * 0.4
		var length := n * (0.16 + 0.12 * rng.randf())
		var steps := int(length / 1.5)
		var twig_shade := 0.5 + 0.4 * rng.randf()
		for step in steps:
			var t := float(step) / steps
			var dir := Vector2(cos(heading + bend * t), sin(heading + bend * t))
			p += dir * 1.5
			var needle := (0.045 + 0.03 * rng.randf()) * n * (1.0 - 0.4 * t)
			for side: float in [-1.0, 1.0]:
				var a := heading + bend * t + side * (0.8 + 0.35 * rng.randf())
				var shade := twig_shade + 0.1 * rng.randf()
				_stroke(image, p, Vector2(cos(a), sin(a)), needle, maxf(1.6, n * 0.014), shade)
	image.generate_mipmaps()
	return image


## Share of opaque pixels of the top mip level.
static func coverage(image: Image) -> float:
	var opaque := 0
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x, y).a > 0.5:
				opaque += 1
	return float(opaque) / (image.get_width() * image.get_height())


static func _blank(size: int) -> Image:
	var image := Image.create(size, size, true, Image.FORMAT_RGBA8)
	image.fill(Color(BACKGROUND, BACKGROUND, BACKGROUND, 0.0))
	return image


## A pointed leaf from `base` along `dir`: half width follows sin(pi t)^0.7, a darker midrib.
static func _leaf(
	image: Image, base: Vector2, dir: Vector2, length: float, width: float, shade: float
) -> void:
	var side := Vector2(-dir.y, dir.x)
	var tip := base + dir * length
	var lo := base.min(tip) - Vector2(width, width)
	var hi := base.max(tip) + Vector2(width, width)
	var size := image.get_width()
	for y in range(maxi(int(lo.y), 0), mini(int(hi.y) + 1, size)):
		for x in range(maxi(int(lo.x), 0), mini(int(hi.x) + 1, size)):
			var d := Vector2(x + 0.5, y + 0.5) - base
			var t := d.dot(dir) / length
			if t < 0.0 or t > 1.0:
				continue
			var across := absf(d.dot(side))
			var half := width * 0.5 * pow(sin(PI * t), 0.7)
			if across > half:
				continue
			var v := shade * (0.88 + 0.12 * t)
			if across < 0.6:
				v *= 0.82
			image.set_pixel(x, y, Color(v, v, v, 1.0))


## A straight stroke of `width` pixels from `from` along `dir` for `length` pixels.
static func _stroke(
	image: Image, from: Vector2, dir: Vector2, length: float, width: float, shade: float
) -> void:
	var to := from + dir * length
	var lo := from.min(to) - Vector2(width, width)
	var hi := from.max(to) + Vector2(width, width)
	var size := image.get_width()
	for y in range(maxi(int(lo.y), 0), mini(int(hi.y) + 1, size)):
		for x in range(maxi(int(lo.x), 0), mini(int(hi.x) + 1, size)):
			var d := Vector2(x + 0.5, y + 0.5) - from
			var t := clampf(d.dot(dir) / length, 0.0, 1.0)
			if d.distance_to(dir * length * t) > width * 0.5 * (1.0 - 0.5 * t):
				continue
			var v := shade * (0.85 + 0.15 * t)
			image.set_pixel(x, y, Color(v, v, v, 1.0))
