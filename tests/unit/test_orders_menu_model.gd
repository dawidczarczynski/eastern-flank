extends TestCase
## OrdersMenuModel (TASK-082): six slots in the README order, slot 3 by class, disabled slots
## with the validate() reason, costs and numbers from the order data, legal targets.

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")
const HOMAR := preload("res://data/units/homar_k.tres")
const K9 := preload("res://data/units/k9_thunder.tres")
const CSV_PATH := "res://assets/i18n/strings.csv"

var state: GameState
var tank: Unit
var squad: Unit
var mlrs: Unit
var enemy: Unit


func before_each() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(15), 2, 1)
	tank = state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 0)))
	squad = state.add_unit(0, SQUAD, Fixtures.at(Vector2i(-3, 0)))
	mlrs = state.add_unit(0, HOMAR, Fixtures.at(Vector2i(-6, 3)))
	enemy = state.add_unit(1, SQUAD, Fixtures.at(Vector2i(2, 0)))


func _slots(unit: Unit) -> Array:
	return OrdersMenuModel.build(state, 0, unit.id)["slots"]


func _actions(unit: Unit) -> Array[StringName]:
	var result: Array[StringName] = []
	for slot: Dictionary in _slots(unit):
		result.append(slot["action"])
	return result


func test_six_slots_in_the_readme_order_with_keys() -> void:
	var slots := _slots(tank)
	assert_eq(slots.size(), RadialRingGeometry.SLOT_COUNT)
	assert_eq(
		_actions(tank),
		(
			[&"move", &"blind_fire", &"smoke", &"resupply", &"dig_in", &"camouflage"]
			as Array[StringName]
		)
	)
	for i in slots.size():
		assert_eq(slots[i]["key"], i + 1)
		assert_false(slots[i]["empty"])
	assert_eq(slots[0]["icon"], &"move")
	assert_eq(slots[1]["icon"], &"blind")
	assert_eq(slots[3]["icon"], &"supply")
	assert_eq(slots[4]["icon"], &"dig")
	assert_eq(slots[5]["icon"], &"camo")


func test_slot_three_depends_on_the_class() -> void:
	assert_eq(_actions(tank)[2], &"smoke")
	assert_eq(_actions(squad)[2], &"ambush")
	assert_eq(_actions(mlrs)[2], &"scoot")
	assert_eq(_slots(squad)[2]["icon"], &"ambush")
	assert_eq(_slots(mlrs)[2]["icon"], &"scoot")
	# Self-propelled artillery has no class order in the data: Scoot shown disabled.
	var k9 := state.add_unit(0, K9, Fixtures.at(Vector2i(-8, 6)))
	var slot: Dictionary = _slots(k9)[2]
	assert_eq(slot["action"], &"scoot")
	assert_false(slot["enabled"])
	assert_eq(slot["reason"], "Only rocket artillery can scoot.")


func test_fresh_tank_has_move_blind_fire_smoke_and_dig_in_enabled() -> void:
	var slots := _slots(tank)
	for i in [0, 1, 2, 4]:
		assert_true(slots[i]["enabled"], "slot %d" % (i + 1))
		assert_eq(slots[i]["reason"], "")
	# Not built yet: shown disabled with their own reason.
	assert_false(slots[3]["enabled"])
	assert_eq(slots[3]["reason"], "Needs the ammunition rules (not in the game yet).")
	assert_false(slots[5]["enabled"])
	assert_eq(slots[5]["reason"], "Needs fog of war (not in the game yet).")


func test_disabled_slots_carry_the_validate_reason() -> void:
	assert_true(GameSimulation.new(state).execute(DigInCommand.new(tank.id)))
	var slots := _slots(tank)
	assert_eq(DigInCommand.new(tank.id).validate(state), "already_acted")
	assert_false(slots[4]["enabled"])
	assert_eq(slots[4]["reason"], "Already acted this turn.")
	assert_false(slots[1]["enabled"])
	assert_eq(slots[1]["reason"], "Already acted this turn.")
	# Movement is 0 after an order: Move has no hex left.
	assert_false(slots[0]["enabled"])
	assert_eq(slots[0]["reason"], "No movement left.")


func test_scoot_needs_a_shot_first() -> void:
	var slot: Dictionary = _slots(mlrs)[2]
	assert_false(slot["enabled"])
	assert_eq(ScootCommand.new(mlrs.id, mlrs.position).unit_problem(state), "not_fired")
	assert_eq(slot["reason"], "Fire first.")


func test_blind_fire_without_an_enemy_in_range_is_disabled() -> void:
	var slot: Dictionary = _slots(squad)[1]  # the enemy is 5 hexes away, range 1-2
	assert_false(slot["enabled"])
	assert_eq(slot["reason"], "No enemy in range.")


func test_enemy_turn_disables_every_slot_with_the_common_reason() -> void:
	state.current_player = 1
	for slot: Dictionary in _slots(tank):
		assert_false(slot["enabled"])
	assert_eq(_slots(tank)[4]["reason"], "NOT YOUR UNIT")


func test_details_carry_costs_and_numbers_from_the_data() -> void:
	var details: Array = OrdersMenuModel.build(state, 0, tank.id)["details"]
	var dig: Dictionary = details[4]
	assert_eq(dig["tab"], "ORDER")
	assert_eq(dig["key"], 5)
	assert_eq(dig["title"], "Dig in")
	assert_eq(dig["footer_label"], "COST")
	assert_eq(dig["footer_value"], OrdersMenuModel.COST_ACTION)
	var bonus := OrderRules.definition(OrderRules.DIG_IN).defence_bonus
	assert_eq(dig["effects"][0]["args"], ["+%d" % bonus])
	var blind: Dictionary = details[1]
	var r := OrderRules.definition(OrderRules.BLIND_FIRE).range_for(&"tank")
	assert_eq(blind["effects"][0]["args"], [r.x, r.y])
	var mlrs_blind: Dictionary = OrdersMenuModel.build(state, 0, mlrs.id)["details"][1]
	assert_eq(mlrs_blind["effects"][0]["args"], [3, 6])
	assert_eq(OrdersMenuModel.build(state, 0, mlrs.id)["details"][2]["footer_label"], "UNAVAILABLE")


