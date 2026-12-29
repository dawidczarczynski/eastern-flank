extends TestCase
## TASK-238: the damage field's stamps, its GDScript reference, the per-item vegetation thresholds,
## the GLSL twins' constants and the rebuild of a battle's damage from its event history.

const REPLAY_PATH := "res://tests/fixtures/replays/suwalki_battle_12345.json"
## A small fixture field: 4 x 4 world units, 0.05 units a texel (80 x 80 texels).
const RECT := Rect2(0.0, 0.0, 4.0, 4.0)
const TEXEL := 0.05
## The world rectangle around the fixture match's marks (the Suwalki battle, TASK-269).
const FIXTURE_AREA := Rect2(20.0, 10.0, 24.0, 12.0)
## The golden rebuild of the fixture match (test_rebuild_...): its marks and field picture hash.
const GOLDEN_MARKS := 49
const GOLDEN_PICTURE := "a6b6dfd8cc21eb0c"
## The same at the real scale (test_the_rebuild_at_the_real_scale_...).
const GOLDEN_PICTURE_REAL := "1fa8269984d186a5"

var _stamp_constants := {
	"EDGE_A": DamageStamp.EDGE_A,
	"EDGE_B": DamageStamp.EDGE_B,
	"CRATER_SCORCH": DamageStamp.CRATER_SCORCH,
	"CRATER_SCORCH_IN": DamageStamp.CRATER_SCORCH_IN,
	"CRATER_SCORCH_OUT": DamageStamp.CRATER_SCORCH_OUT,
	"CRATER_VEG_IN": DamageStamp.CRATER_VEG_IN,
	"CRATER_VEG_OUT": DamageStamp.CRATER_VEG_OUT,
	"SCORCH_IN": DamageStamp.SCORCH_IN,
	"SCORCH_VEG": DamageStamp.SCORCH_VEG,
	"SCORCH_VEG_IN": DamageStamp.SCORCH_VEG_IN,
	"BURNT_IN": DamageStamp.BURNT_IN,
	"BURNT_VEG": DamageStamp.BURNT_VEG,
	"BURNT_VEG_IN": DamageStamp.BURNT_VEG_IN,
	"LANE_IN": DamageStamp.LANE_IN,
}


func _field() -> DamageField:
	return DamageField.new(RECT, TEXEL)


func _texel_at(field: DamageField, p: Vector2) -> Vector2i:
	return Vector2i(((p - field.origin) / field.texel).floor())


