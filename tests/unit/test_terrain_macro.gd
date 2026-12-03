extends TestCase
## The far macro texture of the terrain (TASK-235, ADR 0036 decision 5, ADR 0038): the slot
## bookkeeping, the hand-over band, the codes and the mipmap twin, the bake mesh, the data and the
## shaders sharing one material.

const Fixtures := preload("res://tests/fixtures.gd")
const TERRAIN := "res://assets/shaders/terrain.gdshader"
const BAKE := "res://assets/shaders/terrain_macro_bake.gdshader"
const MATERIAL := "res://assets/shaders/terrain_material.gdshaderinc"
const MIPS := "res://assets/shaders/terrain_macro_mips.glsl"


func after_each() -> void:
	MapScale.reset()
	VisualScale.reset()


func _distance_along_x(chunk: Vector2i) -> float:
	return float(chunk.x)


func test_a_slot_is_the_chunk_at_the_texel_size_and_a_border() -> void:
	var texels := TerrainMacro.layout(8.0 * MapScale.DEFAULT_METRES_PER_UNIT, 2.0)
	assert_eq(texels.x, 577, "a 1155 m chunk at 2 m a texel")
	assert_eq(texels.y, 577 + 2 * TerrainMacro.BORDER_TEXELS)
	assert_eq(TerrainMacroSlots.mip_count(593), 10)
	assert_eq(TerrainMacroSlots.mip_count(1), 1)
	assert_eq(TerrainMacroSlots.slot_bytes(1), 8)
	assert_eq(TerrainMacroSlots.slot_bytes(2), (4 + 1) * 8, "both arrays with their mips")
	# 593 texels: ~2.8 MB a level per array pair, ~3.75 MB with the mips.
	var mb := TerrainMacroSlots.slot_bytes(593) / 1048576.0
	assert_true(mb > 3.5 and mb < 4.0, "%.2f MB" % mb)


func test_the_slots_fit_the_vram_budget_with_the_loading_bake_pairs() -> void:
	var budget := 128.0 * 1048576.0
	var size := 593
	var rows := int(
		GraphicsQuality.features(GraphicsQuality.Level.HIGH)["terrain_macro_strip_texels"]
	)
	assert_eq(TerrainMacro.pair_bytes(size, rows), 2 * size * rows * 24)
	assert_eq(TerrainMacro.strip_count(593, 152), 4)
	assert_eq(TerrainMacro.strip_count(593, 593), 1)
	# The peak: the slots and the loading's pairs together.
	var reserved := TerrainMacro.pair_bytes(size, rows) * TerrainMacro.LOAD_PAIRS
	var capacity := TerrainMacroSlots.capacity_for(budget, size, reserved)
	assert_true(capacity * TerrainMacroSlots.slot_bytes(size) + reserved <= budget)
	assert_true((capacity + 1) * TerrainMacroSlots.slot_bytes(size) + reserved > budget)
	assert_eq(TerrainMacroSlots.capacity_for(1.0, size, 0.0), 0)
	assert_eq(TerrainMacroSlots.capacity_for(1e12, 1, 0.0), TerrainMacroSlots.MAX_SLOTS)


func test_live_chunks_get_free_slots_nearest_first() -> void:
	var slots := TerrainMacroSlots.new(2)
	for x in [3, 1, 2]:
		slots.add(Vector2i(x, 0), {"x": x})
	var jobs := slots.next(_distance_along_x, 5, 0.0)
	assert_eq(jobs.size(), 2, "only as many as there are slots")
	assert_eq(jobs[0]["chunk"], Vector2i(1, 0))
	assert_eq(jobs[1]["chunk"], Vector2i(2, 0))
	assert_eq(jobs[0]["evicted"], null)
	assert_eq(slots.plan_of(Vector2i(1, 0)), {"x": 1})
	# Baking: no slot to draw from yet, the full material stays.
	assert_eq(slots.slot_of(Vector2i(1, 0)), -1)
	assert_eq(slots.pending_count(), 3)
	assert_true(slots.next(_distance_along_x, 5, 0.0).is_empty(), "nothing baked to take")


