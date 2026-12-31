extends TestCase
## TASK-345a (GDD "Brigades"): bought detachments in a BattleSetup – the JSON mark, their expansion
## (one platoon, never scaled by the cap), the refusals of Scenario.from_setup and a whole battle
## of two 60-unit brigades.

const PL_RU: Array[StringName] = [&"poland", &"russia"]
## Metres between the detachments of the whole-battle test.
const SPACING_M := 300.0


## A vehicle-level setup of `companies` with cap 60 on the Suwalki map, positions in the
## deployment areas.
static func _setup(companies: Array) -> BattleSetup:
	var setup := BattleSetup.new()
	setup.seed = 7
	setup.map_id = Scenario.SUWALKI_MAP_ID
	setup.factions = PL_RU.duplicate()
	setup.vehicle_level = true
	setup.unit_cap = BrigadeRules.shipped().unit_limit
	for player in 2:
		setup.conditions.append(BattleSetup.Conditions.new())
	setup.companies.assign(companies)
	return setup


static func _place(setup: BattleSetup) -> void:
	var imported := ImportedMap.find(setup.map_id)
	var map := TacticalMap.from_grid(imported.to_grid(), null, imported.metres_per_world_unit())
	var columns := [Scenario.SUWALKI_BACK_COLUMN, imported.width - 1 - Scenario.SUWALKI_BACK_COLUMN]
	var areas: Array = []
	for column: int in columns:
		areas.append(Scenario.deployment_area(map, imported.width, imported.height, column))
	var taken: Array[Vector2] = []
	for company in setup.companies:
		company.position = Deployment.first_free(areas[company.player], taken, SPACING_M)
		taken.append(company.position)


static func _company(
	player: int, unit_type: StringName, strength: int, detachment := true
) -> BattleSetup.Company:
	var company := BattleSetup.Company.new()
	company.player = player
	company.unit_type = unit_type
	company.strength = strength
	company.detachment = detachment
	return company


static func _bought(player: int, counts: Dictionary) -> Array[BattleSetup.Company]:
	var brigade := Brigade.create(PL_RU[player])
	var next: Array[int] = [0, 0]
	for id: StringName in counts:
		var row := BrigadeRules.shipped().row_index(BrigadeRules.shipped().find(id).row)
		for i: int in counts[id]:
			brigade.rows[row][next[row]] = id
			next[row] += 1
	assert(brigade.validate(BrigadeRules.shipped(), 350) == "")
	return brigade.battle_companies(player, "b%d" % player)


## Unit counts by type and platoon count of setup company `index`.
static func _fielded(plan: CompanyExpansion.Plan, index: int) -> Array:
	var types := {}
	var platoons := {}
	for element in plan.elements:
		if element.company_index == index:
			types[element.unit_type] = types.get(element.unit_type, 0) + 1
			platoons[element.platoon] = true
	return [types, platoons.size()]


# --- JSON ------------------------------------------------------------------------------------


func test_json_has_the_mark_only_when_set() -> void:
	var plain := _company(0, &"t72b3", 5, false)
	assert_eq(
		JSON.stringify(plain.to_dict()),
		'{"player":0,"position":[0,0],"ref":"","strength":5,"unit_type":"t72b3"}'
	)
	var setup := _setup([_company(0, &"m1a2_sepv3", 3), _company(1, &"t72b3", 5, false)])
	var text := JSON.stringify(setup.to_dict())
	assert_eq(text.count("detachment"), 1)
	var back := BattleSetup.from_dict(JSON.parse_string(text) as Dictionary)
	assert_true(back.companies[0].detachment)
	assert_false(back.companies[1].detachment)
	assert_eq(JSON.stringify(back.to_dict()), text)


func test_from_dict_rejects_a_bad_mark() -> void:
	var d := _setup([_company(0, &"m1a2_sepv3", 3)]).to_dict()
	assert_true(BattleSetup.from_dict(d) != null)
	for wrong: Variant in [1, "true", null, {}]:
		d["companies"][0]["detachment"] = wrong
		assert_true(BattleSetup.from_dict(d) == null, str(wrong))
	d["companies"][0]["detachment"] = true
	d.erase("vehicle_level")
	assert_true(BattleSetup.from_dict(d) == null, "without vehicle_level")