func _glsl_constants(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	var result := {}
	var regex := RegEx.new()
	regex.compile("const (?:float|int|uint) (\\w+) = ([0-9.]+)u?;")
	for m in regex.search_all(text):
		result[m.get_string(1)] = m.get_string(2).to_float()
	return result


func test_field_size_follows_the_texel() -> void:
	var field := _field()
	assert_eq(field.size, Vector2i(80, 80))
	assert_eq(field.rect_vector(), Vector4(0.0, 0.0, 1.0 / TEXEL, TEXEL))
	var real := DamageField.new(Rect2(0.0, 0.0, 10.0, 5.0))
	assert_true(is_equal_approx(real.texel, MapScale.to_units(DamageField.TEXEL_M)))


func test_a_crater_digs_a_bowl_scorches_and_clears_vegetation() -> void:
	var field := _field()
	var center := Vector2(2.0, 2.0)
	field.add(DamageStamp.make(DamageStamp.Kind.CRATER, center, 0.3, 0.5, 7))
	var middle := field.texel_bytes(_texel_at(field, center))
	assert_true(absi(middle.y - 127) <= 6, "bowl floor ~ strength: %s" % middle)
	assert_eq(middle.z, 255, "no plant in the middle")
	assert_true(middle.x > 150, "scorched: %s" % middle)
	assert_eq(middle.w, 0, "A reserved")
	var rim := field.texel_bytes(_texel_at(field, center + Vector2(0.35, 0.0)))
	assert_true(rim.y < 20, "the bowl ends near the radius: %s" % rim)
	var far := field.texel_bytes(_texel_at(field, center + Vector2(0.8, 0.0)))
	assert_eq(far, Vector4i.ZERO, "beyond the reach nothing changes")


func test_craters_accumulate_depth_up_to_the_cap() -> void:
	var field := _field()
	var center := Vector2(1.0, 1.0)
	field.add(DamageStamp.make(DamageStamp.Kind.CRATER, center, 0.3, 0.4, 1))
	var one := field.texel_bytes(_texel_at(field, center)).y
	field.add(DamageStamp.make(DamageStamp.Kind.CRATER, center, 0.3, 0.4, 2))
	var two := field.texel_bytes(_texel_at(field, center)).y
	assert_true(two > one + 80, "deeper: %d -> %d" % [one, two])
	for n in 4:
		field.add(DamageStamp.make(DamageStamp.Kind.CRATER, center, 0.3, 0.4, 3 + n))
	assert_eq(field.texel_bytes(_texel_at(field, center)).y, 255, "capped")


func test_scorch_takes_the_strongest_not_the_sum() -> void:
	var field := _field()
	var center := Vector2(3.0, 1.0)
	for n in 3:
		field.add(DamageStamp.make(DamageStamp.Kind.SCORCH, center, 0.4, 0.6, n))
	var t := field.texel_bytes(_texel_at(field, center))
	assert_true(absi(t.x - 153) <= 1, "max, not sum: %s" % t)
	assert_eq(t.y, 0, "scorch digs nothing")
	assert_true(t.z > 100 and t.z < 255, "plants burnt, not all gone: %s" % t)


func test_the_edge_is_not_a_circle() -> void:
	var field := _field()
	var center := Vector2(2.0, 2.0)
	field.add(DamageStamp.make(DamageStamp.Kind.BURNT, center, 1.0, 1.0, 12345))
	var reaches := PackedFloat32Array()
	for k in 8:
		var direction := Vector2.from_angle(k * TAU / 8.0)
		var r := 0.0
		while r < 1.5 and field.sample(center + direction * r).x > 0.5:
			r += 0.01
		reaches.append(r)
	var lo := 9.0
	var hi := 0.0
	for r in reaches:
		lo = minf(lo, r)
		hi = maxf(hi, r)
	assert_true(hi - lo > 0.08, "the half-scorch radius wobbles with the angle: %s" % reaches)


func test_sample_is_bilinear_between_texel_centres() -> void:
	var field := _field()
	field.add(DamageStamp.make(DamageStamp.Kind.CRATER, Vector2(2.0, 2.0), 0.4, 0.8, 3))
	var t := Vector2i(40, 41)
	var at_centre := field.sample(field.texel_center(t))
	assert_true(at_centre.is_equal_approx(Vector4(field.texel_bytes(t)) / 255.0))
	var a := Vector4(field.texel_bytes(t)) / 255.0
	var b := Vector4(field.texel_bytes(t + Vector2i(1, 0))) / 255.0
	var half := field.sample(field.texel_center(t) + Vector2(field.texel * 0.5, 0.0))
	assert_true(half.is_equal_approx((a + b) * 0.5), "%s" % half)
	var depth := field.depth_at(2.0, 2.0)
	assert_true(is_equal_approx(depth, field.sample(Vector2(2.0, 2.0)).y * DamageField.DEPTH_MAX))
	assert_eq(field.sample(Vector2(-5.0, -5.0)), Vector4.ZERO, "off the field")


func test_an_empty_field_answers_zero() -> void:
	var field := _field()
	assert_eq(field.depth_at(1.0, 1.0), 0.0)
	assert_eq(field.sample(Vector2(1.0, 1.0)), Vector4.ZERO)
	assert_eq(field.item_at(Vector2(1.0, 1.0), Vector2i(3, 4)), DamageStamp.INTACT)


func test_items_burn_and_go_by_their_own_threshold() -> void:
	assert_eq(DamageStamp.item_state(0.0, 0.0), DamageStamp.INTACT)
	assert_eq(DamageStamp.item_state(1.0, 0.99), DamageStamp.REMOVED)
	assert_eq(DamageStamp.item_state(0.5, 0.99), DamageStamp.BURNT)
	# Over many items the share that is gone rises smoothly with B: no hard edge.
	var shares := PackedFloat32Array()
	for step in 11:
		var b := step / 10.0
		var gone := 0
		for n in 400:
			var cell := Vector2i(n % 20, n / 20)
			if DamageStamp.item_state(b, DamageStamp.item_threshold(cell)) == DamageStamp.REMOVED:
				gone += 1
		shares.append(gone / 400.0)
	for n in range(1, shares.size()):
		assert_true(shares[n] >= shares[n - 1], "monotonic: %s" % shares)
	assert_true(shares[7] > 0.1 and shares[7] < 0.9, "a mix at B 0.7: %s" % shares)
	assert_eq(shares[0], 0.0)


func test_ground_marks_kinds_become_stamps_tracks_stay_decals() -> void:
	var crater := GroundMarks.craters(4, Vector3(1, 0, 2), 1250.0, 750.0, false)[0]
	var stamp := DamageStamp.from_mark(crater, DamageField.DEPTH_MAX)
	assert_eq(stamp["kind"], DamageStamp.Kind.CRATER)
	var radius: float = crater["width"] * 0.5
	assert_true(
		is_equal_approx(
			stamp["strength"], DamageStamp.CRATER_DEPTH_SHARE * radius / DamageField.DEPTH_MAX
		)
	)
	assert_eq(
		DamageStamp.from_mark(GroundMarks.wreck_burnt(2, Vector3.ZERO), 1.0)["kind"],
		DamageStamp.Kind.BURNT
	)
	assert_eq(
		DamageStamp.from_mark(GroundMarks.death_scorch(2, Vector3.ZERO), 1.0)["kind"],
		DamageStamp.Kind.SCORCH
	)
	var track := GroundMarks.track_segments(
		PackedVector3Array([Vector3.ZERO, Vector3.ONE]), &"tank"
	)
	assert_false(DamageStamp.is_field_kind(track[0]["kind"]))
	var field := _field()
	var mixed: Array[Dictionary] = track.duplicate()
	mixed.append(crater)
	assert_eq(field.add_marks(mixed), 1, "only the crater goes into the field")


func test_the_stamp_shader_carries_the_reference_constants() -> void:
	var glsl := _glsl_constants(DamageField.SHADER_PATH)
	for name in [
		"EDGE_A",
		"EDGE_B",
		"CRATER_SCORCH",
		"CRATER_SCORCH_IN",
		"CRATER_SCORCH_OUT",
		"CRATER_VEG_IN",
		"CRATER_VEG_OUT",
		"SCORCH_IN",
		"SCORCH_VEG",
		"SCORCH_VEG_IN",
		"BURNT_IN",
		"BURNT_VEG",
		"BURNT_VEG_IN",
		"LANE_IN",
	]:
		assert_true(glsl.has(name), name)
		assert_true(is_equal_approx(glsl.get(name, -1.0), _stamp_constants[name]), name)
	assert_eq(int(glsl["KIND_CRATER"]), DamageStamp.Kind.CRATER)
	assert_eq(int(glsl["KIND_SCORCH"]), DamageStamp.Kind.SCORCH)
	assert_eq(int(glsl["KIND_LANE"]), DamageStamp.Kind.LANE)
	assert_eq(int(glsl["KIND_BLANK"]), DamageStamp.Kind.BLANK)
	var file := load(DamageField.SHADER_PATH) as RDShaderFile
	assert_true(file != null, "imported as RDShaderFile")
	if file != null:
		assert_eq(file.get_spirv().compile_error_compute, "")


func test_the_shader_include_carries_the_item_constants() -> void:
	var glsl := _glsl_constants("res://assets/shaders/damage_field.gdshaderinc")
	var pairs := {
		"DAMAGE_BURN_LO": DamageStamp.BURN_LO,
		"DAMAGE_BURN_HI": DamageStamp.BURN_HI,
		"DAMAGE_REMOVE_LO": DamageStamp.REMOVE_LO,
		"DAMAGE_REMOVE_HI": DamageStamp.REMOVE_HI,
		"DAMAGE_ITEM_SEED": DamageStamp.ITEM_SEED,
		"DAMAGE_ITEM_SALT": DamageStamp.ITEM_SALT,
		"DAMAGE_BURNT_VALUE": DamageStamp.BURNT_VALUE,
		"DAMAGE_REMOVED": DamageStamp.REMOVED,
		"DAMAGE_BURNT": DamageStamp.BURNT,
	}
	for name: String in pairs:
		assert_true(glsl.has(name), name)
		assert_true(is_equal_approx(glsl.get(name, -1.0), float(pairs[name])), name)


func test_the_push_constant_layout() -> void:
	var field := _field()
	var stamp := DamageStamp.make(DamageStamp.Kind.SCORCH, Vector2(1.5, 2.5), 0.25, 0.75, 1029)
	var rect := field.texel_rect(stamp)
	var b := field.push_constant(stamp, rect)
	assert_eq(b.size(), DamageField.PUSH_BYTES)
	assert_true(is_equal_approx(b.decode_float(8), TEXEL), "frame.z texel")
	assert_true(is_equal_approx(b.decode_float(16), 1.5), "shape.x")
	assert_true(is_equal_approx(b.decode_float(28), 0.75), "shape.w strength")
	assert_true(is_equal_approx(b.decode_float(32), DamageStamp.edge_phases(1029).x))
	assert_eq(b.decode_s32(48), rect.position.x)
	assert_eq(b.decode_s32(56), DamageStamp.Kind.SCORCH)
	assert_eq(b.decode_s32(60), rect.size.x)


func test_without_a_gpu_the_field_still_answers() -> void:
	var field := _field()
	field.add(DamageStamp.make(DamageStamp.Kind.CRATER, Vector2(2.0, 2.0), 0.3, 0.5, 7))
	if not DamageField.available():
		assert_false(field.start(), "headless: no GPU pass")
		assert_eq(field.block_values()[&"damage_on"], 0.0)
	field.process()  # a no-op without the GPU side
	assert_true(field.depth_at(2.0, 2.0) > 0.0)


## The golden test of the rebuild: the marks of the fixture match's events, stamped into a field,
## give the same reference picture every time (and the same as the marks taken one by one).
func test_rebuild_from_the_event_history_gives_the_same_picture() -> void:
	var record := MatchRecord.from_json(FileAccess.get_file_as_string(REPLAY_PATH))
	assert_true(record != null)
	var marks := DamageHistory.rebuild(record, 1.0)
	assert_true(marks.size() > 0, "the fixture match leaves marks")
	var again := DamageHistory.rebuild(record, 1.0)
	assert_eq(again, marks, "deterministic")
	var area := FIXTURE_AREA
	var field := DamageField.new(area, 0.05)
	field.add_marks(marks)
	var rect := field.touched_rect()
	assert_true(rect.has_area())
	var picture := field.raster(rect).hex_encode().sha256_text().left(16)
	# The marks one by one, as the live view stamps them while the events play.
	var live := DamageField.new(area, 0.05)
	for mark in marks:
		live.add_marks([mark] as Array[Dictionary])
	assert_eq(live.raster(rect).hex_encode().sha256_text().left(16), picture, "same picture")
	print("damage golden: %d marks, rect %s, %s" % [marks.size(), rect, picture])
	assert_eq(marks.size(), GOLDEN_MARKS, "marks of the fixture")
	assert_eq(picture, GOLDEN_PICTURE, "the field of the fixture")


## The live path: the fixture's commands through a GameSimulation whose listener queues every
## event as BattleController._on_event does (its index in the stream, the state right after the
## command: DamageHistory.attach); playback takes the marks at the "impact" (sometimes twice, as
## volleys call back per rocket, sometimes never, as a missing view skips it) and the end of
## every event takes what is left. The stamped marks equal the rebuild's, exactly once each.
func test_the_live_path_stamps_what_the_rebuild_gives() -> void:
	var record := MatchRecord.from_json(FileAccess.get_file_as_string(REPLAY_PATH))
	var state := Scenario.build(record.scenario, record.seed, record.factions)
	var sim := GameSimulation.new(state)
	var queue: Array[Dictionary] = []
	var index: Array[int] = [0]
	sim.event_emitted.connect(
		func(event: Dictionary) -> void:
			queue.append(DamageHistory.attach(event, index[0], sim.state, 1.0))
			index[0] += 1
	)
	for entry: Dictionary in record.commands:
		assert_true(sim.execute(CommandCodec.from_dict(entry)))
	var stamped: Array[Dictionary] = []
	for n in queue.size():
		var queued := queue[n]
		for impact in n % 3:  # 0, 1 or 2 impact callbacks
			stamped.append_array(DamageHistory.take(queued))
		stamped.append_array(DamageHistory.take(queued))  # the end of its playback
		stamped.append_array(DamageHistory.take(queued))  # and nothing more after it
	assert_eq(stamped, DamageHistory.rebuild(record, 1.0), "live marks = rebuilt marks")
	assert_eq(stamped.size(), GOLDEN_MARKS)


## The golden picture at the real scale: the default 4 m texel, a hex of 1 world unit (250 m),
## hashed over every stamp's own texel rect (the whole touched rect is too slow in GDScript).
func test_the_rebuild_at_the_real_scale_gives_the_same_picture() -> void:
	MapScale.reset()
	var record := MatchRecord.from_json(FileAccess.get_file_as_string(REPLAY_PATH))
	var marks := DamageHistory.rebuild(record, 1.0)
	var field := DamageField.new(FIXTURE_AREA)
	assert_true(is_equal_approx(field.texel, MapScale.to_units(DamageField.TEXEL_M)))
	field.add_marks(marks)
	var bytes := PackedByteArray()
	for stamp in field.stamps():
		bytes.append_array(field.raster(field.texel_rect(stamp)))
	var picture := bytes.hex_encode().sha256_text().left(16)
	print("damage golden (real scale): %d bytes, %s" % [bytes.size(), picture])
	assert_eq(picture, GOLDEN_PICTURE_REAL, "the real-scale field of the fixture")


func test_lanes_stay_out_of_the_reference() -> void:
	var field := _field()
	field.add(DamageStamp.make(DamageStamp.Kind.CRATER, Vector2(2.0, 2.0), 0.3, 0.5, 7))
	var depth := field.depth_at(2.0, 2.0)
	var item := field.item_at(Vector2(2.0, 2.0), Vector2i(3, 4))
	# A long day: 5 000 strips over the same ground, more than any battle lays.
	for k in 5000:
		var from := Vector2(0.5 + 0.0002 * k, 1.9)
		field.add(DamageStamp.lane(from, from + Vector2(1.0, 0.1), 0.1))
	assert_eq(field.stamps().size(), 1, "the reference only holds the crater")
	assert_eq(field.lane_stamps().size(), 5000)
	for bin: Vector2i in field._bins:
		assert_eq(
			(field._bins[bin] as PackedInt32Array).size(), 1, "nothing more to walk per query"
		)
	assert_false(field._cache.is_empty(), "nor are its texels forgotten")
	assert_eq(field.depth_at(2.0, 2.0), depth)
	assert_eq(field.item_at(Vector2(2.0, 2.0), Vector2i(3, 4)), item)
	assert_true(field.lane_at(Vector2(1.6, 1.96)) > 0.9)
	assert_eq(field.sample(Vector2(1.6, 1.96)).w, 0.0)


func test_lanes_are_kept_once_and_not_for_ever() -> void:
	var field := _field()
	for again in 3:
		field.add(DamageStamp.lane(Vector2(1.0, 1.0), Vector2(1.2, 1.0), 0.1))
	assert_eq(field.lane_stamps().size(), 1, "the same way driven again")
	for k in DamageField.LANES_MAX + 10:
		field.add(DamageStamp.lane(Vector2(k, 0.0), Vector2(k, 1.0), 0.1))
	assert_true(field.lane_stamps().size() <= DamageField.LANES_MAX)
	assert_true(field.lane_stamps().size() > DamageField.LANES_MAX / 2)
	var newest := field.lane_stamps()[-1]
	assert_eq(newest["center"], Vector2(DamageField.LANES_MAX + 9, 0.5))


func test_a_rebuilt_field_has_the_lanes_of_the_old_one() -> void:
	var old := _field()
	old.lanes = true
	old.add(DamageStamp.make(DamageStamp.Kind.CRATER, Vector2(2.0, 2.0), 0.3, 0.5, 7))
	old.add(DamageStamp.lane(Vector2(1.0, 1.0), Vector2(1.2, 1.0), 0.1))
	var field := DamageField.replace(old, Rect2(0.0, 0.0, 4.0, 4.0), true)
	assert_eq(field.stamps().size(), 1)
	assert_eq(field.lane_stamps(), old.lane_stamps())
	field.free_all()
