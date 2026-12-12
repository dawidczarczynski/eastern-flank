extends TestCase
## TASK-234: the baked far sun shadow – its GDScript reference (FarShadowMap: the march of
## assets/shaders/far_shadow_bake.glsl) on a small fixture with a ridge and a forest edge, the
## shared hand-over band of the receiver shaders, and the cascade setup with / without the bake.

const LOW := GraphicsQuality.Level.LOW
const HIGH := GraphicsQuality.Level.HIGH
const INCLUDE := "res://assets/shaders/far_shadow.gdshaderinc"
const BAKE := "res://assets/shaders/far_shadow_bake.glsl"
const RECEIVERS: Array[String] = [
	"res://assets/shaders/terrain.gdshader",
	"res://assets/shaders/canopy.gdshader",
	"res://assets/shaders/forest_impostor.gdshader",
	"res://assets/shaders/tree_impostor.gdshader",
]
## World units of the fixture: 1 unit = 100 m, a 20 x 20 unit lattice of 1-unit cells.
const METRES := 100.0
const CELLS := 20
## A texel of 0.05 units (5 m).
const TEXEL := 0.05


func after_each() -> void:
	VisualScale.reset()


## Flat ground at 0 with a ridge of `ridge` along z at x = 10 (one row of vertices: a tent from
## x = 9 to 11); forest (lift `lift`) west of x = `forest_end` on the stand mask; the sun in the
## west (towards -x), 45 degrees high.
static func _fixture(ridge: float, lift: float, forest_end: float) -> FarShadowMap:
	var heights := PackedFloat32Array()
	heights.resize((CELLS + 1) * (CELLS + 1))
	for j in CELLS + 1:
		heights[j * (CELLS + 1) + 10] = ridge
	var height_image := Image.create_from_data(
		CELLS + 1, CELLS + 1, false, Image.FORMAT_RF, heights.to_byte_array()
	)
	var per_unit := 4.0
	var side := int(CELLS * per_unit)
	var mask := PackedByteArray()
	mask.resize(side * side)
	for j in side:
		for i in side:
			mask[j * side + i] = 255 if (i + 0.5) / per_unit < forest_end else 0
	var mask_image := Image.create_from_data(side, side, false, Image.FORMAT_L8, mask)
	return FarShadowMap.of(
		height_image,
		Vector2.ZERO,
		1.0,
		Vector2i(CELLS, CELLS),
		-100.0,
		mask_image,
		Vector2.ZERO,
		per_unit,
		lift,
		Vector3(-1.0, 1.0, 0.0)
	)


## Visibility of the ground at x (z = 10) as the shaders read it (the march of one texel).
static func _ground_visibility(map: FarShadowMap, x: float) -> float:
	return _visibility_at(map, x, map.lattice_height(x, 10.0) + map.canopy(x, 10.0))


static func _visibility_at(map: FarShadowMap, x: float, y: float) -> float:
	var light := map.light_height(
		x, 10.0, TEXEL, map.march_steps(TEXEL), map.bias(TEXEL, METRES), map.floor_height(METRES)
	)
	return FarShadowMap.visibility(y, light, FarShadowMap.SOFT_M / METRES)


func test_ridge_shadows_its_lee_side_as_far_as_the_sun_reaches() -> void:
	var map := _fixture(2.0, 0.0, -1.0)
	# 45 degree sun: the 2-unit ridge at x = 10 throws its shadow to x = 12 (less the bias).
	for x in [10.3, 10.8, 11.3, 11.7]:
		assert_true(_ground_visibility(map, x) < 0.05, "lee side at x = %s is shaded" % x)
	for x in [12.25, 13.0, 15.0]:
		assert_true(_ground_visibility(map, x) > 0.95, "beyond the shadow at x = %s is lit" % x)
	for x in [5.0, 8.0, 9.5, 10.0]:
		assert_true(_ground_visibility(map, x) > 0.95, "sun side at x = %s is lit" % x)


