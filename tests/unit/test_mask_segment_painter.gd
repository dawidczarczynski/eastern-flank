extends TestCase
## The vegetation mask jobs of TASK-275g give the bytes of the frozen pre-275g code
## (tests/reference/*_275g.gd): the ribbon segments painted by MaskSegmentPainter (CPU here; on the
## GPU where a RenderingDevice exists – headless runs skip that part and say so), the base shrub
## masks with roads, rivers, real water and land cover, and the forest mask source with its
## cheaper forest-cover and ribbon-filter loops.

const RefMasks := preload("res://tests/reference/vegetation_masks_275g.gd")
const RefForest := preload("res://tests/reference/land_cover_forest_mask_source_275g.gd")
const RefHexForest := preload("res://tests/reference/hex_forest_mask_source_275g.gd")
const Belt := preload("res://tests/unit/test_riparian_belt.gd")
const Fixtures := preload("res://tests/fixtures.gd")
const SEED := 275


func before_all() -> void:
	MapScale.reset()
	LookPreset.apply(&"muted_summer")


func after_all() -> void:
	LookPreset.reset()
	VisualScale.reset()
	MapScale.reset()


## Random polylines (roads with per-point half widths), some on texel centres and borders, over
## `area`.
static func _roads(area: Rect2, per_unit: float, count: int, rng: RandomNumberGenerator) -> Array:
	var result: Array = []
	for line in count:
		var p := area.position + Vector2(rng.randf() * area.size.x, rng.randf() * area.size.y)
		var dir := rng.randf() * TAU
		var points := PackedVector2Array([p])
		var halves := PackedFloat32Array([rng.randf_range(0.0, 0.05)])
		for k in rng.randi_range(2, 12):
			dir += rng.randf_range(-0.6, 0.6)
			var step := rng.randf_range(0.02, 0.4)
			if k % 4 == 0:
				# Axis-aligned on a texel centre or border: distance ties.
				var tx := floorf((p.x - area.position.x) * per_unit) + (0.5 if k % 8 == 0 else 0.0)
				p = Vector2(area.position.x + tx / per_unit, p.y + step)
			else:
				p += Vector2(cos(dir), sin(dir)) * step
			points.append(p)
			halves.append(rng.randf_range(0.0, 0.05))
		result.append([points, halves])
	return result


static func _base_bytes(size: Vector2i, rng: RandomNumberGenerator) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(size.x * size.y)
	for k in bytes.size():
		bytes[k] = 255 if rng.randi() % 20 == 0 else (rng.randi() % 4) | (64 * (rng.randi() % 4))
	return bytes


