extends TestCase
## TASK-245: the forest falls apart. The canopy shell's crowns stand only where a fill tree may
## stand, a crown whose hash is exactly 0 is dropped too (the floating shard near the camera), the
## compacted lists never draw a slot the pass did not write this frame, and an untouched damage
## field removes nothing anywhere.
## The shader rules are guarded by source checks; that the GPU hash matches the float32 twin was
## verified by screenshots (the shard is gone), not by a render probe.

const CANOPY := "res://assets/shaders/canopy.gdshader"
const FOREST_CELL := "res://assets/shaders/forest_cell.gdshaderinc"
const FOREST_STAND := "res://assets/shaders/forest_stand.gdshaderinc"


static func _f(x: float) -> float:
	var a := PackedFloat32Array([x])
	return a[0]


static func _fract(x: float) -> float:
	x = _f(x)
	return _f(x - floor(x))


## canopy.gdshader hash22(p).x in float32, one rounding per operation (a GPU without fused
## multiply-adds).
static func hash22_x(p: Vector2) -> float:
	var qx := _fract(_f(p.x * _f(0.1031)))
	var qy := _fract(_f(p.y * _f(0.1030)))
	var qz := _fract(_f(p.x * _f(0.0973)))
	var c := _f(33.33)
	var d := _f(_f(_f(qx * _f(qy + c)) + _f(qy * _f(qz + c))) + _f(qz * _f(qx + c)))
	qx = _f(qx + d)
	qy = _f(qy + d)
	qz = _f(qz + d)
	return _fract(_f(_f(qx + qy) * qz))


## The canopy's rule: a crown is dropped when its hash is at or above what it may keep.
static func crown_dropped(h: float, keep: float) -> bool:
	return h >= keep


func test_some_crowns_hash_to_exactly_zero_and_a_share_of_zero_still_drops_them() -> void:
	var zeros: Array[Vector2] = []
	for j in range(-200, 200):
		for i in range(-200, 200):
			var id := Vector2(i, j)
			if hash22_x(id + Vector2(17.0, 17.0)) == 0.0:
				zeros.append(id)
	# Float32 fracts of products in the thousands: about one crown in two thousand.
	assert_true(zeros.size() > 20, "crowns hashed to 0: %d" % zeros.size())
	for id in zeros:
		assert_true(crown_dropped(0.0, 0.0), "crown %s with no share" % id)
	assert_false(crown_dropped(0.0, 0.5), "a share keeps it")
	var text := FileAccess.get_file_as_string(CANOPY)
	assert_true(text.contains("if (h.x >= keep) {"), "the shader's discard is the rule")
	assert_true(
		text.contains("vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));"),
		"the hash twin"
	)


func test_the_shell_and_the_trees_share_one_stand_test() -> void:
	var stand := FileAccess.get_file_as_string(FOREST_STAND)
	assert_true(stand.contains("bool forest_stands_at("), "the shared test")
	# ParcelMap.blocks_standing: every kind but none (0) and the balk (8).
	assert_true(stand.contains("return kind == 0 || kind == 8;"))
	var cell := FileAccess.get_file_as_string(FOREST_CELL)
	assert_true(cell.contains("return forest_stands_at("), "the impostors' stands()")
	var canopy := FileAccess.get_file_as_string(CANOPY)
	assert_true(canopy.contains('#include "res://assets/shaders/forest_stand.gdshaderinc"'))
	# Per crown centre (a whole crown) over the fill area.
	assert_true(canopy.contains("vec2 at = side ? world_xz : best_centre * crown;"))
	# The crowns are only smaller with the battle look (TASK-317c).
	assert_true(canopy.contains("float crown = crown_cell;"))
	assert_true(canopy.contains("crown = crown_cell * SCENE_CROWN;"))
	assert_true(canopy.contains("share = forest_stands_at("))
	# The slopes of the lifted shell read the far shadow at the canopy's height.
	assert_true(canopy.contains("far_shadow_canopy_rise + below_canopy"))


func test_the_draw_counts_follow_the_written_items_and_never_pass_the_list() -> void:
	var caps := PackedInt32Array([100, 50, 200])
	var draw := CompactedScatterLayer.draw_counts(PackedInt32Array([10, 50, 0]), caps)
	var margin := CompactedScatterLayer.INSTANCE_MARGIN
	var slack := CompactedScatterLayer.INSTANCE_SLACK
	assert_eq(draw[0], ceili(10 * margin) + slack)
	assert_eq(draw[1], 50, "a full list: the whole list, no slot past it")
	assert_eq(draw[2], slack, "an empty list: only the slack of cleared slots")
	# An overflowing list (the pass counts what it could not store) is drawn whole, not beyond.
	assert_eq(CompactedScatterLayer.draw_counts(PackedInt32Array([500, 0, 0]), caps)[0], 100)
	# No counts yet: every list whole.
	assert_eq(CompactedScatterLayer.draw_counts(PackedInt32Array(), caps), caps)
	for counts in [PackedInt32Array([0, 0, 0]), PackedInt32Array([99, 49, 199])]:
		var d := CompactedScatterLayer.draw_counts(counts, caps)
		for m in caps.size():
			assert_true(d[m] >= mini(counts[m], caps[m]) and d[m] <= caps[m], "%s" % d)
	# The slots past a list's items are cleared before every pass, so the margin draws nothing.
	var source := FileAccess.get_file_as_string("res://src/presentation/compacted_scatter_layer.gd")
	var clear := source.find("rd.buffer_clear(_out_buffer")
	assert_true(clear > 0 and clear < source.find("rd.compute_list_dispatch"), "cleared first")


func test_an_untouched_damage_field_removes_nothing_anywhere() -> void:
	var field := DamageField.new(Rect2(-10.0, -10.0, 20.0, 20.0), 1.0)
	for j in range(-30, 31, 3):
		for i in range(-30, 31, 3):
			var p := Vector2(i + 0.37, j + 0.61)
			assert_eq(field.sample(p), Vector4.ZERO, "%s" % p)
			assert_eq(field.item_at(p, Vector2i(i, j)), DamageStamp.INTACT, "%s" % p)
	field.free_all()
