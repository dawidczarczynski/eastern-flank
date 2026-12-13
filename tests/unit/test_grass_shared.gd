extends TestCase
## The shared grass helpers (GrassPlanner, TASK-057 / TASK-070 / TASK-108e), the clump heights
## (GpuGrassField.max_clump_height) and the reed cards (GrassTexture).

const K := GrassPlanner.Kind


func after_each() -> void:
	LookPreset.reset()
	VisualScale.reset()


func test_kind_heights_and_max_clump_height() -> void:
	var m := LookPreset.meadow()
	assert_eq(K.REED, 4)
	assert_eq(GrassPlanner.kind_height(K.SHORT, m), 1.0)
	assert_eq(GrassPlanner.kind_height(K.REED, m), m["reed_height"])
	assert_eq(GrassPlanner.kind_height(K.TALL, m), m["tall_height"])
	var tallest := maxf(
		maxf(m["tall_height"], m["dry_stalk_height"]),
		maxf(m["nettle_height"], (m["flower_height"] as Vector2).y)
	)
	tallest = maxf(tallest, m["reed_height"])
	var expected := (
		(
			GpuGrassField.CARD_HEIGHT
			* VisualScale.grass_scale()
			* (GrassPlanner.SCALE_MIN + GrassPlanner.SCALE_RANGE)
			* tallest
		)
		+ Wind.MAX_OFFSET
	)
	assert_true(absf(GpuGrassField.max_clump_height() - expected) < 1e-6)


func test_hash01_is_deterministic_and_in_range() -> void:
	assert_eq(GrassPlanner.hash01(1.5, 2.5, 1), GrassPlanner.hash01(1.5, 2.5, 1))
	assert_true(GrassPlanner.hash01(1.5, 2.5, 1) != GrassPlanner.hash01(1.5, 2.5, 2))
	for i in 100:
		var h := GrassPlanner.hash01(i * 0.37, i * 1.13, 3)
		assert_true(h >= 0.0 and h < 1.0)


func test_moisture_k_matches_the_value_noise_map_view_used() -> void:
	for p in [Vector2(0.3, 0.7), Vector2(-4.2, 9.9), Vector2(12.0, -3.3)]:
		var expected := TerrainNoise.value_noise(p.x * 0.9, p.y * 0.9, 97.0)
		assert_eq(GroundNoise.moisture_k(p.x, p.y), expected)


func test_reed_card() -> void:
	var a := GrassTexture.reed_card(128, 5)
	var b := GrassTexture.reed_card(128, 5)
	assert_eq(a.get_data(), b.get_data())
	var covered := 0
	var top := 0
	var heads := 0
	for y in 128:
		for x in 128:
			var c := a.get_pixel(x, y)
			assert_true(c.a == 0.0 or c.a == 1.0)
			if c.a == 1.0:
				covered += 1
				if y < 13:
					top += 1
				if c.r - c.b > 0.05:
					heads += 1
	var share := float(covered) / (128 * 128)
	assert_true(share >= 0.15 and share <= 0.40, "coverage %f" % share)
	assert_true(top > 0, "blades reach the top rows")
	assert_true(heads > 0, "seed heads are brown")


## The far reed impostor card: a dense mound of stems that stays opaque in its small mips (a far
## belt must not dissolve), with a ragged top and seed heads.
func test_reed_impostor_card() -> void:
	var a := GrassTexture.reed_impostor_card(128, 5)
	assert_eq(a.get_data(), GrassTexture.reed_impostor_card(128, 5).get_data())
	assert_true(a.has_mipmaps())
	var lower := 0
	var top := 0
	var heads := 0
	for y in 128:
		for x in 128:
			var c := a.get_pixel(x, y)
			if c.a == 1.0:
				if y >= 64:
					lower += 1
				if y < 13:
					top += 1
				if c.r - c.b > 0.05:
					heads += 1
	assert_true(lower > 0.75 * 64 * 128, "a dense lower half (%d)" % lower)
	assert_true(top > 0 and top < 0.5 * 13 * 128, "a ragged top (%d)" % top)
	assert_true(heads > 0, "seed heads")
	# Mip 4 (8 x 8): the lower middle still passes the alpha scissor (0.5).
	var mip := a.duplicate() as Image
	mip.resize(8, 8, Image.INTERPOLATE_BILINEAR)
	for x in range(2, 6):
		assert_true(mip.get_pixel(x, 6).a >= 0.5, "column %d of a small mip stays opaque" % x)
