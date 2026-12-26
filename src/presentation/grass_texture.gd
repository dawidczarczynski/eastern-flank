class_name GrassTexture
extends RefCounted
## Procedural grass-blade alpha card for the grass clumps (TASK-057): a fan of tapered, slightly
## bent blades rooted along the bottom edge. Alpha is 0/1 (alpha scissor). The colour is a neutral
## grey luminance with only a mild root-to-tip ramp: the hue comes from the per-instance colour
## and the root darkening from grass.gdshader. The top row is the blade tip (UV.y = 0), the
## bottom row the root.

const BLADES := 14
const ROOT_COLOR := Color(0.85, 0.85, 0.85)
const TIP_COLOR := Color(1.0, 1.0, 1.0)
const FLOWER_STEMS_MIN := 5
const FLOWER_STEMS_MAX := 7
const REED_BLADES_MIN := 9
const REED_BLADES_MAX := 12
## Half width of a reed stem at its root, pixels of a 128 card (a roll between the two).
const REED_HALF_PX := Vector2(2.2, 3.2)
## The far reed impostor card: stems across the card, their half width and how far below the top
## their tips stand (share of the card).
const REED_IMPOSTOR_STEMS := 40
const REED_IMPOSTOR_HALF_PX := Vector2(2.6, 3.8)
const REED_IMPOSTOR_TIP := Vector2(0.0, 0.25)
## How much lower the tips stand at the card's side edges (share of the card, squared falloff from
## the middle): each card is a mound, so overlapping cards make an uneven belt, not boxes.
const REED_IMPOSTOR_SHOULDER := 0.5
const REED_IMPOSTOR_HEADS := 9
## Seed head colour #5a4433 (sRGB; the card is sampled as source_color).
const REED_HEAD_COLOR := Color(0.353, 0.267, 0.2, 1.0)
const LILY_PAD_COLOR := Color(0.3, 0.52, 0.16)
const LILY_EDGE_COLOR := Color(0.16, 0.34, 0.09)
const LILY_FLOWER_COLOR := Color(0.95, 0.9, 0.92)
const LILY_HEART_COLOR := Color(0.95, 0.78, 0.2)


