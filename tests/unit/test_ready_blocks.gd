extends TestCase
## ReadyBlocks (TASK-304): the ready counter never grows past eight blocks, so many units (the
## vehicle-level battle) cannot push END TURN off the bottom bar.

const Fixtures := preload("res://tests/fixtures.gd")


func _blocks(ready: int, total: int) -> ReadyBlocks:
	var blocks := ReadyBlocks.new()
	blocks.set_counts(ready, total, Color.BLUE)
	return blocks


func test_up_to_eight_units_keep_the_design_blocks() -> void:
	for total: int in [1, 4, 8]:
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
	for total: int in [9, 10, 20, 31, 33]:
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


## In the tree, because outside it Godot keeps the first minimum sizes it computed.
func test_the_end_turn_module_does_not_grow_past_eight_units() -> void:
	var widths: Array[float] = []
	for count: int in [4, 8, 10, 31, 59]:
		var hud := BattleHud.new()
		(Engine.get_main_loop() as SceneTree).root.add_child(hud)
		hud.setup(0)
		hud.refresh(_state_with(count))
		assert_eq((hud.find_child("ReadyBlocks", true, false) as ReadyBlocks).total, count)
		var module := hud.find_child("EndTurnBlock", true, false) as Control
		widths.append(module.get_combined_minimum_size().x)
		hud.free()
	assert_true(widths[1] > widths[0], "the module follows the strip up to eight units")
	for i in range(2, widths.size()):
		assert_eq(widths[i], widths[1])


## Measured on 1280 x 720 renders of the default battle: the bar has room for a 143 px strip.
func test_the_strip_fits_the_bar_of_a_1280_px_window() -> void:
	assert_true(ReadyBlocks.MAX_WIDTH <= 143.0)


func _state_with(count: int) -> GameState:
	var grid := Fixtures.plains_grid(6)
	var coords: Array[Vector2i] = []
	coords.assign(grid.coords())
	var state := Fixtures.battle(grid, 2, 1)
	for i in count:
		state.add_unit(0, Fixtures.infantry(), Fixtures.at(coords[i]))
	return state
