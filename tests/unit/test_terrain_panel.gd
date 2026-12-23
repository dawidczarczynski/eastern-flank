extends TestCase
## TerrainPanel (bottom-bar terrain strip): the rail line (TASK-299).

const Fixtures := preload("res://tests/fixtures.gd")


func _model(rail: bool) -> Dictionary:
	var grid := Fixtures.plains_grid(0)
	var c := MapTiles.offset_to_axial(2, 4)
	if rail:
		grid.set_rail_links(c, 1)
		grid.set_rail_style(
			c,
			RailStyle.make(
				RailStyle.Kind.MAIN,
				(
					RailStyle.FLAG_ELECTRIFIED
					| RailStyle.FLAG_DOUBLE
					| RailStyle.Structure.EARTHWORK << RailStyle.STRUCTURE_SHIFT
				)
			)
		)
		var world := Hex.to_world(c, Hex.SIZE)
		var points: Array[RailPoint] = [
			RailPoint.make(
				RailPoint.Kind.STATION,
				"Suwałki Główne Osobowe",
				Vector2(world.x, world.z) * MapScale.DEFAULT_METRES_PER_UNIT
			)
		]
		grid.set_rail_points(points)
	return TerrainPanelModel.build(grid, c, -1, 0, "", MapScale.DEFAULT_METRES_PER_UNIT)


func test_rail_line_shows_only_on_a_railway_hex() -> void:
	var panel := TerrainPanel.new()
	panel.show_tile(_model(false))
	assert_eq(panel.rail_text(), "")
	panel.show_tile(_model(true))
	assert_eq(
		panel.rail_text(),
		TerrainPanelModel.rail_text(_model(true), panel.tr),
	)
	assert_true(panel.rail_text().contains("Suwałki Główne Osobowe"))
	panel.show_tile(_model(false))
	assert_eq(panel.rail_text(), "", "hidden again on a plain hex")
	panel.free()


func test_rail_line_does_not_widen_the_strip() -> void:
	var panel := TerrainPanel.new()
	panel.show_tile(_model(false))
	var plain := panel.get_combined_minimum_size()
	panel.show_tile(_model(true))
	assert_eq(panel.get_combined_minimum_size().x, plain.x)
	assert_true(panel.get_combined_minimum_size().y <= StaffMapUnitStrip.SLOT_HEIGHT + 0.5)
	panel.free()
