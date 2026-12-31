extends TestCase
## TASK-233: the pooled fire lights, wreck smoke and motion dust keep a fixed number of nodes
## whatever the number of wrecks and vehicles.

const Fixtures := preload("res://tests/fixtures.gd")
const TANK := "res://data/units/m1a2_sepv3.tres"

var _free: Array[Node] = []


func after_each() -> void:
	for node in _free:
		if is_instance_valid(node):
			node.free()
	_free.clear()


func _lights(count: int, distance := 25.0) -> FireLightPool:
	var pool := FireLightPool.new()
	pool.setup(count, distance)
	_free.append(pool)
	return pool


func _settle(pool: Node, times := 3) -> void:
	for _i in times:
		pool.call("refresh", 100.0)


func test_light_pool_never_lights_more_than_its_capacity() -> void:
	var pool := _lights(8)
	for i in 40:
		pool.set_source(i + 1, Vector3(i, 0.0, 0.0), 1.0, Color.ORANGE, 2.0, 0.1)
	_settle(pool)
	assert_eq(pool.live_count(), 8)
	assert_eq(pool.get_child_count(), 16, "capacity plus fading-out spares")


func test_light_pool_prefers_the_young_blaze_at_equal_distance() -> void:
	var pool := _lights(1)
	pool.set_source(1, Vector3.ZERO, 1.0, Color.ORANGE, 2.0, 0.1)
	pool.refresh(60.0)  # source 1 grows old
	pool.set_source(2, Vector3.ZERO, 6.0, Color.ORANGE, 2.0, 0.1)
	_settle(pool, 4)
	assert_true(pool.light_of(2) != null)
	assert_true(pool.light_of(1) == null)


func test_light_fades_in_instead_of_popping() -> void:
	var pool := _lights(2)
	pool.set_source(1, Vector3.ZERO, 1.0, Color.ORANGE, 2.0, 0.5)
	pool.refresh(0.0)  # lent at weight 0
	pool.refresh(0.1)
	var light := pool.light_of(1)
	assert_true(light != null)
	assert_true(light.light_energy > 0.0 and light.light_energy < 1.0)
	pool.refresh(1.0)
	assert_eq(pool.light_of(1).light_energy, 1.0)


func test_removed_source_fades_out_and_frees_its_light() -> void:
	var pool := _lights(1)
	pool.set_source(1, Vector3.ZERO, 1.0, Color.ORANGE, 2.0, 0.1)
	_settle(pool)
	pool.remove_source(1)
	pool.refresh(0.2)
	assert_eq(pool.lit_count(), 1, "still fading")
	pool.refresh(1.0)
	assert_eq(pool.lit_count(), 0)


func test_sources_beyond_the_range_get_no_light_without_a_camera_only_when_far() -> void:
	var pool := _lights(2)
	pool.set_source(1, Vector3.ZERO, 1.0, Color.ORANGE, 2.0, 0.1)
	_settle(pool)
	assert_eq(pool.live_count(), 1, "no camera: every source counts as near")


func test_evicted_light_fades_out_instead_of_popping() -> void:
	var pool := _lights(8)
	for i in 8:
		pool.set_source(i + 1, Vector3(10 + i, 0.0, 0.0), 1.0, Color.ORANGE, 2.0, 0.1)
	_settle(pool)
	assert_eq(pool.live_count(), 8)
	var before: Array[float] = []
	for child in pool.get_children():
		before.append((child as OmniLight3D).light_energy)
	pool.set_source(99, Vector3.ZERO, 1.0, Color.ORANGE, 2.0, 0.1)  # nearer than all
	pool.refresh(0.05)
	var lit := 0
	for i in before.size():
		var energy := (pool.get_child(i) as OmniLight3D).light_energy
		if before[i] > 0.0:
			assert_true(energy > 0.0, "no light is cut to 0 in one step")
			lit += 1
	assert_eq(lit, 8)
	assert_true(pool.live_count() <= 8)
	_settle(pool)
	assert_true(pool.light_of(99) != null)
	assert_eq(pool.lit_count(), 8)


func _smoke_pool(emitters: int) -> WreckSmokePool:
	var pool := WreckSmokePool.new()
	pool.setup(emitters, 30.0, 90.0, 24)
	_free.append(pool)
	return pool