func test_a_chunk_is_drawn_from_its_slot_once_its_bake_finished() -> void:
	var slots := TerrainMacroSlots.new(4)
	slots.add(Vector2i(0, 0), null)
	slots.add(Vector2i(1, 1), null)
	var jobs := slots.next(_distance_along_x, 1, 0.0)
	assert_eq(jobs.size(), 1, "one bake a call when asked for one")
	var slot: int = jobs[0]["slot"]
	assert_true(slots.owns(Vector2i(0, 0), slot))
	assert_true(slots.finish(Vector2i(0, 0), slot))
	assert_eq(slots.slot_of(Vector2i(0, 0)), slot)
	assert_false(slots.finish(Vector2i(0, 0), slot), "finished once")
	var table := slots.table(Vector2i(2, 2))
	assert_eq(table.size(), 4)
	assert_eq(table[0], slot + 1, "slot + 1 in the table")
	assert_eq(table[3], 0, "not baked: 0 (full material)")
	assert_eq(slots.baked_count(), 1)
	assert_eq(slots.used_bytes(10), TerrainMacroSlots.slot_bytes(10), "one slot in use")


func test_a_chunk_leaving_the_ring_frees_its_slot_and_drops_a_late_bake() -> void:
	var slots := TerrainMacroSlots.new(1)
	slots.add(Vector2i(0, 0), null)
	var first := slots.next(_distance_along_x, 1, 0.0)
	assert_false(slots.remove(Vector2i(0, 0)), "not drawn from the slot yet")
	assert_false(slots.finish(Vector2i(0, 0), first[0]["slot"]), "its bake landed too late")
	assert_eq(slots.slot_of(Vector2i(0, 0)), -1)
	slots.add(Vector2i(5, 0), null)
	var second := slots.next(_distance_along_x, 1, 0.0)
	assert_eq(second.size(), 1, "the slot is free again")
	assert_true(slots.finish(Vector2i(5, 0), second[0]["slot"]))
	assert_true(slots.remove(Vector2i(5, 0)), "drawn from the slot: the table changes")
	assert_eq(slots.pending_count(), 0)


func test_a_nearer_chunk_takes_the_slot_of_the_farthest_baked_one() -> void:
	var slots := TerrainMacroSlots.new(2)
	slots.add(Vector2i(5, 0), null)
	slots.add(Vector2i(9, 0), null)
	for job in slots.next(_distance_along_x, 2, 0.0):
		slots.finish(job["chunk"], job["slot"])
	slots.add(Vector2i(8, 0), null)
	assert_true(slots.next(_distance_along_x, 1, 2.0).is_empty(), "within the hysteresis: kept")
	slots.add(Vector2i(1, 0), null)
	var jobs := slots.next(_distance_along_x, 1, 2.0)
	assert_eq(jobs.size(), 1)
	assert_eq(jobs[0]["chunk"], Vector2i(1, 0))
	assert_eq(jobs[0]["evicted"], Vector2i(9, 0), "the farthest baked chunk")
	assert_eq(slots.slot_of(Vector2i(9, 0)), -1, "back to the full material")
	assert_true(slots.is_live(Vector2i(9, 0)), "still in the ring, waiting")
	assert_eq(slots.slot_of(Vector2i(5, 0)) >= 0, true)


func test_the_hand_over_band_and_its_phase() -> void:
	var band := Vector2(450.0, 600.0)
	assert_eq(TerrainMacro.share(100.0, 0.5, band, 0.6), 0.0, "near: the full material")
	assert_eq(TerrainMacro.share(450.0, 0.5, band, 0.6), 0.0, "the band starts")
	assert_eq(TerrainMacro.share(600.0, 0.5, band, 0.6), 1.0, "beyond: only the macro texture")
	assert_eq(TerrainMacro.share(5000.0, 0.0, band, 0.6), 1.0)
	assert_true(absf(TerrainMacro.share(525.0, 0.5, band, 0.6) - 0.5) < 1e-6, "middle")
	var previous := -1.0
	for metres in range(300, 800, 10):
		var s := TerrainMacro.share(float(metres), 0.5, band, 0.6)
		assert_true(s >= previous, "rises with the distance")
		previous = s
	# The phase moves the band per pixel by up to +-phase / 2 of its width.
	assert_true(
		TerrainMacro.share(500.0, 1.0, band, 0.6) > TerrainMacro.share(500.0, 0.0, band, 0.6)
	)
	assert_eq(TerrainMacro.share(450.0 - 0.3 * 150.0, 1.0, band, 0.6), 0.0)
	assert_eq(TerrainMacro.share(600.0 + 0.3 * 150.0, 0.0, band, 0.6), 1.0)


