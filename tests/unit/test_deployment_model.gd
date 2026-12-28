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


func _text(point: Vector2) -> Array[String]:
	var tag := DeploymentModel.tag(state, first, point)
	var same := func(key: String) -> String: return key
	return [tag["title"], DeploymentModel.detail_text(tag, same)]


func test_a_legal_place_tells_the_ground_and_its_height() -> void:
	var point := first.position + Vector2(-60, 0)
	var tag := DeploymentModel.tag(state, first, point)
	assert_true(tag["ok"])
	var metres := TerrainPanelModel.elevation_metres(state.map.grid(), Vector2i(-7, 0))
	assert_eq(_text(point), ["CLEAR", "PLAINS · %d m" % metres] as Array[String])


func test_each_refusal_tells_its_reason() -> void:
	var beside := second.position + Vector2(0, 38)
	var need := state.min_distance(first, second)
	var short := second.definition.short_name
	assert_eq(
		_text(beside), ["TOO CLOSE", "38 m to %s, needs %d m" % [short, need]] as Array[String]
	)
	assert_eq(_text(Fixtures.at(Vector2i(-6, 0))), ["BLOCKED GROUND", "Water"] as Array[String])
	var area: DeploymentArea = state.deployment_areas[0]
	var out := first.position + Vector2(-(area.margin_m + 60.0), 0)
	assert_eq(_text(out), ["OUTSIDE THE AREA", "60 m from the edge"] as Array[String])


func test_the_verdict_is_the_command_s() -> void:
	for i in 150:
		var p := first.position + Vector2.from_angle(i * 2.4) * (i * 4.0)
		var ok := DeployUnitCommand.new(first.id, p, 0.0).validate(state) == ""
		assert_eq(DeploymentModel.tag(state, first, p)["ok"], ok, "at %s" % p)


func test_a_hidden_enemy_is_never_named() -> void:
	# Cannot happen with a shipped area; forced here: the enemy stands inside it.
	var enemy := state.units_of(1)[0]
	enemy.position = first.position + Vector2(-150, 0)
	assert_eq(_text(enemy.position), ["BLOCKED GROUND", ""] as Array[String])


func test_tab_goes_round_the_own_units() -> void:
	assert_eq(DeploymentModel.next_unit(state, 0, -1), first)
	assert_eq(DeploymentModel.next_unit(state, 0, first.id), second)
	assert_eq(DeploymentModel.next_unit(state, 0, second.id), first)
	assert_true(DeploymentModel.next_unit(state, 5, -1) == null)


func test_the_hud_view_counts_the_own_side_only() -> void:
	var view := DeploymentModel.hud_view(state, 0, second.id)
	assert_eq(view["units"], 2)
	assert_eq(view["picked"], 1)
	assert_eq(DeploymentModel.hud_view(state, 0, -1)["picked"], -1)
	var hud := BattleHud.new()
	hud.setup(0)
	hud.refresh(state)
	hud.set_deployment(view)
	hud.refresh(state)  # a refresh in the middle of the phase keeps it
	var enemy_meta := hud.find_child("Side1", true, false).find_child("Meta", true, false) as Label
	assert_eq(enemy_meta.text, hud.tr("WAITING").to_upper())
	var number := hud.find_child("TurnNumber", true, false) as Label
	assert_eq(number.text, hud.tr("DEPLOYMENT").to_upper())
	assert_eq(hud.end_button().get("caption"), hud.tr("START BATTLE").to_upper())
	assert_true(hud.action_bar().button(BattleHud.ACTION_RESET_PLACES).visible)
	hud.set_deployment({})
	hud.refresh(state)
	assert_eq(number.text, "01")
	assert_eq(hud.end_button().get("caption"), hud.tr("End turn").to_upper())
	assert_false(hud.action_bar().button(BattleHud.ACTION_RESET_PLACES).visible)
	assert_true(enemy_meta.text.contains("1"), "the enemy's count is back: %s" % enemy_meta.text)
	hud.free()


func test_the_minimap_shows_the_own_side_only_and_no_contact_ring_after_it() -> void:
	var minimap := BattleMinimap.new()
	minimap.setup_map(
		state.map.grid(), LandCover.from_grid(state.map.grid()), Rect2(-20, -20, 40, 40), 1.0, 0
	)
	minimap.set_units(state, -1, 0)
	assert_eq(minimap.unit_point(state.units_of(1)[0].id), Vector2(-1, -1))
	assert_true(minimap.unit_point(first.id) != Vector2(-1, -1))
	minimap.set_units(state, -1)
	assert_true(minimap.unit_point(state.units_of(1)[0].id) != Vector2(-1, -1))
	assert_eq(minimap.pulse_count(), 0)
	minimap.set_outline(PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN]))
	assert_true(minimap.has_outline())
	minimap.set_outline(PackedVector2Array())
	assert_false(minimap.has_outline())
	minimap.free()


func test_the_area_mesh_covers_the_area_and_knows_the_edge() -> void:
	var area: DeploymentArea = state.deployment_areas[0]
	assert_eq(roundi(area.edge_distance(first.position)), roundi(area.margin_m))
	assert_true(area.edge_distance(first.position + Vector2(-area.margin_m - 10.0, 0)) < 0.0)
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
	var used: Array = DeploymentModel.TITLES.values()
	used.append_array(["%d m from the edge", "%d m to %s, needs %d m", "River", "Water"])
	used.append_array([DeploymentScreen.PROMPT, "PLACE", "PUT BACK", "DEPLOY", "START BATTLE"])
	used.append_array(["BEFORE TURN %02d", "DEPLOYMENT", "DEPLOYING", "UNITS", "RESET PLACES"])
	for key: String in used:
		assert_true(keys.has(key), key)
