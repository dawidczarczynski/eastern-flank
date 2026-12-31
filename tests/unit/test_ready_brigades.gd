extends TestCase
## TASK-345b: the 8 ready-made brigades of the GDD table (data/brigades/ready.tres) and the AI's
## draw.

## id: [faction, points, units, {detachment: count}]
const TABLE := {
	&"pl_steel_wall": [&"poland", 323, 41, {&"rosomak": 2, &"m1a2_sepv3": 5, &"k9_thunder": 3}],
	&"pl_town_fighters":
	[&"poland", 330, 51, {&"rosomak": 5, &"m1a2_sepv3": 3, &"k9_thunder": 2, &"homar_k": 1}],
	&"pl_long_reach":
	[&"poland", 327, 48, {&"rosomak": 3, &"m1a2_sepv3": 3, &"k9_thunder": 3, &"homar_k": 3}],
	&"pl_balanced":
	[&"poland", 340, 49, {&"rosomak": 4, &"m1a2_sepv3": 4, &"k9_thunder": 2, &"homar_k": 1}],
	&"ru_tank_fist":
	[&"russia", 342, 57, {&"btr_82a": 4, &"t72b3": 5, &"2s19_msta_s": 3, &"bm27_uragan": 3}],
	&"ru_wave":
	[&"russia", 333, 57, {&"btr_82a": 5, &"t72b3": 5, &"2s19_msta_s": 2, &"bm27_uragan": 2}],
	&"ru_fire_storm":
	[&"russia", 330, 57, {&"btr_82a": 5, &"t72b3": 3, &"2s19_msta_s": 3, &"bm27_uragan": 3}],
	&"ru_balanced":
	[&"russia", 333, 57, {&"btr_82a": 5, &"t72b3": 4, &"2s19_msta_s": 3, &"bm27_uragan": 2}],
}


func test_the_catalog_holds_the_eight_of_the_gdd() -> void:
	var catalog := ReadyBrigades.shipped()
	assert_eq(catalog.problem(BrigadeRules.shipped()), "")
	assert_eq(catalog.brigades.map(func(b: ReadyBrigade) -> StringName: return b.id), TABLE.keys())
	assert_eq(catalog.of_faction(&"poland").size(), 4)
	assert_eq(catalog.of_faction(&"russia").size(), 4)
	assert_true(catalog.find(&"nope") == null)


func test_each_brigade_matches_the_table() -> void:
	var rules := BrigadeRules.shipped()
	for id: StringName in TABLE:
		var ready := ReadyBrigades.shipped().find(id)
		var expected: Array = TABLE[id]
		var brigade := ready.brigade()
		assert_eq(ready.faction, expected[0], String(id))
		assert_eq(brigade.faction, expected[0], String(id))
		assert_true(ready.display_name != "", String(id))
		assert_eq(brigade.validate(rules, 350), "", String(id))
		assert_eq(brigade.points(), expected[1], String(id))
		assert_eq(brigade.units(), expected[2], String(id))
		assert_true(brigade.points() >= 320 and brigade.points() <= 350, String(id))
		var counts := {}
		for row in brigade.rows:
			for slot: StringName in row:
				if slot != Brigade.EMPTY:
					counts[slot] = counts.get(slot, 0) + 1
		assert_eq(counts, expected[3], String(id))


func test_too_many_for_a_row_is_reported_not_dropped() -> void:
	var ready := ReadyBrigade.new()
	ready.id = &"big"
	ready.faction = &"poland"
	ready.counts = {&"k9_thunder": 7}
	assert_eq(ready.brigade().validate(BrigadeRules.shipped(), 350), "bad_slot_count")
	ready.counts = {&"zeppelin": 1}
	assert_eq(ready.brigade().validate(BrigadeRules.shipped(), 350), "unknown_detachment")


func test_draw_is_deterministic_and_uses_every_brigade() -> void:
	for faction: StringName in [&"poland", &"russia"]:
		for player in 2:
			var picked := {}
			for seed_value in range(1, 101):
				var first := BrigadeDraw.draw(faction, 350, seed_value, player)
				assert_eq(first.faction, faction)
				assert_eq(BrigadeDraw.draw(faction, 350, seed_value, player).id, first.id)
				picked[first.id] = true
			assert_eq(picked.size(), 4, "%s %d" % [faction, player])


func test_draw_depends_on_the_player() -> void:
	var same := 0
	for seed_value in range(1, 101):
		var a := BrigadeDraw.draw(&"poland", 350, seed_value, 0)
		if a.id == BrigadeDraw.draw(&"poland", 350, seed_value, 1).id:
			same += 1
	assert_true(same < 60, str(same))


func test_draw_picks_only_affordable_ones() -> void:
	for seed_value in range(1, 30):
		var pick := BrigadeDraw.draw(&"poland", 327, seed_value, 0)
		assert_true(pick.id in [&"pl_steel_wall", &"pl_long_reach"], String(pick.id))
	assert_true(BrigadeDraw.draw(&"poland", 322, 1, 0) == null)
	assert_true(BrigadeDraw.draw(&"atlantis", 350, 1, 0) == null)