func _segment_case(gpu: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var per_unit := MapScale.metres_per_unit / VegetationMasks.TEXEL_M
	var area := Rect2(Vector2(-3.37, 11.9), Vector2(6.1, 4.3))
	var size := ForestMaskSource.mask_size(area, per_unit)
	var base := _base_bytes(size, rng)
	var reference: RefCounted = RefMasks.new()
	reference.set("area", area)
	reference.set("per_unit", per_unit)
	reference.set("size", size)
	reference.set("_habitat", base.duplicate())
	var painter := MaskSegmentPainter.new(area, per_unit, size)
	var clearance := 0.03
	var roadside := MapScale.to_units(VegetationMasks.ROADSIDE_M)
	for entry: Array in _roads(area, per_unit, 40, rng):
		reference.call("_paint_line", entry[0], entry[1], clearance, 255, clearance + roadside, 1)
		painter.add_line(entry[0], entry[1], clearance, 255, clearance + roadside, 1)
	for k in 20:
		var c := area.position + Vector2(rng.randf() * area.size.x, rng.randf() * area.size.y)
		var r := rng.randf_range(0.02, 0.2)
		RefHexForest._segment(reference.get("_habitat"), size, c, c, r, area, per_unit)
		painter.add_segment(c, c, r, 255, r, 0)
	return {"expected": reference.get("_habitat"), "painted": painter.paint(base, gpu)}


func test_cpu_painter_gives_the_reference_bytes() -> void:
	var made := _segment_case(false)
	assert_eq(made["painted"], made["expected"])


## The GPU-vs-reference check: runs only with a RenderingDevice (Windows / GPU runs); headless
## `tools/check.sh` skips it (MASK_GPU_VERIFY=1 does the same on a real map in the game).
func test_gpu_painter_gives_the_reference_bytes() -> void:
	if not MaskSegmentPainter.available():
		print("  (skipped: no RenderingDevice – the GPU comparison needs a GPU run)")
		return
	var made := _segment_case(true)
	assert_eq(made["painted"], made["expected"], "GPU bytes")


## make_base's painting (land cover, roads, real water with its belt, margin and blocks) equals
## the frozen code, also with `gpu` (the ribbons batched in a MaskSegmentPainter: its CPU rule
## headless, the compute pass in a GPU run).
func test_base_masks_give_the_reference_bytes() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 1
	var size_u := MapScale.to_units(Belt.SIZE_M)
	var area := Rect2(0.0, 0.0, size_u, size_u)
	var per_unit := MapScale.metres_per_unit / VegetationMasks.TEXEL_M
	var inputs := {
		"water": Belt._network(),
		"cover": Belt._cover(),
		"roads": _roads(area, per_unit, 30, rng),
		"rivers": _roads(area, per_unit, 4, rng),
	}
	var reference: RefCounted = RefMasks.new()
	reference.call("_paint_base", area, inputs)
	for gpu: bool in [false, true]:
		var masks := VegetationMasks.new()
		var with_flag := inputs.duplicate()
		with_flag["gpu"] = gpu
		masks._paint_base(area, with_flag)
		assert_eq(masks._habitat, reference.get("_habitat"), "habitat (gpu %s)" % gpu)
		assert_eq(masks._margin, reference.get("_margin"), "margin (gpu %s)" % gpu)
		assert_eq(masks._belt_blocks, reference.get("_belt_blocks"), "belt blocks (gpu %s)" % gpu)
	# Without real water the hex-line rivers are painted (in the GPU batch when it runs).
	inputs.erase("water")
	var dry: RefCounted = RefMasks.new()
	dry.call("_paint_base", area, inputs)
	var masks := VegetationMasks.new()
	var dry_inputs := inputs.duplicate()
	dry_inputs["gpu"] = true
	masks._paint_base(area, dry_inputs)
	assert_eq(masks._habitat, dry.get("_habitat"), "habitat with hex rivers")


## A cover with patchy forest and a grid with roads: the forest mask source's bytes (forest cover
## lattice, tile clearings, ribbon keep-off, real water) equal the frozen code's, also with `gpu`
## (the segments batched with the forest filter: its CPU rule headless, the GPU in a GPU run).
func test_forest_mask_source_gives_the_reference_bytes() -> void:
	var grid := Fixtures.mixed_map(3, 10, 8)
	for row in 8:
		var a := MapTiles.offset_to_axial(1, row)
		var b := MapTiles.offset_to_axial(2, row)
		grid.set_road_links(a, grid.road_links(a) | (1 << 0))
		grid.set_road_links(b, grid.road_links(b) | (1 << 3))
	for col in range(1, 9):
		var c := MapTiles.offset_to_axial(col, 4)
		var d := MapTiles.offset_to_axial(col + 1, 4)
		grid.set_road_links(c, grid.road_links(c) | (1 << 0))
		grid.set_road_links(d, grid.road_links(d) | (1 << 3))
	var look := _patchy_look()
	var area := Rect2(-2.0, -2.0, 18.0, 14.0)
	var net := WaterNetwork.new()
	var reach := WaterNetwork.Reach.new()
	var m := MapScale.metres_per_unit
	reach.points = PackedVector2Array([Vector2(3.0, -2.0) * m, Vector2(5.0, 12.0) * m])
	reach.width = PackedFloat32Array([0.1 * m, 0.2 * m])
	net.reaches.append(reach)
	var per_unit := 16.0
	var expected: Dictionary = RefForest.new(look, 0.2, net, 0.05).build(
		TacticalMap.from_grid(grid), area, per_unit
	)
	for gpu: bool in [false, true]:
		var source := LandCoverForestMaskSource.new(look, 0.2, net, 0.05)
		source.gpu = gpu
		var made := source.build(TacticalMap.from_grid(grid), area, per_unit)
		assert_eq(
			(made["forest"] as Image).get_data(),
			(expected["forest"] as Image).get_data(),
			"forest (gpu %s)" % gpu
		)
		assert_eq(
			(made["keep_off"] as Image).get_data(),
			(expected["keep_off"] as Image).get_data(),
			"keep off (gpu %s)" % gpu
		)


## The block check before _near_forest_cover never says "no" where the full check says "yes".
func test_forest_block_check_never_hides_forest() -> void:
	var look := _patchy_look()
	var source := LandCoverForestMaskSource.new(look)
	var blocks := source._forest_blocks()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 2
	var skipped := 0
	for k in 3000:
		var a := Vector2(rng.randf_range(-4.0, 20.0), rng.randf_range(-4.0, 16.0))
		var b := a + Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5))
		var near := source._near_forest_cover(a, b)
		var block := source._forest_block_near(blocks, a, b)
		assert_true(block or not near, "segment %s-%s" % [a, b])
		if not block:
			skipped += 1
	assert_true(skipped > 300, "the block check skips most open segments (%d)" % skipped)


