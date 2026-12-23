extends TestCase
## ReadyBlocks (TASK-304): the ready counter never grows past ten blocks, so many units (the
## vehicle-level battle) cannot push END TURN off the bottom bar.

const Fixtures := preload("res://tests/fixtures.gd")


func _blocks(ready: int, total: int) -> ReadyBlocks:
	var blocks := ReadyBlocks.new()
	blocks.set_counts(ready, total, Color.BLUE)
	return blocks


func test_up_to_ten_units_keep_the_design_blocks() -> void:
	for total: int in [1, 4, 10]:
		var blocks := _blocks(1, total)
		assert_eq(blocks.get_minimum_size(), Vector2(total * 17 - 3, 8))
		assert_false(blocks.is_continuous())
		for i in total:
			assert_eq(blocks.block_rect(i), Rect2(i * 17, 0, 14, 8))
		blocks.free()


func test_no_units_take_no_width() -> void:
	var blocks := _blocks(0, 0)
	assert_eq(blocks.get_minimum_size(), Vector2(0, 8))
	blocks.free()


func test_more_units_shrink_the_blocks_within_the_same_width() -> void:
	for total: int in [11, 20, 31, 33]:
		var blocks := _blocks(total, total)
		assert_eq(blocks.get_minimum_size(), Vector2(ReadyBlocks.MAX_WIDTH, 8), "%d" % total)
		assert_false(blocks.is_continuous(), "%d" % total)
		var end := 0.0
		for i in total:
			var rect := blocks.block_rect(i)
			assert_true(rect.size.x >= ReadyBlocks.MIN_BLOCK, "%d: block %d" % [total, i])
			if i > 0:
				assert_true(rect.position.x > end, "%d: gap before %d" % [total, i])
			end = rect.end.x
		assert_true(end <= ReadyBlocks.MAX_WIDTH, "%d ends at %f" % [total, end])
		blocks.free()


func test_too_many_units_become_one_bar_filled_to_the_ready_share() -> void:
	var blocks := _blocks(59, 59)
	assert_true(blocks.is_continuous())
	assert_eq(blocks.get_minimum_size(), Vector2(ReadyBlocks.MAX_WIDTH, 8))
	assert_eq(blocks.fill_width(), ReadyBlocks.MAX_WIDTH)
	blocks.set_counts(0, 59, Color.BLUE)
	assert_eq(blocks.fill_width(), 0.0)
	blocks.set_counts(1, 59, Color.BLUE)
	assert_true(blocks.fill_width() >= 1.0, "one ready unit stays visible")
	blocks.free()


func test_the_end_turn_module_does_not_grow_with_many_units() -> void:
	var hud := BattleHud.new()
	hud.setup(0)
	var grid := Fixtures.plains_grid(6)
	var coords: Array[Vector2i] = []
	coords.assign(grid.coords())
	var bar := hud.find_child("EndTurnButton", true, false).get_parent() as Control
	var widths: Array[float] = []
	for count: int in [10, 31, 59]:
		var state := GameState.new(grid, 2, 1)
		for i in count:
			state.add_unit(0, Fixtures.infantry(), coords[i])
		hud.refresh(state)
		assert_eq((hud.find_child("ReadyBlocks", true, false) as ReadyBlocks).total, count)
		widths.append(bar.get_combined_minimum_size().x)
	assert_eq(widths[1], widths[0], "31 units")
	assert_eq(widths[2], widths[0], "59 units")
	hud.free()