func test_the_crop_cover_code_round_trips() -> void:
	for cover in [0.0, 0.25, 0.5, 1.0]:
		var plain := TerrainMacro.decode_cover(TerrainMacro.encode_cover(cover, 0.0))
		assert_true(absf(plain.x - cover) < 1e-5 and plain.y == 0.0, "cover %s" % cover)
	for keep in [0.1, 0.5, 1.0]:
		var real := TerrainMacro.decode_cover(TerrainMacro.encode_cover(keep, keep))
		assert_true(absf(real.x - keep) < 1e-5 and absf(real.y - keep) < 1e-5, "keep %s" % keep)
	# Nothing at all is the 8-bit middle exactly (the bake stores bytes).
	assert_eq(roundi(TerrainMacro.encode_cover(0.0, 0.0) * 255.0), 128)
	assert_eq(TerrainMacro.decode_cover(128.0 / 255.0), Vector2.ZERO)


func test_a_mip_texel_averages_colour_in_linear_light() -> void:
	var parents: Array[Color] = [
		Color(0, 0, 0, 0), Color(1, 1, 1, 1), Color(0, 0, 0, 0), Color(1, 1, 1, 1)
	]
	var plain := TerrainMacro.mip_texel(parents, false)
	assert_true(plain.is_equal_approx(Color(0.5, 0.5, 0.5, 0.5)))
	var coded := TerrainMacro.mip_texel(parents, true)
	# Half the light of white is ~0.735 sRGB-coded, not 0.5; alpha stays a plain mean.
	assert_true(absf(coded.r - 0.7354) < 0.002, "%s" % coded)
	assert_true(absf(coded.a - 0.5) < 1e-6)


func _chunks() -> TerrainChunks:
	var grid := Fixtures.plains_grid(4)
	var surface := TerrainSurface.new(grid)
	surface.prime()
	var centers: Array[Vector3] = []
	for c in grid.coords():
		centers.append(Hex.to_world(c, 1.0))
	var lattice := TerrainLattice.new(CameraMath.map_bounds(centers, 1.0), surface)
	return TerrainChunks.new(grid, 1.0, lattice, null)


func test_the_fine_plan_carries_the_bake_mesh_a_cell_around_the_chunk() -> void:
	var chunks := _chunks()
	var lattice := chunks.lattice
	var chunk := Vector2i(0, 0)
	var alone := chunks.plan(chunk, 1)
	assert_false(alone.has("bake"), "no bake mesh while the macro texture is off")
	chunks.bake_border = 1
	var both := chunks.plan(chunk, 1)
	# The drawn chunk is the same whether its plan carries the bake mesh or not.
	for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR]:
		assert_eq(both["arrays"][k], alone["arrays"][k], "array %d" % k)
	assert_eq(both["arrays"][Mesh.ARRAY_CUSTOM0], alone["arrays"][Mesh.ARRAY_CUSTOM0])
	assert_eq(both["arrays"][Mesh.ARRAY_TEX_UV2], alone["arrays"][Mesh.ARRAY_TEX_UV2])
	assert_eq(both["arrays"][Mesh.ARRAY_INDEX], alone["arrays"][Mesh.ARRAY_INDEX])
	assert_eq(both["vertices"], alone["vertices"])
	assert_eq((both["blocks"] as Array).size(), (alone["blocks"] as Array).size())
	var arrays: Array = both["bake"]["arrays"]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var side := TerrainLattice.CELLS_PER_CHUNK + 3
	assert_eq(vertices.size(), side * side)
	assert_true(
		vertices[0].is_equal_approx(Vector3(lattice.x_of(-1), vertices[0].y, lattice.z_of(-1)))
	)
	var fine_vertices: PackedVector3Array = alone["arrays"][Mesh.ARRAY_VERTEX]
	var fine_colors: PackedColorArray = alone["arrays"][Mesh.ARRAY_COLOR]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var fine_side := mini(TerrainLattice.CELLS_PER_CHUNK, lattice.cells.x) + 1
	# Lattice vertex (2, 3) of the chunk: same position and ground weights as the drawn one.
	var k_fine := 3 * fine_side + 2
	var k_bake := (3 + 1) * side + 2 + 1
	assert_true(vertices[k_bake].is_equal_approx(fine_vertices[k_fine]))
	assert_true(colors[k_bake].is_equal_approx(fine_colors[k_fine]))
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	assert_eq(indices.size(), (side - 1) * (side - 1) * 6, "no skirt")