## Forest in a few rectangles of an open raster (cells 0.1 units).
static func _patchy_look() -> CoverLook:
	var cell := 0.1
	var n := Vector2i(160, 120)
	var cells := PackedByteArray()
	cells.resize(n.x * n.y)
	for j in n.y:
		for i in n.x:
			var forest := (
				(i > 20 and i < 50 and j > 10 and j < 40)
				or (i > 90 and i < 140 and j > 60 and j < 110)
				or (i == 70 and j > 30)
			)
			cells[j * n.x + i] = LandCover.Kind.FOREST if forest else LandCover.Kind.OPEN
	var origin := Vector2(-2.0 + 0.5 * cell, -2.0 + 0.5 * cell)
	return CoverLook.make(LandCover.from_cells(cells, n.x, n.y, origin, cell))


## has_forest_weight is forest_weight > 0, also on cell centres and borders and off the raster.
func test_has_forest_weight_equals_a_positive_forest_weight() -> void:
	var look := _patchy_look()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 3
	for k in 4000:
		var x := rng.randf_range(-3.0, 15.0)
		var z := rng.randf_range(-3.0, 11.0)
		if k % 3 == 0:
			# On a cell centre or border.
			x = -2.0 + roundf((x + 2.0) * 20.0) / 20.0
			z = -2.0 + roundf((z + 2.0) * 20.0) / 20.0
		assert_eq(look.has_forest_weight(x, z), look.forest_weight(x, z) > 0.0, "%f, %f" % [x, z])


## The batched path's CPU rule with a forest filter equals the reference loop (filter, then the
## frozen segment rule) segment by segment.
func test_cpu_painter_with_forest_filter_gives_the_reference_bytes() -> void:
	var look := _patchy_look()
	var source := LandCoverForestMaskSource.new(look)
	var blocks := source._forest_blocks()
	var area := Rect2(-2.0, -2.0, 18.0, 14.0)
	var per_unit := 16.0
	var size := ForestMaskSource.mask_size(area, per_unit)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 4
	var expected := PackedByteArray()
	expected.resize(size.x * size.y)
	var painter := MaskSegmentPainter.new(area, per_unit, size)
	painter.set_forest_filter(look, source._near_forest_cover.bind(blocks))
	for k in 300:
		var a := Vector2(rng.randf_range(-3.0, 17.0), rng.randf_range(-3.0, 13.0))
		var b := a + Vector2(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6))
		var reach := rng.randf_range(0.02, 0.15)
		painter.add_segment(a, b, reach, 255, reach, 0)
		if source._near_forest_cover(a, b, blocks):
			RefHexForest._segment(expected, size, a, b, reach, area, per_unit)
	var base := PackedByteArray()
	base.resize(size.x * size.y)
	var painted := painter.paint_cpu(base)
	assert_eq(painted, expected)
	assert_true(painted.count(255) > 0, "some segments run through forest")


