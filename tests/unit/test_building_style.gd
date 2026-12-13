extends TestCase
## BuildingStyle.pick (TASK-196a): the rules, the spread, the OSM overrides, the era bias.

const HOUSES := 1000
const GOLDEN_DIGEST := 3533707025


func _data() -> BuildingStyleData:
	return BuildingStyleData.shipped()


func test_data_is_well_formed() -> void:
	assert_eq(_data().problem(), "")


func test_every_type_of_the_task_exists() -> void:
	for name in ["house", "farm", "barn", "apartments", "industrial", "silo", "shed"]:
		assert_true(name in _data().type_names, name)


func test_pick_is_deterministic() -> void:
	var tags := {"type": "house", "cell": 77}
	for id in [1, 99, 123456789012]:
		assert_eq(BuildingStyle.pick(tags, id), BuildingStyle.pick(tags, id))


## Golden values recorded in another process: the pick is integer hashing and table lookups only.
func test_pick_matches_values_recorded_in_another_process() -> void:
	var digest := 0
	for id in 50:
		var p := BuildingStyle.pick({"type": "house", "cell": 5}, id * 7919)
		digest = hash(
			[digest, p["wall_kind"], p["wall_layer"], p["roof_kind"], p["roof_layer"], p["era"]]
		)
	assert_eq(digest, GOLDEN_DIGEST)


func _share(kind_key: String, year: int, names: PackedStringArray) -> Dictionary:
	var counts := {}
	for n in names:
		counts[n] = 0
	for id in HOUSES:
		var p := BuildingStyle.pick({"type": "house", "start_year": year}, id * 2654435 + 17)
		counts[p[kind_key]] += 1
	return counts


func test_spread_follows_the_weights_per_era() -> void:
	var data := _data()
	var house := data.type_names.find("house")
	for era in 3:
		var year: int = [1930, 1975, 2010][era]
		var walls := _share("wall_kind", year, data.wall_kinds)
		var w := data.era_weights(data.type_wall_weights, house, era, data.wall_kinds.size())
		for k in data.wall_kinds.size():
			var share: float = walls[data.wall_kinds[k]] / float(HOUSES)
			assert_true(
				share - w[k] <= 0.05,
				"wall %s era %d: %f vs %f" % [data.wall_kinds[k], era, share, w[k]]
			)
		var roofs := _share("roof_kind", year, data.roof_kinds)
		var r := data.era_weights(data.type_roof_weights, house, era, data.roof_kinds.size())
		for k in data.roof_kinds.size():
			var share: float = roofs[data.roof_kinds[k]] / float(HOUSES)
			assert_true(
				share - r[k] <= 0.05,
				"roof %s era %d: %f vs %f" % [data.roof_kinds[k], era, share, r[k]]
			)


func test_every_pool_entry_of_a_house_is_picked() -> void:
	var data := _data()
	var walls := {}
	var roofs := {}
	for id in HOUSES:
		var cell := id % 40
		var p := BuildingStyle.pick({"type": "house", "cell": cell}, id * 2654435 + 17)
		walls[p["wall_kind"]] = true
		roofs[p["roof_kind"]] = true
	for kind in data.wall_kinds:
		assert_true(walls.has(kind), "wall " + kind)
	for kind in data.roof_kinds:
		assert_true(roofs.has(kind), "roof " + kind)


func test_material_tag_overrides_the_hash() -> void:
	for id in 200:
		var p := BuildingStyle.pick({"type": "house", "material": "brick"}, id * 31 + 5)
		assert_eq(p["wall_kind"], "brick")
	assert_eq(BuildingStyle.pick({"material": "timber_framing"}, 3)["wall_kind"], "wood")
	assert_eq(
		BuildingStyle.pick({"material": "reinforced_concrete"}, 3)["wall_kind"], "concrete_panel"
	)
	assert_eq(BuildingStyle.pick({"roof_material": "asbestos"}, 3)["roof_kind"], "asbestos_cement")
	assert_eq(BuildingStyle.pick({"roof_material": "zinc"}, 3)["roof_kind"], "sheet_metal")


func test_roof_colour_picks_the_nearest_entry() -> void:
	var red := BuildingStyle.pick({"roof_colour": 0xA03A20}, 12)
	assert_eq(red["roof_kind"], "clay_tile")
	var dark := BuildingStyle.pick({"roof_colour": 0x2A2A2A}, 12)
	assert_eq(dark["roof_kind"], "bitumen")
	var green := BuildingStyle.pick({"roof_colour": 0x405C4D}, 12)
	assert_eq(green["roof_kind"], "sheet_metal")
	assert_true(Color.hex(0xA03A20FF).is_equal_approx(red["roof_colour"]))