func test_the_fine_chunks_hand_their_bake_mesh_to_the_macro_texture() -> void:
	var chunks := _chunks()
	chunks.bake_border = 1
	var built: Array = []
	var freed: Array = []
	chunks.on_fine_built = func(chunk: Vector2i, bake: Variant) -> void: built.append([chunk, bake])
	chunks.on_fine_freed = func(chunk: Vector2i) -> void: freed.append(chunk)
	var plan := chunks.plan(Vector2i.ZERO, 1)
	chunks.build_fine(Vector2i.ZERO, plan)
	assert_eq(built.size(), 1)
	assert_eq(built[0][0], Vector2i.ZERO)
	assert_eq(built[0][1], plan["bake"])
	chunks.free_fine(Vector2i.ZERO)
	assert_eq(freed, [Vector2i.ZERO])
	chunks.fine_root.free()
	chunks.coarse_root.free()


func test_vertices_beyond_the_lattice_take_its_edge() -> void:
	var chunks := _chunks()
	var cells := chunks.lattice.cells
	# Windows that run one and two vertices past every side of the lattice.
	for corner in [Vector2i(-2, -2), Vector2i(cells.x - 2, cells.y - 2)]:
		var n := 4
		var attributes := chunks.vertex_attributes(corner.x, corner.y, n, n, 1)
		var normals: PackedVector3Array = attributes["normals"]
		var heights: PackedFloat32Array = attributes["heights"]
		assert_eq(normals.size(), (n + 1) * (n + 1))
		for k in normals.size():
			assert_true(normals[k].is_normalized() and normals[k].y > 0.0, "%s %d" % [corner, k])
			assert_true(is_finite(heights[k]))
		var weights: PackedFloat32Array = attributes["weights"]
		assert_eq(weights.size(), (n + 1) * (n + 1) * TerrainSplat.LAYER_COUNT)
	# Beyond the lattice a vertex has the height of the edge vertex next to it.
	var outside := chunks.vertex_attributes(-2, 0, 2, 0, 1)
	var heights: PackedFloat32Array = outside["heights"]
	assert_eq(heights[0], heights[2])
	assert_eq(heights[1], heights[2])


func test_start_makes_nothing_when_the_macro_texture_is_not_wanted() -> void:
	var low := GraphicsQuality.features(GraphicsQuality.Level.LOW)
	var macro := TerrainMacro.new()
	assert_false(macro.start(_chunks(), ShaderMaterial.new(), low, ChunkManager.new()))
	assert_eq(macro.pair_count(), 0)
	macro.root.free()
	var parent := Node.new()
	var attached := TerrainMacro.attach(
		_chunks(), ShaderMaterial.new(), low, ChunkManager.new(), parent
	)
	assert_true(attached == null)
	assert_eq(parent.get_child_count(), 0)
	parent.free()


func _pair(job: Dictionary) -> Dictionary:
	return {"root": Node.new(), "job": job}


