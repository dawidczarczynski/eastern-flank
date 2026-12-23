extends TestCase
## TASK-293: figures of a squad per HP, which soldiers fall, who smokes. Pure numbers.

const SQUAD := "res://data/units/pl_mech_infantry.tres"
const TANK := "res://data/units/m1a2_sepv3.tres"
const T72 := "res://data/units/t72b3.tres"


func test_full_squad_at_element_hp() -> void:
	assert_eq(CasualtyPlan.figures(4, 4), 5)


func test_one_hp_of_four_is_a_quarter() -> void:
	assert_eq(CasualtyPlan.figures(1, 4), 1)


func test_figures_follow_hp_in_between() -> void:
	assert_eq(CasualtyPlan.figures(3, 4), 4)
	assert_eq(CasualtyPlan.figures(2, 4), 3)


func test_alive_squad_shows_at_least_one_figure() -> void:
	assert_eq(CasualtyPlan.figures(1, 10), 1)
	assert_eq(CasualtyPlan.figures(1, 100), 1)


func test_dead_squad_shows_none_and_overheal_is_capped() -> void:
	assert_eq(CasualtyPlan.figures(0, 4), 0)
	assert_eq(CasualtyPlan.figures(9, 4), 5)


func test_figures_never_rise_as_hp_falls() -> void:
	var last := 99
	for hp in range(4, -1, -1):
		var n := CasualtyPlan.figures(hp, 4)
		assert_true(n <= last)
		last = n


func test_fallen_slots_are_the_highest_ones_first() -> void:
	assert_eq(CasualtyPlan.fallen_slots(5, 3), [4, 3])
	assert_eq(CasualtyPlan.fallen_slots(3, 0), [2, 1, 0])
	assert_eq(CasualtyPlan.fallen_slots(2, 2), [])
	assert_eq(CasualtyPlan.fallen_slots(2, 4), [])


func test_only_squads_show_losses_and_only_with_the_flag() -> void:
	var squad := load(SQUAD) as UnitDefinition
	var tank := load(TANK) as UnitDefinition
	assert_true(CasualtyPlan.shows_losses(squad, true))
	assert_false(CasualtyPlan.shows_losses(squad, false))
	assert_false(CasualtyPlan.shows_losses(tank, true))


func test_damaged_vehicle_smokes_only_with_the_flag_and_while_alive() -> void:
	var tank := load(TANK) as UnitDefinition  # element HP 4: damaged at 2
	assert_false(CasualtyPlan.smokes(tank, 3, true))
	assert_true(CasualtyPlan.smokes(tank, 2, true))
	assert_true(CasualtyPlan.smokes(tank, 1, true))
	assert_false(CasualtyPlan.smokes(tank, 0, true))
	assert_false(CasualtyPlan.smokes(tank, 1, false))
	var t72 := load(T72) as UnitDefinition  # element HP 3: damaged at 1
	assert_false(CasualtyPlan.smokes(t72, 2, true))
	assert_true(CasualtyPlan.smokes(t72, 1, true))


func test_a_squad_never_smokes() -> void:
	assert_false(CasualtyPlan.smokes(load(SQUAD) as UnitDefinition, 1, true))


func test_damage_smoke_is_a_lighter_and_smaller_column_than_a_wreck() -> void:
	assert_true(CasualtyPlan.SMOKE_FACTOR > 0.0)
	assert_true(CasualtyPlan.SMOKE_FACTOR < 1.0)
	assert_true(CasualtyPlan.SMOKE_SCALE < 1.0)
	assert_true(CasualtyPlan.SMOKE_RISE < CasualtyPlan.SMOKE_SCALE)