func test_start_year_selects_the_era_and_beats_the_hash() -> void:
	for id in 100:
		assert_eq(BuildingStyle.pick({"start_year": 1950, "cell": id}, id)["era"], 0)
		assert_eq(BuildingStyle.pick({"start_year": 1975, "cell": id}, id)["era"], 1)
		assert_eq(BuildingStyle.pick({"start_year": 2010, "cell": id}, id)["era"], 2)


func test_a_settlement_cell_shares_one_dominant_era() -> void:
	for cell in [3, 11, 4096, 777777]:
		var counts := [0, 0, 0]
		for id in 200:
			counts[BuildingStyle.pick({"type": "house", "cell": cell}, id * 7919 + 1)["era"]] += 1
		assert_true(
			maxi(counts[0], maxi(counts[1], counts[2])) >= 120, "cell %d: %s" % [cell, counts]
		)


func test_all_eras_occur_across_cells() -> void:
	var eras := {}
	for id in HOUSES:
		var cell := BuildingStyle.cell_of(Vector2((id % 50) * 500.0, (id / 50) * 500.0))
		eras[BuildingStyle.pick({"type": "house", "cell": cell}, id * 131 + 9)["era"]] = true
	assert_eq(eras.size(), 3)


func test_cell_of_is_stable_and_per_500_m() -> void:
	assert_eq(BuildingStyle.cell_of(Vector2(10, 10)), BuildingStyle.cell_of(Vector2(499, 499)))
	assert_true(BuildingStyle.cell_of(Vector2(10, 10)) != BuildingStyle.cell_of(Vector2(510, 10)))


func test_types_resolve_from_osm_type_then_class() -> void:
	var data := _data()
	assert_eq(data.type_names[BuildingStyle.type_of({"type": "barn"}, data)], "barn")
	assert_eq(data.type_names[BuildingStyle.type_of({"class": "apartments"}, data)], "apartments")
	assert_eq(data.type_names[BuildingStyle.type_of({}, data)], "house")
	assert_eq(data.type_names[BuildingStyle.type_of({"type": "silo"}, data)], "silo")


func test_params_carry_the_metre_scale_of_the_layer() -> void:
	var data := _data()
	for id in 50:
		var p := BuildingStyle.pick({"type": "house"}, id)
		assert_eq(p["wall_repeat_m"], data.layer_repeat_m[p["wall_layer"]])
		assert_eq(p["roof_repeat_m"], data.layer_repeat_m[p["roof_layer"]])
	# Brick courses at a real scale: 16 courses per brick repeat, 24 per old brick repeat (the
	# textures' own counts), 6.5-8 cm each (a 6.5 cm brick and its joint).
	for entry: Array in [["brick", 16.0], ["brick_old", 24.0]]:
		var course: float = data.layer_repeat_m[data.layer_names.find(entry[0])] / entry[1]
		assert_true(course >= 0.065 and course <= 0.08, "%s course %.3f m" % [entry[0], course])
	# One clay-tile repeat holds 8 tiles of 0.4 m along the slope.
	assert_true(is_equal_approx(data.layer_repeat_m[data.layer_names.find("clay_tile")] / 8.0, 0.4))


func test_a_flat_roof_gets_a_flat_roof_kind() -> void:
	var data := _data()
	for id in 300:
		var p := BuildingStyle.pick({"type": "apartments", "flat_roof": true}, id * 17 + 3)
		assert_true(p["roof_kind"] in data.flat_roof_kinds, p["roof_kind"])


## Anti-tiling (TASK-196b playtest 1): every layer has a pattern lattice; the patterned layers
## shift by whole cells, the brick ones with a running bond.
func test_every_layer_has_its_pattern_lattice() -> void:
	var data := _data()
	assert_eq(data.layer_lattice.size(), data.layer_names.size())
	for cells in data.layer_lattice:
		assert_true(cells.x >= 0.0 and cells.y >= 0.0 and cells.z >= 0.0 and cells.z < 1.0)
	assert_eq(data.layer_lattice[data.layer_names.find("plaster")], Vector3.ZERO)
	var brick := data.layer_lattice[data.layer_names.find("brick")]
	assert_true(brick.x > 0.0 and brick.y > 0.0 and brick.z == 0.5)
