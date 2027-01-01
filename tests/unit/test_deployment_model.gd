extends TestCase
## DeploymentModel (TASK-210, README §10): the verdict at the cursor, the order of Tab and what the
## HUD says; nothing of it tells about the hidden enemy.

const Fixtures := preload("res://tests/fixtures.gd")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")
const CSV_PATH := "res://assets/i18n/strings.csv"

var state: GameState
var sim: GameSimulation
var first: Unit
var second: Unit


func before_each() -> void:
	var grid := Fixtures.plains_grid(14)
	grid.set_terrain(Vector2i(-6, 0), Terrain.Type.WATER)
	state = Fixtures.battle(grid, 2, 1)
	first = state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(-7, 0)))
	second = state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(-7, 1)))
	state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(8, 0)))
	sim = GameSimulation.new(state)
	assert_true(sim.execute(BeginDeploymentCommand.new([0] as Array[int])))


func _text(point: Vector2) -> String:
	var same := func(key: String) -> String: return key
	return DeploymentModel.words(DeploymentModel.tag(state, first, point), same)


func test_a_legal_place_tells_the_ground() -> void:
	var point := first.position + Vector2(-60, 0)
	assert_true(DeploymentModel.tag(state, first, point)["ok"])
	assert_eq(_text(point), "Plains")


func test_each_refusal_tells_its_reason() -> void:
	var beside := second.position + Vector2(0, 38)
	var short := "UNIT_SHORT_" + String(second.definition.id).to_upper()
	assert_eq(_text(beside), "Too close to %s" % short)
	assert_eq(_text(Fixtures.at(Vector2i(-6, 0))), "Water")
	var area: DeploymentArea = state.deployment_areas[0]
	var front := area.closest(state.units_of(1)[0].position)
	assert_eq(_text(front + Vector2(60, 0)), "Outside your zone")


func test_the_verdict_is_the_command_s() -> void:
	for i in 150:
		var p := first.position + Vector2.from_angle(i * 2.4) * (i * 4.0)
		var ok := DeployUnitCommand.new(first.id, p, 0.0).validate(state) == ""
		assert_eq(DeploymentModel.tag(state, first, p)["ok"], ok, "at %s" % p)


func test_a_hidden_enemy_is_never_named() -> void:
	# Cannot happen with a shipped area; forced here: the enemy stands inside it.
	var enemy := state.units_of(1)[0]
	enemy.position = first.position + Vector2(-150, 0)
	assert_eq(_text(enemy.position), "Blocked ground")


func _slots_of(of: GameState) -> Array[Dictionary]:
	return DeploymentModel.slots(of, 0, BattleNames.new(of, 0))


func test_tab_goes_round_the_slots() -> void:
	var slots := _slots_of(state)
	var keys := [str(first.id), str(second.id)]
	assert_eq(slots.map(func(s: Dictionary) -> String: return s["key"]), keys)
	assert_eq(DeploymentModel.next_slot(slots, "")["key"], keys[0])
	assert_eq(DeploymentModel.next_slot(slots, keys[0])["key"], keys[1])
	assert_eq(DeploymentModel.next_slot(slots, keys[1])["key"], keys[0])
	assert_true(DeploymentModel.next_slot([] as Array[Dictionary], "").is_empty())


func test_tab_takes_the_next_slot_still_to_place() -> void:
	var by_hand := _by_hand(3)
	var units := by_hand.units_of(0)
	var key := func(i: int) -> String: return str(units[i].id)
	assert_true(_place(by_hand, units[1]))
	var slots := _slots_of(by_hand)
	assert_eq(DeploymentModel.next_slot(slots, key.call(0))["key"], key.call(2), "past the placed")
	assert_eq(DeploymentModel.next_unplaced(slots, key.call(2))["key"], key.call(0), "round again")
	assert_true(_place(by_hand, units[0]))
	assert_true(_place(by_hand, units[2]))
	slots = _slots_of(by_hand)
	assert_true(DeploymentModel.next_unplaced(slots, key.call(0)).is_empty())
	assert_eq(DeploymentModel.next_slot(slots, key.call(0))["key"], key.call(1))


func test_the_hud_view_counts_the_own_side_only() -> void:
	var names := BattleNames.new(state, 0)
	var view := DeploymentModel.hud_view(state, 0, names, str(second.id), second.id)
	assert_eq(
		[view["slots"].size(), view["left"], view["picked_id"], view["platoons"]],
		[2, 0, second.id, false]
	)
	assert_eq(DeploymentModel.hud_view(state, 0, names)["picked_id"], -1)


