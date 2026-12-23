extends TestCase
## Auto-resolve of vehicle-level battles scales the damage of a round (TASK-287); company-level
## battles never read the scale.

const Fixtures := preload("res://tests/fixtures.gd")


func _rules(scale: int, rounds := 1) -> AutoResolveRules:
	var rules := AutoResolveRules.new()
	rules.default_rounds = rounds
	rules.break_share = 100
	rules.vehicle_loss_scale = scale
	return rules


func _losses(setup: BattleSetup, rules: AutoResolveRules) -> Array[int]:
	var result: Array[int] = []
	for company in AutoResolve.resolve(setup, rules).companies:
		result.append(company.losses())
	return result


func test_company_level_battles_ignore_the_scale() -> void:
	for s in range(1, 11):
		var setup := Fixtures.auto_case("mirror", s)
		assert_eq(
			AutoResolve.resolve(setup, _rules(300, 12)).to_dict(),
			AutoResolve.resolve(setup, _rules(100, 12)).to_dict()
		)


func test_vehicle_level_round_damage_is_scaled_half_up() -> void:
	var seen_odd := false
	for s in range(1, 21):
		var setup := Fixtures.auto_case("mirror", s)
		var plain := _losses(setup, _rules(100))
		setup.vehicle_level = true
		assert_eq(_losses(setup, _rules(100)), plain, "100 % = the company-level round")
		var double := _losses(setup, _rules(200))
		var half := _losses(setup, _rules(50))
		for i in plain.size():
			if plain[i] == setup.companies[i].strength:
				continue  # destroyed: the damage was capped
			assert_eq(double[i], mini(plain[i] * 2, setup.companies[i].strength))
			@warning_ignore("integer_division")
			assert_eq(half[i], (plain[i] + 1) / 2)
			seen_odd = seen_odd or plain[i] % 2 == 1
	assert_true(seen_odd, "a half was rounded")


func test_shipped_scale_and_problem() -> void:
	assert_eq(AutoResolveRules.shipped().vehicle_loss_scale, 200)
	assert_eq(AutoResolveRules.new().vehicle_loss_scale, 100)
	assert_true(_rules(0).problem() != "")
	assert_eq(_rules(1).problem(), "")


func test_vehicle_level_is_deterministic() -> void:
	var setup := Fixtures.auto_case("mirror", 7)
	setup.vehicle_level = true
	assert_eq(AutoResolve.resolve(setup).to_dict(), AutoResolve.resolve(setup).to_dict())
