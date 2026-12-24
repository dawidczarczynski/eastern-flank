extends TestCase
## Wall-clock budget of the town ground reader (TASK-274a).


func test_the_suwalki_contact_cut_reads_within_the_budget() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	var region := Rect2i(680, 678, 40, 30)
	RegionRails.cut(layer, region)  # the chunks themselves are loaded for every battle
	var started := Time.get_ticks_usec()
	var made := TownGround.cut(layer, region, Scenario.WATER_MARGIN_M)
	var ms := (Time.get_ticks_usec() - started) / 1000.0
	assert_true(made.has_data())
	assert_true(ms <= 100.0, "read in %.1f ms" % ms)
	print("  town ground of the Suwalki cut: %d blocks in %.1f ms" % [made.blocks().size(), ms])
