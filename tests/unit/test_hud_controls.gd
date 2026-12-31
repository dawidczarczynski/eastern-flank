extends TestCase


func test_framed_panel_reserves_frame_padding_and_tab() -> void:
	var panel := FramedPanel.new()
	panel.padding = Vector2(12, 9)
	assert_eq(panel.get_theme_constant(&"margin_left"), 13)
	assert_eq(panel.get_theme_constant(&"margin_top"), 10)
	assert_eq(panel.tab_height(), 0.0)
	panel.tab_text = "TEREN"
	assert_true(panel.tab_height() > 12.0)
	assert_eq(panel.get_theme_constant(&"margin_top"), 10 + int(panel.tab_height()))
	panel.free()


func test_hatch_bar_builds_stripes_inside_its_size() -> void:
	var bar := HatchBar.new(UiPalette.AMBER, Vector2(150, 3), false)
	bar.size = Vector2(150, 3)
	bar._rebuild()
	assert_true(bar._stripes.size() > 10)
	bar.wide = true
	assert_true(bar._stripes.size() < 20)
	bar.free()


func test_bracketed_wraps_text_in_amber_brackets() -> void:
	var tag := Bracketed.new("TRACKED")
	assert_eq(tag.get_child_count(), 3)
	assert_eq((tag.get_child(0) as Label).text, "[")
	assert_eq((tag.get_child(1) as Label).text, "TRACKED")
	assert_eq((tag.get_child(2) as Label).text, "]")
	tag.text = "FOOT"
	assert_eq((tag.get_child(1) as Label).text, "FOOT")
	tag.free()


func test_action_icons_exist_for_every_button_and_fit_the_grid() -> void:
	var grid := Rect2(0.0, 0.0, ActionIcons.GRID, ActionIcons.GRID).grow(0.001)
	for id in ActionIcons.IDS:
		var lines := ActionIcons.polylines(id)
		assert_true(not lines.is_empty() or ActionIcons.text(id, false) != "", String(id))
		for line in lines:
			for p in line:
				assert_true(grid.has_point(p), "%s point %s" % [id, p])
	assert_true(ActionIcons.polylines(&"nope").is_empty())


func test_action_button_has_tooltip_parts() -> void:
	var bar := ActionBar.new()
	bar.add_action(&"save", "SAVE MATCH", "F5", false, "TIP_SAVE_MATCH")
	var button := bar.button(&"save")
	assert_eq(button.key_text(), "F5")
	assert_true(button.tip_text() != "" and button.tip_text() != "TIP_SAVE_MATCH")
	assert_eq(button.tooltip_text, button.label_text())
	var tip := button._make_custom_tooltip("") as Control
	assert_true(tip != null)
	tip.free()
	bar.free()