func test_cost_names_the_command_point_when_the_side_is_limited() -> void:
	state.set_command_points_per_turn([2, 0] as Array[int])
	var details: Array = OrdersMenuModel.build(state, 0, tank.id)["details"]
	assert_eq(details[4]["footer_value"], OrdersMenuModel.COST_ACTION_POINT)
	assert_eq(details[0]["footer_value"], OrdersMenuModel.COST_MOVE_POINT)


func test_disabled_detail_shows_unavailable_and_reason() -> void:
	var detail: Dictionary = OrdersMenuModel.build(state, 0, tank.id)["details"][5]
	assert_true(detail["disabled"])
	assert_eq(detail["footer_label"], "UNAVAILABLE")
	assert_eq(detail["footer_value"], "Needs fog of war (not in the game yet).")


func test_summary_names_the_unit() -> void:
	var summary: Dictionary = OrdersMenuModel.build(state, 0, tank.id)["summary"]
	assert_eq(summary["tab"], "UNIT")
	assert_eq(summary["key"], 0)
	assert_eq(summary["title"], ABRAMS.display_name)
	assert_eq(summary["description"], "ORDER_RING_CHOOSE")


func test_targets_are_exactly_the_hexes_whose_command_validates() -> void:
	var moved := state.add_unit(1, SQUAD, Fixtures.at(Vector2i(0, -2)))  # a second enemy 2 hexes away
	var blind := OrdersMenuModel.targets(state, tank.id, OrderRules.BLIND_FIRE)
	assert_eq(blind.size(), 2)
	assert_true(blind.has(Fixtures.hex(enemy.position)))
	assert_true(blind.has(Fixtures.hex(moved.position)))
	var smoke := OrdersMenuModel.targets(state, tank.id, OrderRules.SMOKE)
	assert_eq(smoke.size(), 18)  # the 6 + 12 hexes at distance 1-2
	for coord in state.map.grid().coords():
		var valid := SmokeCommand.new(tank.id, Fixtures.at(coord)).validate(state) == ""
		assert_eq(smoke.has(coord), valid, "smoke %s" % coord)
	var move := OrdersMenuModel.targets(state, tank.id, OrdersMenuModel.MOVE)
	for coord in move:
		assert_eq(MoveUnitCommand.new(tank.id, Fixtures.at(coord)).validate(state), "")
	assert_false(move.has(Fixtures.hex(tank.position)))


func test_targets_do_not_change_the_state() -> void:
	var before := state.snapshot()
	OrdersMenuModel.targets(state, tank.id, OrderRules.SMOKE)
	OrdersMenuModel.build(state, 0, tank.id)
	assert_eq(state.snapshot(), before)


func test_every_text_key_is_translated() -> void:
	var keys := {}
	var file := FileAccess.open(CSV_PATH, FileAccess.READ)
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() == 3:
			keys[row[0]] = row
	var wanted: Array[String] = []
	for texts: Dictionary in OrdersMenuModel.TEXTS.values():
		for field in ["label", "title", "description", "instruction"]:
			if texts.has(field):
				wanted.append(texts[field])
	wanted.append_array(OrdersMenuModel.REASON_TEXTS.values())
	wanted.append_array(OrdersMenuModel.ORDER_REASON_TEXTS.values())
	for unit in [tank, squad, mlrs]:
		var model := OrdersMenuModel.build(state, 0, unit.id)
		for detail: Dictionary in model["details"]:
			wanted.append(detail["footer_value"])
			for effect: Dictionary in detail["effects"]:
				wanted.append(effect["label"])
	(
		wanted
		. append_array(
			[
				OrdersMenuModel.COST_ACTION_POINT,
				OrdersMenuModel.COST_MOVE_POINT,
				"ORDER_RING_CHOOSE",
				"UNIT",
				"MOVEMENT",
			]
		)
	)
	for key in wanted:
		if key != "":
			assert_true(keys.has(key), "strings.csv has '%s'" % key)


func test_descriptions_take_their_numbers_from_the_data() -> void:
	var smoke: Dictionary = OrdersMenuModel.build(state, 0, tank.id)["details"][2]
	var reach := OrderRules.definition(OrderRules.SMOKE).range_for(&"tank").y
	assert_eq(smoke["description_args"], [reach])
	var scoot: Dictionary = OrdersMenuModel.build(state, 0, mlrs.id)["details"][2]
	assert_eq(scoot["description_args"], [OrderRules.definition(OrderRules.SCOOT).move_budget])
	assert_true(scoot["footer_mixed_case"])
	# The data changes, the text follows (restored afterwards: the definitions are cached).
	var def := OrderRules.definition(OrderRules.SCOOT)
	var budget := def.move_budget
	def.move_budget = budget + 1
	var changed: Dictionary = OrdersMenuModel.build(state, 0, mlrs.id)["details"][2]
	def.move_budget = budget
	assert_eq(changed["description_args"], [budget + 1])
	assert_eq(
		String(changed["description"]) % changed["description_args"],
		"Fire and relocate: move up to %d after a shot." % (budget + 1)
	)
