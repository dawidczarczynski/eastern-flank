extends TestCase
## TASK-345a (GDD "Brigades"): the shipped brigade rules, pricing and checking a Brigade, and the
## BattleSetup companies it becomes.

const EIGHT := {
	# id: [faction, row, units, points, max strength]
	&"rosomak": [&"poland", &"front", 6, 30, 3],
	&"m1a2_sepv3": [&"poland", &"front", 4, 40, 3],
	&"k9_thunder": [&"poland", &"artillery", 3, 21, 4],
	&"homar_k": [&"poland", &"artillery", 3, 18, 3],
	&"btr_82a": [&"russia", &"front", 6, 30, 3],
	&"t72b3": [&"russia", &"front", 3, 21, 2],
	&"2s19_msta_s": [&"russia", &"artillery", 3, 21, 4],
	&"bm27_uragan": [&"russia", &"artillery", 3, 18, 3],
}


## A brigade with these detachments in the first slots of each row.
static func _brigade(
	faction: StringName, front: Array[StringName], artillery: Array[StringName] = []
) -> Brigade:
	var brigade := Brigade.create(faction)
	for i in front.size():
		brigade.rows[0][i] = front[i]
	for i in artillery.size():
		brigade.rows[1][i] = artillery[i]
	return brigade


static func _times(id: StringName, n: int) -> Array[StringName]:
	var result: Array[StringName] = []
	result.resize(n)
	result.fill(id)
	return result


static func _validate(brigade: Brigade, budget := 350) -> String:
	return brigade.validate(BrigadeRules.shipped(), budget)


static func _problems(brigade: Brigade, budget := 350) -> Array[Dictionary]:
	return brigade.problems(BrigadeRules.shipped(), budget)


## A copy of the shipped rules whose first detachment may be changed freely.
static func _copy() -> BrigadeRules:
	var rules := BrigadeRules.shipped().duplicate() as BrigadeRules
	var list: Array[BrigadeDetachment] = rules.detachments.duplicate()
	list[0] = list[0].duplicate() as BrigadeDetachment
	rules.detachments = list
	return rules


# --- rules data ------------------------------------------------------------------------------


func test_shipped_rules_match_the_gdd() -> void:
	var rules := BrigadeRules.shipped()
	assert_eq(rules.problem(), "")
	assert_eq(rules.budget, 350)
	assert_eq(rules.unit_limit, 60)
	assert_eq(rules.rows.size(), 2)
	assert_eq([rules.rows[0].id, rules.rows[0].slots], [&"front", 12])
	assert_eq([rules.rows[1].id, rules.rows[1].slots], [&"artillery", 6])
	assert_eq(rules.detachments.size(), EIGHT.size())
	for id: StringName in EIGHT:
		var d := rules.find(id)
		assert_eq([d.faction, d.row, d.units(), d.points, d.max_strength()], EIGHT[id], String(id))


func test_rules_reject_bad_detachments() -> void:
	var rules := _copy()
	assert_eq(rules.problem(), "")
	rules.detachments[0].points = 0
	assert_eq(rules.problem(), "price of 'rosomak' must be at least 1")
	rules = _copy()
	rules.detachments[0].size = 0
	assert_eq(rules.problem(), "size of 'rosomak' must be at least 1")
	rules = _copy()
	rules.detachments[0].size = 4
	assert_eq(rules.problem(), "size of 'rosomak' is not the platoon size of its TO&E")
	for row: StringName in [&"", &"support"]:
		rules = _copy()
		rules.detachments[0].row = row
		assert_eq(rules.problem(), "detachment 'rosomak' has no row")
	rules = _copy()
	rules.detachments[0].id = &"t72b3"
	assert_true(rules.problem().contains("twice"))


# --- price and checks ------------------------------------------------------------------------


func test_points_and_units() -> void:
	var front := _times(&"rosomak", 3) + _times(&"m1a2_sepv3", 3)
	var brigade := _brigade(&"poland", front, [&"k9_thunder", &"homar_k"])
	assert_eq(brigade.points(), 249)
	assert_eq(brigade.units(), 36)
	assert_eq(_validate(brigade), "")
	assert_eq(_problems(brigade), [] as Array[Dictionary])


func test_unit_limit_edge() -> void:
	var brigade := _brigade(&"poland", _times(&"rosomak", 10))
	assert_eq([brigade.points(), brigade.units()], [300, 60])
	assert_eq(_validate(brigade), "")
	brigade.rows[1][0] = &"k9_thunder"
	assert_eq(_validate(brigade), "too_many_units")
	assert_eq(_problems(brigade), [{"code": "too_many_units", "row": -1, "slot": -1}])


func test_budget_edge() -> void:
	# 5 x 40 + 5 x 30 = 350.
	var front := _times(&"m1a2_sepv3", 5) + _times(&"rosomak", 5)
	var brigade := _brigade(&"poland", front)
	assert_eq(brigade.points(), 350)
	assert_eq(_validate(brigade), "")
	assert_eq(_validate(brigade, 349), "over_budget")
	# 351 points against 350: 3 x 40 + 7 x 30 + 21.
	brigade = _brigade(&"poland", _times(&"m1a2_sepv3", 3) + _times(&"rosomak", 7), [&"k9_thunder"])
	assert_eq(brigade.points(), 351)
	assert_eq(brigade.units(), 57)
	assert_eq(_validate(brigade), "over_budget")