func test_forest_edge_shadows_the_field_behind_it() -> void:
	var map := _fixture(0.0, 0.5, 5.0)
	# A 0.5-unit canopy ending at x = 5: its shadow covers the field to x = 5.5.
	for x in [5.1, 5.2, 5.3]:
		assert_true(_ground_visibility(map, x) < 0.05, "field at x = %s is shaded" % x)
	for x in [5.65, 6.0, 8.0]:
		assert_true(_ground_visibility(map, x) > 0.95, "field at x = %s is lit" % x)
	# The canopy top sees the sun; a point inside the stand below the crowns does not.
	assert_true(_ground_visibility(map, 3.0) > 0.95, "canopy top lit")
	assert_true(_visibility_at(map, 3.0, 0.1) < 0.05, "forest floor shaded")
	# On the sun side of the forest the field is lit.
	assert_true(_ground_visibility(map, 0.0) > 0.95)


## TASK-195a: a 10 m building (0.1 units, 40 x 40 m) on the flat fixture throws its shadow
## 10 / tan(45 deg) = 10 m down-sun, within one texel (the level bias takes ~one texel off); the
## roof image holds the top where it stands.
func test_a_building_casts_its_height_over_tan_elevation() -> void:
	var map := _fixture(0.0, 0.0, -1.0)
	var rect := Rect2(0.0, 0.0, float(CELLS), float(CELLS))
	var corners := PackedVector2Array(
		[Vector2(9.8, 9.8), Vector2(10.2, 9.8), Vector2(10.2, 10.2), Vector2(9.8, 10.2)]
	)
	var image := FarShadowMap.roof_image(rect, TEXEL, corners, PackedFloat32Array([0.1]))
	map.set_roofs(image, rect.position, 1.0 / TEXEL)
	assert_true(absf(map.roof(10.0, 10.0) - 0.1) < 1e-6)
	assert_eq(map.roof(9.5, 10.0), FarShadowMap.NONE)
	assert_true(absf(map.caster_span().y - 0.1) < 1e-6)
	# The sun in the west at 45 degrees: shaded from the east wall (x = 10.2) to 10.3 (+- a texel).
	var end := 10.2 + 0.1 / map.tan_elevation
	var lit_from := -1.0
	for n in 60:
		var x := 10.2 + (n + 0.5) * TEXEL * 0.25
		if _ground_visibility(map, x) > 0.5:
			lit_from = x
			break
	assert_true(
		absf(lit_from - end) <= TEXEL + 1e-4, "shadow ends at %.3f, expected %.3f" % [lit_from, end]
	)
	assert_true(_ground_visibility(map, 10.22) < 0.1, "behind the building is shaded")
	assert_true(_ground_visibility(map, 9.7) > 0.95, "the sun side is lit")


func test_bake_is_the_march_of_every_texel_centre() -> void:
	var map := _fixture(2.0, 0.5, 5.0)
	var level := FarShadowMap.level_of(Rect2(9.0, 9.0, 4.0, 1.0), 0.25)
	assert_eq(level["size"], Vector2i(16, 4))
	var baked := map.bake(level, METRES)
	assert_eq(baked.size(), 64)
	var steps := map.march_steps(0.25)
	var bias := map.bias(0.25, METRES)
	var floor_y := map.floor_height(METRES)
	for index in [0, 7, 21, 63]:
		var i: int = index % 16
		var j: int = index / 16
		var expected := map.light_height(
			9.0 + (i + 0.5) * 0.25, 9.0 + (j + 0.5) * 0.25, 0.25, steps, bias, floor_y
		)
		assert_true(is_equal_approx(baked[index], expected), "texel %d" % index)


func test_march_covers_the_longest_shadow_and_nothing_rises_without_casters() -> void:
	var map := _fixture(2.0, 0.5, 5.0)
	# Caster span 0 .. 2.5 units at tan 1: at least 2.5 units of march.
	assert_true(map.march_steps(TEXEL) * TEXEL >= 2.5)
	var flat := _fixture(0.0, 0.0, -1.0)
	# No caster up-sun: the floor, a finite FLOOR_M under the lowest caster (no NONE in the bake,
	# so the linear filter next to a shading texel ramps over one texel instead of a lit fringe).
	var floor_y := flat.floor_height(METRES)
	assert_true(is_equal_approx(floor_y, flat.caster_span().x - FarShadowMap.FLOOR_M / METRES))
	var light := flat.light_height(10.0, 10.0, TEXEL, 10, flat.bias(TEXEL, METRES), floor_y)
	assert_true(is_equal_approx(light, floor_y), "the floor where nothing casts")
	var soft := FarShadowMap.SOFT_M / METRES
	assert_eq(FarShadowMap.visibility(flat.caster_span().x, light, soft), 1.0, "lowest ground lit")


