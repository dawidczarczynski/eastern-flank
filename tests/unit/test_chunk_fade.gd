extends TestCase
## The fade-in of chunks built after the first frame (TASK-275n, ChunkFade): a vertex-shader morph
## (terrain) and rise (buildings) driven by a fade 0 -> 1, never a fragment discard.


func test_the_include_is_the_reference_text_and_no_shader_discards_for_it() -> void:
	var include := FileAccess.get_file_as_string("res://assets/shaders/chunk_fade.gdshaderinc")
	assert_true(include.contains(ChunkFade.SHADER_FUNCTIONS), "the include is the reference text")
	for path in [
		"res://assets/shaders/terrain.gdshader", "res://assets/shaders/building_body.gdshaderinc"
	]:
		var code := FileAccess.get_file_as_string(path)
		assert_true(code.contains("chunk_fade.gdshaderinc"), "%s includes the fade" % path)
		assert_true(code.contains("chunk_fade_ease("), "%s eases the fade" % path)
		# A discard in these opaque shaders cost every view 0.5-1.1 ms of GPU (frame suite).
		assert_false(code.contains("discard"), "%s never discards" % path)


func test_a_packed_normal_comes_back_within_a_thousandth() -> void:
	for normal: Vector3 in [
		Vector3.UP,
		Vector3(0.3, 0.9, -0.2).normalized(),
		Vector3(-0.7, 0.5, 0.4).normalized(),
		Vector3(0.0, 0.2, 0.98).normalized(),
	]:
		var back := ChunkFade.unpack_normal(ChunkFade.pack_normal(normal))
		assert_true(back.distance_to(normal) < 2e-3, "%s -> %s" % [normal, back])
	assert_eq(ChunkFade.eased(0.0), 0.0)
	assert_eq(ChunkFade.eased(1.0), 1.0)
	assert_true(ChunkFade.eased(0.25) < 0.25 and ChunkFade.eased(0.75) > 0.75, "soft ends")


func test_a_fade_rises_monotonically_to_done_within_a_second() -> void:
	var fades := ChunkFade.new()
	var node := MeshInstance3D.new()
	var done := [0]
	fades.start(node, func() -> void: done[0] += 1)
	assert_eq(fades.fade_of(node), 0.0, "starts at 0")
	assert_eq(float(node.get_instance_shader_parameter(ChunkFade.PARAM)), 0.0)
	var last := 0.0
	var elapsed := 0.0
	while fades.is_fading(node) and elapsed < 2.0:
		fades.advance(1.0 / 60.0)
		elapsed += 1.0 / 60.0
		assert_true(fades.fade_of(node) >= last, "monotonic")
		last = fades.fade_of(node)
		var param := float(node.get_instance_shader_parameter(ChunkFade.PARAM))
		assert_true(absf(param - last) < 1e-6, "the shader gets the fade")
	assert_true(elapsed <= 1.0, "done after %.2f s" % elapsed)
	assert_eq(float(node.get_instance_shader_parameter(ChunkFade.PARAM)), ChunkFade.DONE)
	assert_eq(done[0], 1, "on_done once")
	# Cancelling (the chunk is freed while it fades) also ends it.
	fades.start(node, func() -> void: done[0] += 1)
	fades.cancel(node)
	assert_false(fades.is_fading(node))
	assert_eq(done[0], 2)
	node.free()
