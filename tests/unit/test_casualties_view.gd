extends TestCase
## TASK-293: squads show soldiers per HP and leave casualty figures, damaged vehicles smoke, wrecks
## and figures are view-only. Headless; a company-level battle (flag off) looks as before.

const Fixtures := preload("res://tests/fixtures.gd")
const TANK := "res://data/units/m1a2_sepv3.tres"
const SQUAD := "res://data/units/pl_mech_infantry.tres"

var _state: GameState
var _hud: Control
var _wrecks: WreckField
var _views: Array[UnitView] = []


func before_each() -> void:
	_state = GameState.new(Fixtures.plains_grid(3), 2, 1)
	_hud = Control.new()
	_wrecks = WreckField.new()
	_wrecks.quality = {"particles": true}
	_views = []


func after_each() -> void:
	for view in _views:
		view.free()
	_wrecks.free()
	_hud.free()


func _view_of(path: String, hp: int, flag: bool) -> UnitView:
	var unit := _state.add_unit(0, load(path) as UnitDefinition, Vector2i(1, 0))
	unit.hp = hp
	var view := UnitView.new()
	view.quality = {"particles": true}
	if flag:
		view.condition = UnitCondition.new(_wrecks.casualties(), _wrecks.smoke_pool())
	view.setup(unit, _state.faction_of(0), Vector3.ZERO, _hud, Callable())
	_views.append(view)
	return view


func _smoke(view: UnitView) -> DamageSmoke:
	return view.condition.damage_smoke() if view.condition != null else null


func _visible_soldiers(view: UnitView) -> int:
	var count := 0
	for slot in UnitModels.SQUAD_SIZE:
		var soldier := view.model().get_node_or_null("Soldier%d" % slot) as Node3D
		if soldier != null and soldier.visible:
			count += 1
	return count


func test_full_squad_shows_all_soldiers() -> void:
	var view := _view_of(SQUAD, 4, true)
	assert_eq(_visible_soldiers(view), 5)
	assert_eq(_wrecks.casualties().figure_count(), 0)


func test_a_hit_hides_soldiers_in_proportion_and_lays_them_down() -> void:
	var view := _view_of(SQUAD, 4, true)
	view.play_hit(1)
	assert_eq(view.condition.shown_figures(), 1)
	assert_eq(_visible_soldiers(view), 1)
	assert_eq(_wrecks.casualties().figure_count(), 4)
	view.play_hit(1)  # no change, no more figures
	assert_eq(_wrecks.casualties().figure_count(), 4)


func test_squad_starting_hurt_shows_fewer_without_figures_on_the_ground() -> void:
	var view := _view_of(SQUAD, 2, true)
	assert_eq(_visible_soldiers(view), 3)
	assert_eq(_wrecks.casualties().figure_count(), 0)


func test_squad_death_lays_down_the_rest_and_leaves_no_wreck() -> void:
	var view := _view_of(SQUAD, 2, true)
	view.play_death()
	assert_eq(_wrecks.casualties().figure_count(), 3)
	assert_eq(_wrecks.wrecks().size(), 0)


func test_flag_off_squad_is_untouched_by_hp() -> void:
	var view := _view_of(SQUAD, 10, false)
	view.play_hit(2)
	assert_eq(_visible_soldiers(view), 5)
	assert_eq(_wrecks.casualties().figure_count(), 0)


func test_damaged_vehicle_smokes_lightly_and_a_healthy_one_does_not() -> void:
	var view := _view_of(TANK, 4, true)
	assert_true(_smoke(view) == null)
	view.play_hit(3)
	assert_true(_smoke(view) == null)
	view.play_hit(2)
	assert_true(_smoke(view) != null)
	assert_true(_smoke(view).is_on())
	assert_eq(_smoke(view).smoke_factor(), CasualtyPlan.SMOKE_FACTOR)


func test_flag_off_vehicle_never_smokes_from_damage() -> void:
	var view := _view_of(TANK, 10, false)
	view.play_hit(1)
	assert_true(_smoke(view) == null)


func test_the_label_counts_against_element_hp_with_the_flag() -> void:
	assert_eq(_view_of(SQUAD, 4, true).shown_hp(), 4)


func test_tank_wreck_and_figures_change_no_game_state() -> void:
	var tank := _view_of(TANK, 1, true)
	var squad := _view_of(SQUAD, 4, true)
	var before := _state.snapshot()
	var reach_before := _state.grid.coords().size()
	squad.play_hit(1)
	tank.begin_wreck_death()
	tank.set_wreck_time(UnitView.WRECK_DURATION)
	_wrecks.adopt(tank, Vector2i(1, 0))
	assert_eq(_state.snapshot(), before)
	assert_eq(_state.grid.coords().size(), reach_before)


func test_casualty_field_keeps_its_capacity() -> void:
	var field := CasualtyField.new()
	field.capacity = 4
	for i in 7:
		field.add(Vector3(float(i), 0.0, 0.0), 0.0, Color.RED)
	assert_eq(field.figure_count(), 4)
	field.free()


func test_damage_smoke_is_registered_with_the_pool_and_gone_with_the_view() -> void:
	var view := _view_of(TANK, 1, true)
	var pool := _wrecks.smoke_pool()
	assert_true(pool != null)
	_views.erase(view)
	view.free()
	assert_eq(pool.live_emitters(), 0)


func test_damage_smoke_is_a_small_column_without_a_pooled_emitter() -> void:
	var view := _view_of(TANK, 1, true)
	var smoke := _smoke(view)
	assert_true(smoke.smoke_scale() < 1.0)
	assert_true(smoke.smoke_rise() < 0.5)
	assert_false(smoke.uses_emitter())
	var pool := _wrecks.smoke_pool()
	pool.refresh(100.0)
	pool.refresh(100.0)
	assert_true(pool.emitter_of(smoke) == null)
	assert_eq(pool.live_emitters(), 0)