func test_the_hud_while_the_units_are_placed_by_hand() -> void:
	var by_hand := _by_hand(2)
	var units := by_hand.units_of(0)
	var names := BattleNames.new(by_hand, 0)
	assert_true(_place(by_hand, units[0]))
	var hud := BattleHud.new()
	hud.setup(0)
	hud.set_deployment_task("Hold the farm.")
	var key := str(units[1].id)
	hud.set_deployment(DeploymentModel.hud_view(by_hand, 0, names, key, units[1].id), by_hand)
	hud.refresh(by_hand)  # a refresh in the middle of the phase keeps it
	assert_eq(
		hud.heading_words(),
		PackedStringArray([hud.tr("Place your units: %d left") % 1, "Hold the farm."])
	)
	assert_false(hud.line.visible, "the heading stands in the time line's place")
	assert_false(hud.ribbon.visible, "the list and the bar stand in the ribbon's")
	var list := hud.deployment_list
	assert_eq(list.slot(str(units[0].id)).state, DeploymentSlot.State.PLACED)
	assert_true(list.slot(str(units[0].id)).text().begins_with(DeploymentSlot.TICK))
	assert_eq(list.slot(key).state, DeploymentSlot.State.IN_HAND)
	assert_true(list.hint_text().contains(names.unit_name(units[1])), list.hint_text())
	var bar := hud.deployment_bar
	assert_eq(bar.count_text(), hud.tr("%d of %d units placed") % [1, 2])
	assert_true(bar.start.disabled, "not before all are placed")
	assert_true(bar.place_rest.visible and not bar.place_rest.disabled)
	assert_true(_place(by_hand, units[1]))
	hud.set_deployment(DeploymentModel.hud_view(by_hand, 0, names))
	assert_false(bar.start.disabled)
	assert_false(bar.place_rest.visible)
	assert_eq(hud.heading_words()[0], hud.tr("Everyone is placed"))
	hud.set_deployment({})
	hud.refresh(by_hand)
	assert_true(hud.line.visible and hud.ribbon.visible)
	assert_eq(hud.heading_words().size(), 0)
	assert_false(list.visible or bar.visible)
	hud.free()


func test_a_platoon_has_one_slot_with_its_make_up() -> void:
	var by_hand := _by_hand(BattleRibbonModel.SINGLE_MAX + 2, SQUAD)
	var units := by_hand.units_of(0)
	for i in units.size():
		units[i].platoon = "a" if i < 6 else "b"
	assert_true(_place(by_hand, units[0]))
	var slots := _slots_of(by_hand)
	assert_eq(slots.size(), 2)
	assert_eq([slots[0]["platoon"], slots[0]["ids"].size(), slots[0]["placed"]], ["a", 6, 1])
	assert_false(DeploymentModel.is_placed(slots[0]))
	assert_eq(slots[0]["parts"], [["PLATOON_SQUADS", 6]])
	assert_eq(DeploymentModel.slot_of(slots, units[7].id)["key"], "b")
	var names := BattleNames.new(by_hand, 0)
	var view := DeploymentModel.hud_view(by_hand, 0, names, "b")
	assert_eq([view["left"], view["hand_name"]], [2, names.platoon_name("b")])
	assert_true(view["platoons"])


## A battle with `count` own units, to be placed by hand.
func _by_hand(count: int, definition := Fixtures.infantry()) -> GameState:
	var made := Fixtures.battle(Fixtures.plains_grid(14), 2, 1)
	for i in count:
		@warning_ignore("integer_division")
		var tile := Vector2i(-7 + i / 4, i % 4)
		made.add_unit(0, definition, Fixtures.at(tile))
	made.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(8, 0)))
	assert_true(
		GameSimulation.new(made).execute(BeginDeploymentCommand.new([0] as Array[int], true))
	)
	return made


func _place(in_state: GameState, unit: Unit) -> bool:
	var at: Variant = Deployment.nearest_valid(in_state, unit, unit.position)
	return (
		at != null
		and GameSimulation.new(in_state).execute(DeployUnitCommand.new(unit.id, at, unit.facing))
	)


func test_the_area_mesh_covers_the_area_and_knows_the_edge() -> void:
	var area: DeploymentArea = state.deployment_areas[0]
	var front := area.closest(state.units_of(1)[0].position)
	assert_eq(roundi(area.edge_distance(front + Vector2(-80, 0))), 80)
	assert_eq(roundi(area.edge_distance(front + Vector2(10, 0))), -10)
	var mesh := DeploymentAreaView.build_mesh(
		area, func(p: Vector2) -> Vector3: return Vector3(p.x, 0, p.y)
	)
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var box := mesh.get_aabb()
	for p in area.outline():
		assert_true(box.grow(0.1).has_point(Vector3(p.x, 0, p.y)), "covers %s" % p)
	for i in range(0, vertices.size(), 7):
		var p := Vector2(vertices[i].x, vertices[i].z)
		assert_true(absf(uvs[i].x - area.edge_distance(p)) < 0.05)


func test_every_text_is_translated() -> void:
	var keys := {}
	var file := FileAccess.open(CSV_PATH, FileAccess.READ)
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() >= 3 and row[2] != "":
			keys[row[0]] = true
	var used: Array = [
		DeploymentModel.OUTSIDE,
		DeploymentModel.OFF_MAP,
		DeploymentModel.WATER,
		DeploymentModel.TREES,
		DeploymentModel.BLOCKED,
		DeploymentModel.TOO_CLOSE,
		DeploymentScreen.LEFT_TEXT,
		"Your platoons",
		"Your units",
		"Place your units: %d left",
		"Everyone is placed",
		"%d of %d platoons placed",
		"%d of %d units placed",
		"Place the rest for me",
		"DEPLOY_HINT_PLATOONS",
		"DEPLOY_HINT_UNITS",
		"DEPLOY_HINT_MOVE",
		"DEPLOY_HINT_MOVE_UNITS",
		"DEPLOY_HINT_HAND %s",
		"PLATOON %s",
		"PLATOON_OF %s %s",
		"Start battle",
		"No room left: %d. Move units closer together.",
	]
	for word: String in DeploymentModel.PARTS.values():
		for form: String in ["ONE", "FEW", "MANY"]:
			used.append("%s_%s %%d" % [word, form])
	for key: String in used:
		assert_true(keys.has(key), key)