## A stopped GPU thread answers every request: one queued behind the quit is posted back empty,
## and a pass after the stop is refused at once (the CPU paints it, the same bytes).
func test_stopped_gpu_thread_never_blocks_a_pass() -> void:
	if MaskSegmentPainter._gpu_started():
		print("  (skipped: the session's GPU thread runs)")
		return
	var made := _segment_case(false)
	MaskSegmentPainter._start_thread()
	var queued := MaskSegmentPainter.new(Rect2(0, 0, 1, 1), 4.0, Vector2i(4, 4))
	queued.add_segment(Vector2.ZERO, Vector2.ONE, 0.1, 255, 0.1, 0)
	var request := {"painter": queued, "bytes": PackedByteArray(), "done": Semaphore.new()}
	# What a stop racing with a pass leaves: the quit first, a request behind it.
	MaskSegmentPainter._mutex.lock()
	var thread := MaskSegmentPainter._thread
	MaskSegmentPainter._stopping = true
	MaskSegmentPainter._queue.append({"quit": true})
	MaskSegmentPainter._queue.append(request)
	MaskSegmentPainter._mutex.unlock()
	MaskSegmentPainter._wake.post()
	(request["done"] as Semaphore).wait()
	assert_false(request.has("result"), "no pass ran")
	assert_eq(queued.fail_reason, "the GPU thread stopped")
	thread.wait_to_finish()
	MaskSegmentPainter._mutex.lock()
	MaskSegmentPainter._thread = null
	MaskSegmentPainter._stopping = false
	MaskSegmentPainter._mutex.unlock()
	# A full start / stop, then a pass: refused without waiting, painted on the CPU.
	MaskSegmentPainter._start_thread()
	MaskSegmentPainter._stop_thread()
	assert_false(MaskSegmentPainter._gpu_started(), "stopped")
	var late := MaskSegmentPainter.new(Rect2(0, 0, 1, 1), 4.0, Vector2i(4, 4))
	assert_eq(late._paint_gpu(PackedByteArray([1, 2])).size(), 0, "refused")
	assert_true(late.fail_reason != "", "with a reason")
	var again := _segment_case(true)
	assert_eq(again["painted"], made["expected"], "CPU after the stop")


## TASK-275p: release() after the map build answers a pass queued before it (no hang), stops the
## thread, and a pass after it paints on the CPU with the reference bytes (no warning path).
func test_release_answers_queued_passes_and_later_ones_paint_on_the_cpu() -> void:
	# In a GPU run the thread of an earlier test runs: release it first (the real device free).
	MaskSegmentPainter.release()
	var made := _segment_case(false)
	MaskSegmentPainter._start_thread()
	var queued := MaskSegmentPainter.new(Rect2(0, 0, 1, 1), 4.0, Vector2i(4, 4))
	queued.add_segment(Vector2.ZERO, Vector2.ONE, 0.1, 255, 0.1, 0)
	var request := {"painter": queued, "bytes": PackedByteArray(), "done": Semaphore.new()}
	assert_true(MaskSegmentPainter._post(request), "queued before the release")
	MaskSegmentPainter.release()
	# Answered (a result, or empty with a reason): the semaphore was posted, so this returns.
	(request["done"] as Semaphore).wait()
	assert_true(request.has("result") or queued.fail_reason != "", "the queued pass got its answer")
	assert_false(MaskSegmentPainter._gpu_started(), "the thread is stopped")
	MaskSegmentPainter.release()  # a second release is a no-op
	var after := _segment_case(true)
	assert_eq(after["painted"], made["expected"], "CPU bytes after the release")