func test_no_limit_per_type_and_no_compulsory_type() -> void:
	var brigade := _brigade(&"russia", _times(&"t72b3", 12))
	assert_eq([brigade.points(), brigade.units()], [252, 36])
	assert_eq(_validate(brigade), "")
	assert_eq(_validate(_brigade(&"poland", [], [&"homar_k"])), "")


## Each step repairs the first problem, so every code is seen first once, in the task's order.
func test_validate_reports_the_first_code() -> void:
	var front := _times(&"rosomak", 11) + _times(&"t72b3", 1)
	var brigade := _brigade(&"lithuania", front, [&"m1a2_sepv3", &"zeppelin"])
	brigade.rows[1].append(&"")
	assert_eq(_validate(brigade), "unknown_faction")
	brigade.faction = &"nowhere"
	assert_eq(_validate(brigade), "unknown_faction")
	brigade.faction = &"poland"
	assert_eq(_validate(brigade), "bad_slot_count")
	brigade.rows[1].pop_back()
	assert_eq(_validate(brigade), "unknown_detachment")
	brigade.rows[1][1] = &""
	assert_eq(_validate(brigade), "wrong_faction")
	brigade.rows[0][11] = &""
	assert_eq(_validate(brigade), "wrong_row")
	brigade.rows[1][0] = &"k9_thunder"
	assert_eq(_validate(brigade), "too_many_units")
	brigade.rows[0][10] = &"m1a2_sepv3"
	brigade.rows[0][9] = &"m1a2_sepv3"
	brigade.rows[1][0] = &""
	assert_eq([brigade.units(), brigade.points()], [62, 350])
	brigade.rows[0][8] = &"m1a2_sepv3"
	assert_eq(_validate(brigade), "over_budget")
	brigade.rows[0][8] = &""
	assert_eq(_validate(brigade), "")
	assert_eq(_validate(Brigade.create(&"poland")), "empty_brigade")


func test_problems_lists_all_in_code_order() -> void:
	var brigade := _brigade(
		&"poland", _times(&"rosomak", 11) + _times(&"t72b3", 1), [&"m1a2_sepv3", &"zeppelin"]
	)
	brigade.rows[1].append(&"")
	assert_eq(
		_problems(brigade),
		[
			{"code": "bad_slot_count", "row": 1, "slot": -1},
			{"code": "unknown_detachment", "row": 1, "slot": 1},
			{"code": "wrong_faction", "row": 0, "slot": 11},
			{"code": "wrong_row", "row": 1, "slot": 0},
			{"code": "too_many_units", "row": -1, "slot": -1},
			{"code": "over_budget", "row": -1, "slot": -1},
		]
	)
	var empty := Brigade.new()
	empty.faction = &"belarus"
	assert_eq(
		_problems(empty),
		[
			{"code": "unknown_faction", "row": -1, "slot": -1},
			{"code": "bad_slot_count", "row": -1, "slot": -1},
			{"code": "empty_brigade", "row": -1, "slot": -1},
		]
	)


# --- into a battle ---------------------------------------------------------------------------


static func _dicts(companies: Array[BattleSetup.Company]) -> Array:
	return companies.map(func(c: BattleSetup.Company) -> Dictionary: return c.to_dict())


func test_battle_companies() -> void:
	for faction: StringName in [&"poland", &"russia"]:
		var brigade := Brigade.create(faction)
		var own := BrigadeRules.shipped().detachments_of(faction)
		assert_eq(own.size(), 4)
		for i in 2:
			brigade.rows[0][i] = own[i].id
			brigade.rows[1][i] = own[i + 2].id
		var companies := brigade.battle_companies(1, "b7")
		assert_eq(companies.size(), 4)
		for i in 4:
			assert_eq(companies[i].player, 1)
			assert_eq(companies[i].ref, "b7/%d" % (i + 1))
			assert_eq(companies[i].unit_type, own[i].unit_type)
			assert_eq(companies[i].strength, EIGHT[own[i].id][4], String(own[i].id))
			assert_true(companies[i].detachment)


func test_place_in_the_row_has_no_effect() -> void:
	var a := _brigade(
		&"poland", [&"rosomak", &"m1a2_sepv3", &"rosomak"], [&"homar_k", &"k9_thunder"]
	)
	var b := Brigade.create(&"poland")
	b.rows[0][11] = &"rosomak"
	b.rows[0][4] = &"rosomak"
	b.rows[0][7] = &"m1a2_sepv3"
	b.rows[1][2] = &"k9_thunder"
	b.rows[1][5] = &"homar_k"
	assert_eq(_dicts(a.battle_companies(0, "x")), _dicts(b.battle_companies(0, "x")))
	assert_eq(a.battle_companies(0, "x").size(), 5)