func test_end_loading_frees_the_extra_bake_pairs_only_once_their_bake_is_done() -> void:
	var macro := TerrainMacro.new()
	var busy := _pair({"chunk": Vector2i(1, 0), "slot": 0})
	var play := _pair({})
	var idle := _pair({})
	macro._pairs.assign([play, busy, idle])
	macro.end_loading()
	assert_eq(macro.pair_count(), 2, "the idle extra pair is freed, the busy one keeps its bake")
	assert_true(macro._pairs.has(busy))
	assert_true(macro._pairs.has(play))
	busy["job"] = {}
	macro._retire_pairs()
	assert_eq(macro.pair_count(), TerrainMacro.PLAY_PAIRS, "freed once its bake landed")
	assert_true(macro._pairs.has(play))
	assert_false(macro._retiring)
	# The retired pairs' roots are queue_free()d.
	(play["root"] as Node).free()
	macro.root.free()


func test_the_macro_texture_is_high_quality_data_and_true_preset_only() -> void:
	var high := GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	var low := GraphicsQuality.features(GraphicsQuality.Level.LOW)
	assert_true(high["terrain_macro"])
	assert_false(low["terrain_macro"], "LOW unchanged")
	var band: Vector2 = high["terrain_macro_band_m"]
	assert_true(band.x >= 400.0 and band.y <= 600.0 and band.x < band.y, "%s" % band)
	assert_eq(high["terrain_macro_texel_m"], 2.0)
	assert_true(int(high["terrain_macro_strip_texels"]) < 593, "a bake spreads over frames")
	assert_true(float(high["terrain_macro_vram_mb"]) <= 128.0)
	assert_false(TerrainMacro.wanted(high), "not under `balanced`")
	VisualScale.apply(&"true")
	assert_true(TerrainMacro.wanted(high))
	assert_false(TerrainMacro.wanted(low))


func test_the_drawn_ground_and_the_bake_run_one_material() -> void:
	var terrain := FileAccess.get_file_as_string(TERRAIN)
	var bake := FileAccess.get_file_as_string(BAKE)
	var material := FileAccess.get_file_as_string(MATERIAL)
	for code in [terrain, bake]:
		assert_true(code.contains('#include "%s"' % MATERIAL))
		assert_true(code.contains("ground_surface("), "calls the shared material")
		assert_false(code.contains("GroundSurface ground_surface("), "no copy of it")
		assert_false(code.contains("planar_albedo("), "no copy of the layers")
	assert_true(material.contains("GroundSurface ground_surface("))
	assert_true(bake.contains("render_mode unshaded"))
	# The twins: band, cover code, mip average.
	var band_expression := (
		"float t = (view_m - macro_band.x) / max(macro_band.y - macro_band.x, 1e-3)"
		+ " + (noise - 0.5) * macro_band.z;"
	)
	assert_true(terrain.contains(band_expression))
	assert_true(terrain.contains("return smoothstep(0.0, 1.0, t);"))
	assert_true(terrain.contains("const float MACRO_COVER_MID = 128.0 / 255.0;"))
	assert_true(bake.contains("const float COVER_MID = 128.0 / 255.0;"))
	var mips := FileAccess.get_file_as_string(MIPS)
	assert_true(mips.contains("vec4 mean = sum * 0.25;"))
	assert_true(mips.contains("c.rgb = to_linear(c.rgb);"))
	# A chunk without a slot runs the full material (never a hole).
	assert_true(terrain.contains("if (share < 1.0) {"))
	assert_true(terrain.contains("if (slot >= 0) {"))


func test_in_play_bakes_start_only_once_the_camera_stands_still() -> void:
	var macro := TerrainMacro.new()
	var target := Vector2.ZERO
	for _k in 30:
		target += Vector2(0.5, 0.0)  # a pan
		assert_false(macro._may_start(target))
	for k in TerrainMacro.PLAY_SETTLE_FRAMES:
		assert_eq(
			macro._may_start(target), k == TerrainMacro.PLAY_SETTLE_FRAMES - 1, "frame %d" % k
		)
	assert_true(macro._may_start(target + Vector2(0.001, 0.0)), "a jitter is standing still")
	macro.loading = true
	assert_true(macro._may_start(target + Vector2(5.0, 0.0)), "behind the loading screen: always")
	macro.root.free()