func _wreck_in(pool: WreckSmokePool, at: Vector3) -> WreckView:
	var wreck := WreckView.new()
	var body := Node3D.new()
	body.add_child(MeshInstance3D.new())
	wreck.position = at
	wreck.setup(1, Vector2.ZERO, 0.0, body, {"particles": true}, pool, null)
	_free.append(wreck)
	return wreck


func test_smoke_pool_owns_a_fixed_number_of_emitters() -> void:
	var pool := _smoke_pool(4)
	for i in 30:
		_wreck_in(pool, Vector3(i, 0.0, 0.0))
	_settle(pool)
	assert_eq(pool.emitter_node_count(), 4)
	assert_eq(pool.live_emitters(), 4)
	assert_eq(
		pool.billboard_columns(), 24, "the next nearest wrecks show a column, at most billboard_max"
	)


func test_billboard_column_fades_in_while_emitter_ramps_in() -> void:
	var pool := _smoke_pool(1)
	var near := _wreck_in(pool, Vector3.ZERO)
	pool.refresh(0.0)
	assert_true(pool.emitter_of(near) != null)
	pool.refresh(0.2)
	var emitter := pool.emitter_of(near)
	assert_true(emitter.amount_ratio < 1.0, "the emission ramps in")
	pool.refresh(2.0)
	assert_eq(emitter.amount_ratio, 1.0)
	assert_eq(pool.billboard_columns(), 0, "its column is gone once the emitter carries it")


func test_stopped_smoke_leaves_no_emitter_and_no_column() -> void:
	var pool := _smoke_pool(2)
	var wreck := _wreck_in(pool, Vector3.ZERO)
	_settle(pool)
	for _turn in WreckLife.SMOKE_TURNS:
		wreck.on_turn_started()
	_settle(pool)
	assert_eq(pool.live_emitters(), 0)
	assert_eq(pool.billboard_columns(), 0)


func test_freed_wreck_returns_its_emitter() -> void:
	var pool := _smoke_pool(1)
	var wreck := _wreck_in(pool, Vector3.ZERO)
	_settle(pool)
	assert_eq(pool.live_emitters(), 1)
	_free.erase(wreck)
	wreck.free()
	_settle(pool)
	assert_eq(pool.live_emitters(), 0)


func test_motion_pool_lends_a_set_only_while_the_vehicle_drives() -> void:
	var pool := MotionFxPool.new()
	pool.setup(2, 30.0)
	_free.append(pool)
	var vehicles: Array[Node3D] = []
	var fx: Array[MotionFx] = []
	for i in 5:
		var root := Node3D.new()
		var model := Node3D.new()
		model.name = "Model"
		model.add_child(MeshInstance3D.new())
		root.add_child(model)
		_free.append(root)
		var motion := MotionFx.new()
		motion.setup(root, model, &"tank", Vector2.ZERO, pool)
		vehicles.append(root)
		fx.append(motion)
		assert_eq(root.get_child_count(), 1, "a standing vehicle owns no emitter")
	assert_eq(pool.set_count(), 2)
	for motion in fx:
		motion.begin()
	assert_eq(pool.leased_count(), 2, "only two sets exist")
	fx[0].end()
	assert_eq(pool.leased_count(), 1)
	assert_false(fx[0].has_lease())
	assert_true(fx[1].has_lease())


func test_freeing_a_leasing_vehicle_returns_its_set() -> void:
	var pool := MotionFxPool.new()
	pool.setup(1, 30.0)
	_free.append(pool)
	var view := UnitView.new()
	view.quality = {"particles": true}
	view.motion_pool = pool
	var state := Fixtures.battle(Fixtures.plains_grid(3), 2, 1)
	var unit := state.add_unit(0, load(TANK) as UnitDefinition, Fixtures.at(Vector2i(1, 0)))
	var hud := Control.new()
	var root := (Engine.get_main_loop() as SceneTree).root
	root.add_child(view)
	view.setup(unit, state.faction_of(0), Vector3.ZERO, hud, Callable())
	_free.append(hud)
	view.drive_effects(0.5, 1.0)
	assert_eq(pool.leased_count(), 1)
	view.free()
	assert_eq(pool.leased_count(), 0)


## A source picked at the last selection may end before the next one (a big enemy turn).
func test_a_picked_source_that_is_gone_gets_no_light() -> void:
	var pool := _lights(2)
	pool.refresh(0.0)  # the selection is fresh: none follows at once
	pool._picked.assign([7])
	pool.refresh(0.0)
	assert_eq(pool.live_count(), 0)