func test_level_texels_grow_to_keep_a_side_within_the_cap() -> void:
	var level := FarShadowMap.level_of(Rect2(0.0, 0.0, 1000.0, 10.0), 0.01)
	var size: Vector2i = level["size"]
	assert_true(size.x <= FarShadowMap.MAX_SIDE, "side %d" % size.x)
	assert_true(float(level["texel"]) > 0.01)


## The receivers hand over with Godot's own shadow fade: smoothstep over
## [fade_start x near, near] of view depth, the same expression in every receiver shader.
func test_hand_over_band_is_godots_shadow_fade_in_every_receiver() -> void:
	var hand_over := FarSunShadow.band(10.0, 0.8)
	assert_eq(hand_over, Vector2(8.0, 10.0))
	assert_eq(FarShadowMap.band_weight(8.0, 8.0, 10.0), 0.0)
	assert_eq(FarShadowMap.band_weight(10.0, 8.0, 10.0), 1.0)
	assert_true(is_equal_approx(FarShadowMap.band_weight(9.0, 8.0, 10.0), 0.5))
	var include := FileAccess.get_file_as_string(INCLUDE)
	assert_true(
		include.contains("return smoothstep(far_shadow_band.x, far_shadow_band.y, view_depth);"),
		"the band expression"
	)
	assert_eq(include.count("smoothstep(far_shadow_band"), 1, "one band expression")
	for path in RECEIVERS:
		var code := FileAccess.get_file_as_string(path)
		assert_true(code.contains('#include "%s"' % INCLUDE), "%s includes the far shadow" % path)
		assert_true(code.contains("far_shadow_amount("), "%s reads the far shadow" % path)
		assert_true(code.contains(", -VERTEX.z);"), "%s passes its view depth" % path)
		assert_false(code.contains("far_shadow_band"), "%s has no band of its own" % path)


## The bake shader and the reference march the same way (the parameter block FarSunShadow fills).
func test_bake_shader_marches_as_the_reference() -> void:
	var code := FileAccess.get_file_as_string(BAKE)
	assert_true(
		code.contains("caster(p + P.sun.xy * d) - d * P.sun.z - P.extra.x"), "march expression"
	)
	assert_true(code.contains("vec2 p = P.level.xy + (vec2(id) + 0.5) * P.level.z;"))
	assert_true(code.contains("texelFetch(forest_mask, t, 0).r < 0.5"), "stand mask threshold")
	assert_true(code.contains("float light_height = P.extra.y;"), "starts at the level's floor")
	assert_eq(FarSunShadow.PARAMS_BYTES, 7 * 16)
	assert_true(code.contains("return max(lattice_height(p) + canopy(p), roof(p));"), "roofs cast")
	assert_true(code.contains("texelFetch(roofs, t, 0).r"), "nearest roof texel")


## The GPU bake of the fixture against FarShadowMap.bake, texel by texel: within one texel's rise
## (a shadow edge within one texel). Skipped without a RenderingDevice (headless runs).
func test_gpu_bake_matches_the_reference() -> void:
	if RenderingServer.get_rendering_device() == null:
		return
	var map := _fixture(2.0, 0.5, 5.0)
	var shadow := FarSunShadow.new()
	var area := Rect2(8.0, 8.0, 5.0, 4.0)
	assert_true(shadow.start(map, area, Rect2(), 5.0, 5.0, METRES), "started")
	assert_true(shadow.is_done(), "the render thread is the main thread here")
	var level: Dictionary = shadow.levels()[0]
	var gpu := shadow.read_level(0)
	var reference := map.bake(level, METRES)
	assert_eq(gpu.size(), reference.size(), "the whole level")
	var tolerance := float(level["texel"]) * map.tan_elevation + 1e-4
	var beyond := 0
	for n in mini(gpu.size(), reference.size()):
		if absf(gpu[n] - reference[n]) > tolerance:
			beyond += 1
	assert_eq(beyond, 0, "texels beyond one texel's rise")
	shadow.free_all()


