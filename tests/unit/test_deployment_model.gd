extends TestCase
## DeploymentModel (TASK-210, README §10): the verdict at the cursor, the order of Tab and what the
## HUD says; nothing of it tells about the hidden enemy.

const Fixtures := preload("res://tests/fixtures.gd")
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
	assert_eq(_text(point), "Plains", "a short weapon draws no light area")
	first.definition = load("res://data/units/m1a2_sepv3.tres")
	assert_eq(_text(point), "Plains, light area is what it sees")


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


func test_tab_goes_round_the_own_units() -> void:
	assert_eq(DeploymentModel.next_unit(state, 0, -1), first)
	assert_eq(DeploymentModel.next_unit(state, 0, first.id), second)
	assert_eq(DeploymentModel.next_unit(state, 0, second.id), first)
	assert_true(DeploymentModel.next_unit(state, 5, -1) == null)


func test_tab_takes_the_next_unit_still_to_place() -> void:
	var by_hand := _by_hand(3)
	var units := by_hand.units_of(0)
	assert_eq(DeploymentModel.next_unit(by_hand, 0, -1), units[0])
	assert_true(_place(by_hand, units[1]))
	assert_eq(DeploymentModel.next_unit(by_hand, 0, units[0].id), units[2], "past the placed one")
	assert_eq(DeploymentModel.next_unplaced(by_hand, 0, units[2].id), units[0], "round again")
	assert_true(_place(by_hand, units[0]))
	assert_true(_place(by_hand, units[2]))
	assert_true(DeploymentModel.next_unplaced(by_hand, 0, units[0].id) == null)
	assert_eq(DeploymentModel.next_unit(by_hand, 0, units[0].id), units[1])


func test_the_hud_view_counts_the_own_side_only() -> void:
	var view := DeploymentModel.hud_view(state, 0, second.id)
	assert_eq([view["units"], view["left"], view["picked_id"]], [2, 0, second.id])
	assert_eq(DeploymentModel.hud_view(state, 0, -1)["picked_id"], -1)


func test_the_hud_while_the_units_are_placed_by_hand() -> void:
	var by_hand := _by_hand(2)
	var units := by_hand.units_of(0)
	assert_true(_place(by_hand, units[0]))
	var hud := BattleHud.new()
	hud.setup(0)
	hud.set_deployment_task("Hold the farm.")
	hud.set_deployment(DeploymentModel.hud_view(by_hand, 0, units[1].id), by_hand)
	hud.refresh(by_hand)  # a refresh in the middle of the phase keeps it
	assert_eq(
		hud.heading_words(), PackedStringArray([hud.tr("Place your units"), "Hold the farm."])
	)
	assert_false(hud.line.visible, "the heading stands in the time line's place")
	var slots := hud.ribbon.slots()
	assert_eq(slots.size(), 2, "the own units only")
	assert_true(slots[0].spent and slots[0].caption.ends_with(BattleRibbonModel.TICK))
	assert_false(slots[1].spent)
	assert_true(slots[1].button_pressed, "the unit in hand")
	assert_eq(hud.ribbon.count_text(), hud.tr("Still to place: %d") % 1)
	assert_true(hud.ribbon.end_turn.disabled, "not before all are placed")
	assert_false(hud.ribbon.place_rest.disabled)
	assert_eq(hud.ribbon.end_turn.text, hud.tr("Start battle"))
	assert_true(hud.button(BattleHud.ACTION_RESET_PLACES).visible)
	assert_true(_place(by_hand, units[1]))
	hud.set_deployment(DeploymentModel.hud_view(by_hand, 0, -1))
	assert_false(hud.ribbon.end_turn.disabled)
	assert_true(hud.ribbon.place_rest.disabled)
	assert_eq(hud.ribbon.count_text(), hud.tr("All in place"))
	hud.set_deployment({})
	hud.refresh(by_hand)
	assert_true(hud.line.visible)
	assert_eq(hud.heading_words().size(), 0)
	assert_eq(hud.ribbon.end_turn.text, hud.tr("End turn"))
	assert_false(hud.ribbon.place_rest.visible)
	assert_false(hud.button(BattleHud.ACTION_RESET_PLACES).visible)
	hud.free()


func test_a_platoon_has_one_slot_that_counts_and_offers_its_next_unit() -> void:
	var by_hand := _by_hand(BattleRibbonModel.SINGLE_MAX + 2)
	var units := by_hand.units_of(0)
	assert_true(_place(by_hand, units[0]))
	var knowledge := BattleKnowledge.new(0)
	var model := BattleRibbonModel.build(by_hand, knowledge, BattleNames.new(by_hand, 0), -1, true)
	var slot: Dictionary = model["slots"][0]
	assert_eq(model["slots"].size(), 1, "no platoons here: by type")
	assert_true(slot["name"].ends_with("1/%d" % units.size()), slot["name"])
	assert_eq(slot["next"], units[1].id)
	assert_false(slot["spent"])
	assert_eq(model["can_act"], Vector2i(units.size() - 1, units.size()))


## A battle with `count` own units, to be placed by hand.
func _by_hand(count: int) -> GameState:
	var made := Fixtures.battle(Fixtures.plains_grid(14), 2, 1)
	for i in count:
		@warning_ignore("integer_division")
		var tile := Vector2i(-7 + i / 4, i % 4)
		made.add_unit(0, Fixtures.infantry(), Fixtures.at(tile))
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
		DeploymentModel.CLEAR,
		DeploymentModel.OUTSIDE,
		DeploymentModel.OFF_MAP,
		DeploymentModel.WATER,
		DeploymentModel.TREES,
		DeploymentModel.BLOCKED,
		DeploymentModel.TOO_CLOSE,
		DeploymentScreen.PROMPT,
		DeploymentScreen.IDLE_PROMPT,
		DeploymentScreen.LEFT_TEXT,
		"Deploy",
		"Esc back",
		"Place your units",
		"Place for me",
		"Start battle",
		"All in place",
		"No room left: %d. Move units closer together.",
	]
	for key: String in used:
		assert_true(keys.has(key), key)
