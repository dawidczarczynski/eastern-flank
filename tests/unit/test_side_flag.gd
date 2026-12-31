extends TestCase
## Side flags next to side names (TASK-127): data, SideFlag, result notice, turn bar.


func test_every_side_has_a_flag() -> void:
	var dir := DirAccess.open(SideDefinition.SIDES_DIR)
	var found := 0
	for file in dir.get_files():
		var side := SideDefinition.find(StringName(file.get_basename()))
		if side == null:
			continue
		found += 1
		assert_true(side.flag != null, "side %s has a flag" % side.id)
	assert_true(found >= 2)


func test_side_flag_shows_and_hides() -> void:
	var flag := SideFlag.new()
	flag.setup(SideDefinition.find(&"nato"), Color.RED)
	assert_true(flag.visible)
	assert_true(flag.texture != null)
	assert_eq(flag.frame_colour, Color.RED)
	flag.setup(null)
	assert_false(flag.visible)
	var bare := SideDefinition.new()
	flag.setup(bare)
	assert_false(flag.visible)
	flag.free()


func test_side_is_found_from_the_faction() -> void:
	assert_eq(SideDefinition.find_for_faction(&"poland").id, &"nato")
	assert_eq(SideDefinition.find_for_faction(&"russia").id, &"russia")
	assert_true(SideDefinition.find_for_faction(&"atlantis") == null, "no side, no crash")


func test_every_faction_has_a_flag() -> void:
	for faction in FactionRegistry.all():
		assert_true(faction.flag != null, "faction %s has a flag" % faction.id)


func test_poland_shows_two_flags_and_russia_one() -> void:
	var poland := HudModel.flags_of(FactionRegistry.get_faction(&"poland"))
	assert_eq(poland.size(), 2)
	assert_true(poland[0] == SideDefinition.find(&"nato").flag)
	assert_true(poland[1] == FactionRegistry.get_faction(&"poland").flag)
	assert_eq(HudModel.flags_of(FactionRegistry.get_faction(&"russia")).size(), 1)
	assert_eq(HudModel.flags_of(null).size(), 0)


func test_faction_without_a_side_shows_only_its_own_flag() -> void:
	var faction := FactionDefinition.new()
	faction.id = &"atlantis"
	faction.flag = FactionRegistry.get_faction(&"poland").flag
	var flags := HudModel.flags_of(faction)
	assert_eq(flags.size(), 1)
	assert_true(flags[0] == faction.flag)