## The hand-over band starts before the canopy shell (which no longer casts once baked) fades in,
## and the cascades reach past the impostors (which still cast): `shadow_near_fade_start_true` x
## `shadow_near_distance_true_m` <= shell_fade.x x impostor_range_m <= shadow_near_distance_true_m.
func test_hand_over_starts_before_the_shell_stands_in_for_the_impostors() -> void:
	var high := GraphicsQuality.features(HIGH)
	var near: float = high["shadow_near_distance_true_m"]
	var hand_over := FarSunShadow.band(near, high["shadow_near_fade_start_true"])
	var vegetation := LookPreset.vegetation()
	var impostors: float = vegetation["impostor_range_m"]
	var shell_from: float = (vegetation["shell_fade"] as Vector2).x * impostors
	assert_true(
		hand_over.x <= shell_from, "band %s from, shell from %s" % [hand_over.x, shell_from]
	)
	assert_true(impostors <= near, "impostors %s cast within the cascades %s" % [impostors, near])


func test_without_a_rendering_device_nothing_is_baked() -> void:
	if RenderingServer.get_rendering_device() != null:
		return  # a GPU run: the bake is available there
	assert_false(FarSunShadow.available())
	var shadow := FarSunShadow.new()
	var map := _fixture(2.0, 0.5, 5.0)
	assert_false(shadow.start(map, Rect2(0, 0, 20, 20), Rect2(), 4.0, 16.0, METRES))
	assert_false(shadow.is_done())


func test_cascades_reach_only_the_near_range_once_baked() -> void:
	var sun := DirectionalLight3D.new()
	var high := GraphicsQuality.features(HIGH)
	assert_true(high["far_shadow"])
	assert_false(GraphicsQuality.features(LOW)["far_shadow"])
	assert_eq(high["shadow_near_distance_true_m"], 1500.0)
	VisualScale.apply(VisualScale.TRUE_PRESET)
	GraphicsQuality.apply_sun(sun, high, true)
	assert_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS)
	assert_true(is_equal_approx(sun.directional_shadow_max_distance, MapScale.to_units(1500.0)))
	assert_true(is_equal_approx(sun.directional_shadow_split_1, high["shadow_near_split_true"]))
	assert_true(
		is_equal_approx(sun.directional_shadow_fade_start, high["shadow_near_fade_start_true"])
	)
	# No bake (no GPU compute): today's far cascade in four splits.
	GraphicsQuality.apply_sun(sun, high, false)
	assert_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	assert_true(is_equal_approx(sun.directional_shadow_fade_start, 0.8))
	assert_true(
		is_equal_approx(
			sun.directional_shadow_max_distance,
			MapScale.to_units(high["shadow_max_distance_true_m"])
		)
	)
	# Outside `true` the bake changes nothing.
	VisualScale.reset()
	GraphicsQuality.apply_sun(sun, high, true)
	assert_eq(sun.directional_shadow_max_distance, 80.0)
	assert_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	sun.free()
	# A sun never baked keeps its own mode and fade (apply_sun only undoes its own cut).
	var own := DirectionalLight3D.new()
	own.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	own.directional_shadow_fade_start = 0.5
	VisualScale.apply(VisualScale.TRUE_PRESET)
	GraphicsQuality.apply_sun(own, high)
	assert_eq(own.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS)
	assert_true(is_equal_approx(own.directional_shadow_fade_start, 0.5))
	own.free()


## TASK-243: the baked forest edge is as long as the cascades' (a Monte Carlo of the fill's
## trees along a stand edge: the shadow tips reach 28 m past the edge at the 37.9 degree sun,
## 24 m x the mean height scale 1.05 / tan). The caster is the mean real tree height, not above it.
func test_the_canopy_caster_is_the_fills_mean_tree_height() -> void:
	var mean_scale := (ForestFill.SCALE_MIN + ForestFill.SCALE_RANGE * 0.5) * (0.9 + 0.3 * 0.5)
	var share := float(LookPreset.vegetation()["far_shadow_canopy_share"])
	assert_true(
		absf(share - mean_scale) < 0.02, "share %s, mean tree scale %s" % [share, mean_scale]
	)
	var reach_m := FarSunShadow.canopy_lift() * MapScale.metres_per_unit
	var tan_sun := tan(deg_to_rad(float(LookPreset.sun()["elevation_deg"])))
	var edge_reach := reach_m / tan_sun
	assert_true(edge_reach > 24.0 and edge_reach < 34.0, "edge shadow reach %s m" % edge_reach)
