extends TestCase
## SideDefinition: every side and faction has its flag, a side is found from its faction (TASK-127).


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


func test_side_is_found_from_the_faction() -> void:
	assert_eq(SideDefinition.find_for_faction(&"poland").id, &"nato")
	assert_eq(SideDefinition.find_for_faction(&"russia").id, &"russia")
	assert_true(SideDefinition.find_for_faction(&"atlantis") == null, "no side, no crash")


func test_every_faction_has_a_flag() -> void:
	for faction in FactionRegistry.all():
		assert_true(faction.flag != null, "faction %s has a flag" % faction.id)