# --- expansion -------------------------------------------------------------------------------


func test_a_detachment_is_one_platoon_without_command_vehicle() -> void:
	var poland := {&"rosomak": 1, &"m1a2_sepv3": 1, &"k9_thunder": 1, &"homar_k": 1}
	var russia := {&"btr_82a": 1, &"t72b3": 1, &"2s19_msta_s": 1, &"bm27_uragan": 1}
	var plan := CompanyExpansion.plan(_setup(_bought(0, poland) + _bought(1, russia)))
	assert_eq(plan.error, "")
	var expected: Array[Dictionary] = [
		{&"pl_mech_infantry": 3, &"rosomak": 3},
		{&"m1a2_sepv3": 4},
		{&"k9_thunder": 3},
		{&"homar_k": 3},
		{&"ru_motor_rifle": 3, &"btr_82a": 3},
		{&"t72b3": 3},
		{&"2s19_msta_s": 3},
		{&"bm27_uragan": 3},
	]
	for i in expected.size():
		assert_eq(_fielded(plan, i), [expected[i], 1])
	assert_eq(plan.elements[0].platoon, "b0/1/p1")


func test_below_strength_fields_fewer_units() -> void:
	# [unit type, strength, slots]: round_half_up(platoon x strength / max), at least 1.
	for row: Array in [
		[&"m1a2_sepv3", 3, 4],
		[&"m1a2_sepv3", 2, 3],
		[&"m1a2_sepv3", 1, 1],
		[&"k9_thunder", 3, 2],
		[&"k9_thunder", 2, 2],
		[&"k9_thunder", 1, 1],
	]:
		var plan := CompanyExpansion.plan(_setup([_company(0, row[0], row[1])]))
		assert_eq(_fielded(plan, 0), [{row[0]: row[2]}, 1], str(row))
	var plan := CompanyExpansion.plan(_setup([_company(0, &"pl_mech_infantry", 2)]))
	assert_eq(_fielded(plan, 0), [{&"pl_mech_infantry": 2, &"rosomak": 2}, 1])


func test_every_strength_comes_back_without_losses() -> void:
	var rules := BrigadeRules.shipped()
	var companies: Array[BattleSetup.Company] = []
	var fielded: Array[int] = []
	for bought in rules.detachments:
		for strength in range(1, bought.max_strength() + 1):
			var player := PL_RU.find(bought.faction)
			companies.append(_company(player, bought.unit_type, strength))
			var share := float(strength) / bought.max_strength()
			var pairs := bought.units() / bought.size  # an IFV fields its squad too
			fielded.append(maxi(1, floori(bought.size * share + 0.5)) * pairs)
	var setup := _setup(companies)
	_place(setup)
	var state := Scenario.from_setup(setup)
	assert_true(state != null)
	var plan := CompanyExpansion.plan(setup)
	var strengths := BattleResult.company_strengths(setup, state)
	for i in companies.size():
		var what := "%s at %d" % [companies[i].unit_type, companies[i].strength]
		assert_eq(strengths[i], companies[i].strength, what)
		var units := 0
		for count: int in (_fielded(plan, i)[0] as Dictionary).values():
			units += count
		assert_eq(units, fielded[i], what)


func test_the_cap_never_scales_a_detachment() -> void:
	# Russia's whole companies (30 tanks) are scaled to the cap, Poland's detachments are not, also
	# when one k is shared by both sides.
	var per_battle := ExpansionRules.shipped().duplicate() as ExpansionRules
	per_battle.k_mode = ExpansionRules.K_PER_BATTLE
	for rules: ExpansionRules in [ExpansionRules.shipped(), per_battle]:
		var companies := _bought(0, {&"rosomak": 2})
		for i in 3:
			companies.append(_company(1, &"t72b3", 8, false))
		var setup := _setup(companies)
		setup.unit_cap = 12
		var plan := CompanyExpansion.plan(setup, rules)
		assert_eq(plan.error, "")
		assert_eq(plan.k[0], 1.0)
		assert_eq(plan.k[1], 0.4)
		assert_eq(_fielded(plan, 0)[0], {&"pl_mech_infantry": 3, &"rosomak": 3})
		assert_eq(_fielded(plan, 2)[0], {&"t72b3": 4})


