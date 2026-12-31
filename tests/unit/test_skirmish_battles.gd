extends TestCase
## TASK-345d: every place, mission and side builds a playable battle with the largest ready-made
## brigades (57 units against 51). Slow.

const PlacesTest := preload("res://tests/unit/test_skirmish.gd")


func _check(place: StringName) -> void:
	for side in PlacesTest.SIDES:
		for mission in PlacesTest.MISSIONS:
			var label := "%s %s %s" % [side, place, mission]
			var setup := PlacesTest._build(side, place, mission)
			assert_true(setup != null, label)
			if setup == null:
				continue
			var state := Scenario.from_setup(setup)
			assert_true(state != null, label)
			if state == null:
				continue
			for player in 2:
				var expected := 51 if setup.factions[player] == &"poland" else 57
				assert_eq(state.units_of(player).size(), expected, label)


func test_szurpily() -> void:
	_check(&"szurpily")


func test_augustow() -> void:
	_check(&"augustow")


func test_kuznica() -> void:
	_check(&"kuznica")