## An RGBA8 card of `size` x `size` pixels with mipmaps; `seed_value` varies the blade layout.
static func card(size: int, seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(size, size, true, Image.FORMAT_RGBA8)
	image.fill(Color(TIP_COLOR, 0.0))
	for b in BLADES:
		var root_x := (0.06 + 0.88 * (float(b) + rng.randf() * 0.8) / BLADES) * size
		var height := (0.45 + 0.55 * rng.randf()) * size
		var half_width := (0.025 + 0.02 * rng.randf()) * size
		var lean := (rng.randf() * 2.0 - 1.0) * 0.14 * size
		var shade := 0.92 + 0.08 * rng.randf()
		var rows := int(height)
		for row in rows:
			var t := float(row) / rows  # 0 root .. 1 tip
			var y := size - 1 - row
			var x_center := root_x + lean * t * t
			var half := maxf(half_width * (1.0 - t), 0.0) + 0.3
			var color := ROOT_COLOR.lerp(TIP_COLOR, clampf(float(row) / size * 1.6, 0.0, 1.0))
			color = Color(color.r * shade, color.g * shade, color.b * shade, 1.0)
			for x in range(
				maxi(int(floor(x_center - half)), 0), mini(int(ceil(x_center + half)), size - 1) + 1
			):
				if absf(x + 0.5 - x_center) <= half:
					image.set_pixel(x, y, color)
	image.generate_mipmaps()
	return image


## A flower card (TASK-070) of `size` x `size` pixels with mipmaps: 5-7 thin stems with a blossom
## disc at each tip in the top 35 % of the card. R = shade (0.6-1.0), G = blossom mask (1 on
## blossoms, 0 on stems), B = 0, A = coverage (0 or 1). grass.gdshader (flower_mode) colours it.
static func flower_card(size: int, seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(size, size, true, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var unit := size / 128.0
	var stems := rng.randi_range(FLOWER_STEMS_MIN, FLOWER_STEMS_MAX)
	for b in stems:
		var root_x := (0.1 + 0.8 * (float(b) + rng.randf() * 0.8) / stems) * size
		var radius := (3.0 + 3.0 * rng.randf()) * unit
		var tip_y := radius + 0.29 * rng.randf() * size
		var lean := (rng.randf() * 2.0 - 1.0) * 0.1 * size
		var shade := 0.6 + 0.4 * rng.randf()
		var rows := int(size - 1 - tip_y)
		for row in rows:
			var t := float(row) / rows
			var y := size - 1 - row
			var x_center := root_x + lean * t * t
			for x in range(
				maxi(int(floor(x_center - 1.0)), 0), mini(int(ceil(x_center + 1.0)), size - 1) + 1
			):
				if absf(x + 0.5 - x_center) <= 0.9 * unit + 0.2:
					image.set_pixel(x, y, Color(shade * 0.8, 0.0, 0.0, 1.0))
		var tip_x := root_x + lean
		for y in range(
			maxi(int(floor(tip_y - radius)), 0), mini(int(ceil(tip_y + radius)), size - 1) + 1
		):
			for x in range(
				maxi(int(floor(tip_x - radius)), 0), mini(int(ceil(tip_x + radius)), size - 1) + 1
			):
				if Vector2(x + 0.5 - tip_x, y + 0.5 - tip_y).length() <= radius:
					image.set_pixel(x, y, Color(shade, 1.0, 0.0, 1.0))
	image.generate_mipmaps()
	return image


## A reed card (TASK-108e) of `size` x `size` pixels with mipmaps: 5-7 thin, tall, almost straight
## blades, 2-3 of them with a darker brown seed head near the tip. Blades are neutral grey (RGB
## equal, tinted by the instance colour); seed heads carry their own brown (R > B), which
## grass.gdshader (reed_mode) leaves untinted. Alpha is 0 or 1.
static func reed_card(size: int, seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(size, size, true, Image.FORMAT_RGBA8)
	image.fill(Color(TIP_COLOR, 0.0))
	var unit := size / 128.0
	var blades := rng.randi_range(REED_BLADES_MIN, REED_BLADES_MAX)
	var heads := rng.randi_range(2, 3)
	for b in blades:
		var root_x := (0.08 + 0.84 * (float(b) + 0.2 + rng.randf() * 0.6) / blades) * size
		var tip_y := (0.0 + 0.12 * rng.randf()) * size
		var lean := (rng.randf() * 2.0 - 1.0) * 0.06 * size
		var half := lerpf(REED_HALF_PX.x, REED_HALF_PX.y, rng.randf()) * unit
		var shade := 0.85 + 0.15 * rng.randf()
		var rows := int(size - 1 - tip_y)
		for row in rows:
			var t := float(row) / rows
			var y := size - 1 - row
			var x_center := root_x + lean * t * t
			var w := maxf(half * (1.0 - 0.8 * t * t), 0.6 * unit)
			var color := ROOT_COLOR.lerp(TIP_COLOR, t) * shade
			color.a = 1.0
			for x in range(
				maxi(int(floor(x_center - w)), 0), mini(int(ceil(x_center + w)), size - 1) + 1
			):
				if absf(x + 0.5 - x_center) <= w:
					image.set_pixel(x, y, color)
		if b < heads:
			var head_len := (14.0 + 4.0 * rng.randf()) * unit
			var head_half := (2.8 + 0.8 * rng.randf()) * unit
			var tip_x := root_x + lean
			for y in range(maxi(int(tip_y), 0), mini(int(ceil(tip_y + head_len)), size - 1) + 1):
				var u := (y - tip_y) / head_len  # 0 at the tip .. 1 at the base of the head
				var w := head_half * sin(clampf(u, 0.0, 1.0) * PI * 0.85 + 0.15) * 1.0
				for x in range(
					maxi(int(floor(tip_x - w)), 0), mini(int(ceil(tip_x + w)), size - 1) + 1
				):
					if absf(x + 0.5 - tip_x) <= w:
						image.set_pixel(x, y, REED_HEAD_COLOR)
	image.generate_mipmaps()
	return image


## The far reed impostor card: a dense mound of stems (REED_IMPOSTOR_STEMS across the card, tips
## at a ragged height falling towards the sides, a few seed heads) whose lower part is solid, so
## its small mips still pass the alpha scissor and a far reed belt does not dissolve. Colours as
## reed_card; mipmaps generated.
static func reed_impostor_card(
	size: int, seed_value: int, shoulder := REED_IMPOSTOR_SHOULDER
) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(size, size, true, Image.FORMAT_RGBA8)
	image.fill(Color(TIP_COLOR, 0.0))
	var unit := size / 128.0
	var tips: Array[Vector2] = []
	for b in REED_IMPOSTOR_STEMS:
		var root_x := (float(b) + 0.25 + 0.5 * rng.randf()) / REED_IMPOSTOR_STEMS * size
		var side := absf(2.0 * root_x / size - 1.0)
		var tip_y := (
			(lerpf(REED_IMPOSTOR_TIP.x, REED_IMPOSTOR_TIP.y, rng.randf()) + shoulder * side * side)
			* size
		)
		var lean := (rng.randf() * 2.0 - 1.0) * 0.05 * size
		var half := lerpf(REED_IMPOSTOR_HALF_PX.x, REED_IMPOSTOR_HALF_PX.y, rng.randf()) * unit
		var shade := 0.85 + 0.15 * rng.randf()
		var rows := int(size - 1 - tip_y)
		for row in rows:
			var t := float(row) / rows
			var y := size - 1 - row
			var x_center := root_x + lean * t * t
			var w := maxf(half * (1.0 - 0.7 * t * t * t * t), 0.8 * unit)
			var color := ROOT_COLOR.lerp(TIP_COLOR, t) * shade
			color.a = 1.0
			for x in range(
				maxi(int(floor(x_center - w)), 0), mini(int(ceil(x_center + w)), size - 1) + 1
			):
				if absf(x + 0.5 - x_center) <= w:
					image.set_pixel(x, y, color)
		tips.append(Vector2(root_x + lean, tip_y))
	for k in REED_IMPOSTOR_HEADS:
		# Heads on the middle stems (the mound's top).
		var tip := tips[rng.randi_range(tips.size() / 4, tips.size() * 3 / 4)]
		var head_len := (12.0 + 4.0 * rng.randf()) * unit
		var head_half := (2.8 + 0.8 * rng.randf()) * unit
		for y in range(maxi(int(tip.y), 0), mini(int(ceil(tip.y + head_len)), size - 1) + 1):
			var u := (y - tip.y) / head_len
			var w := head_half * sin(clampf(u, 0.0, 1.0) * PI * 0.85 + 0.15)
			for x in range(
				maxi(int(floor(tip.x - w)), 0), mini(int(ceil(tip.x + w)), size - 1) + 1
			):
				if absf(x + 0.5 - tip.x) <= w:
					image.set_pixel(x, y, REED_HEAD_COLOR)
	image.generate_mipmaps()
	return image


## The water lily card (TASK-223k): two floating pads with a notch and a pale flower, on a
## transparent ground; the mip chain is generated.
static func lily_card(size: int, seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(size, size, true, Image.FORMAT_RGBA8)
	image.fill(Color(LILY_EDGE_COLOR, 0.0))
	var pads: Array[Vector3] = [
		Vector3(0.36, 0.4, 0.3), Vector3(0.68, 0.62, 0.26), Vector3(0.62, 0.2, 0.14)
	]
	for pad in pads:
		var centre := Vector2(pad.x, pad.y) * size
		var radius := pad.z * size
		var notch := rng.randf() * TAU
		for y in range(maxi(int(centre.y - radius) - 1, 0), mini(int(centre.y + radius) + 2, size)):
			for x in range(
				maxi(int(centre.x - radius) - 1, 0), mini(int(centre.x + radius) + 2, size)
			):
				var d := Vector2(x + 0.5, y + 0.5) - centre
				var r := d.length() / radius
				if r > 1.0:
					continue
				if absf(angle_difference(d.angle(), notch)) < 0.22 and r > 0.08:
					continue
				var vein := 0.9 + 0.1 * cos(d.angle() * 9.0 + notch)
				image.set_pixel(x, y, LILY_EDGE_COLOR.lerp(LILY_PAD_COLOR, 1.0 - r * r) * vein)
	# A pale flower with a yellow heart on the larger pad.
	var flower := Vector2(0.4, 0.34) * size
	for y in range(int(flower.y) - 9, int(flower.y) + 10):
		for x in range(int(flower.x) - 9, int(flower.x) + 10):
			var r := Vector2(x + 0.5, y + 0.5).distance_to(flower) / (size * 0.05)
			if r < 1.0 and x >= 0 and y >= 0 and x < size and y < size:
				image.set_pixel(x, y, LILY_HEART_COLOR if r < 0.4 else LILY_FLOWER_COLOR)
	for y in size:
		for x in size:
			var c := image.get_pixel(x, y)
			if c.a > 0.5:
				image.set_pixel(x, y, Color(c.r, c.g, c.b, 1.0))
	image.generate_mipmaps()
	return image