# --- refusals --------------------------------------------------------------------------------


## The plan error of `setup`; from_setup must refuse it.
func _refused(setup: BattleSetup) -> String:
	_place(setup)
	assert_true(Scenario.from_setup(setup) == null, "from_setup refuses")
	return CompanyExpansion.plan(setup).error


func test_from_setup_refuses_too_many_units_and_mixed_sides() -> void:
	var enemy := _company(1, &"t72b3", 8, false)
	var setup := _setup(_bought(0, {&"rosomak": 2}) + [enemy])
	setup.unit_cap = 12
	_place(setup)
	assert_true(Scenario.from_setup(setup) != null, "exactly at the cap")
	setup.unit_cap = 11
	assert_eq(_refused(setup), "too_many_units")
	setup = _setup(_bought(0, {&"rosomak": 1}) + [_company(0, &"m1a2_sepv3", 10, false), enemy])
	assert_eq(_refused(setup), "mixed_company_sizes")


func test_strength_above_a_detachments_share_is_refused() -> void:
	var setup := _setup([_company(0, &"m1a2_sepv3", 4), _company(1, &"t72b3", 2)])
	assert_eq(_refused(setup), "")
	assert_true(AutoResolve.resolve(setup) == null)
	setup.companies[0].strength = 3
	assert_true(Scenario.from_setup(setup) != null)
	setup.vehicle_level = false
	assert_true(Scenario.from_setup(setup) == null, "a detachment needs vehicle_level")


# --- whole battle ----------------------------------------------------------------------------


func test_two_sixty_unit_brigades_fight() -> void:
	var poland := {&"rosomak": 8, &"k9_thunder": 2, &"homar_k": 2}
	var russia := {&"btr_82a": 7, &"t72b3": 2, &"2s19_msta_s": 2, &"bm27_uragan": 2}
	var setup := _setup(_bought(0, poland) + _bought(1, russia))
	_place(setup)
	var state := Scenario.from_setup(setup)
	assert_true(state != null)
	if state == null:
		return
	assert_eq(state.units_of(0).size(), 60)
	assert_eq(state.units_of(1).size(), 60)
	var entry: Array = setup.companies.map(func(c: BattleSetup.Company) -> int: return c.strength)
	assert_eq(Array(BattleResult.company_strengths(setup, state)), entry, "no losses")
	# A replay starts from the JSON of the setup.
	var copy := BattleSetup.from_dict(
		JSON.parse_string(JSON.stringify(setup.to_dict())) as Dictionary
	)
	var again := Scenario.from_setup(copy)
	assert_eq(again.snapshot().hash(), state.snapshot().hash())
	var result := AutoResolve.resolve(setup)
	assert_true(result != null)
	assert_eq(result.companies.size(), setup.companies.size())
	assert_eq(AutoResolve.resolve(copy).to_dict(), result.to_dict())


## One AI turn of each side, played twice (a slow test: --full only).
func test_a_played_brigade_battle_is_deterministic() -> void:
	var setup := _setup(
		(
			_bought(0, {&"rosomak": 10})
			+ _bought(1, {&"btr_82a": 7, &"t72b3": 2, &"2s19_msta_s": 2, &"bm27_uragan": 2})
		)
	)
	_place(setup)
	var hashes: Array[int] = []
	for run in 2:
		var sim := GameSimulation.new(Scenario.from_setup(setup))
		assert_eq(sim.state.units.size(), 120)
		var stats := {}
		assert_true(MatchRunner.run(sim, 1, stats))
		assert_eq(stats["rejected"], 0)
		hashes.append(sim.state.snapshot().hash())
	assert_eq(hashes[0], hashes[1])
