class_name Scenario
extends RefCounted
## Battle setups built headless (shared by the game, replays and AI simulations).

## Scenario names the battle scene and a MatchRecord can name (Scenario.build), for tools and
## tests (the menu has Skirmish instead). Every battle is on a map from real geography.
const NAMES: Array[String] = ["suwalki_battle"]
## Headless-only scenarios (AI-vs-AI simulation, tools/simulate.sh), not offered in the menu.
const SIMULATION_NAMES: Array[String] = ["contact_battle"]
## Time of day and weather of each scenario (BattleMood names, TASK-324).
const MOODS := {"suwalki_battle": &"rain", "contact_battle": &"dusk"}
## The default contact battle (TASK-170b): each faction's battalion (CONTACT_FORMATIONS) meets
## the other on the real theatre terrain: the defender (player 1) at the town of Suwalki, the
## attacker (player 0) on the operational hex west of it; deployed and given objectives by
## ContactMap like an operation's contact.
const CONTACT_THEATRE := &"suwalki_theatre"
## Water of a theatre cut is gathered this far around it (RegionWater.cut, TASK-223d), metres.
const WATER_MARGIN_M := 500.0
const CONTACT_ATTACKER_HEX := Vector2i(16, 34)
const CONTACT_DEFENDER_HEX := Vector2i(17, 34)
const CONTACT_OPERATION_NAME := "Suwalki Contact"
const CONTACT_FORMATIONS := {
	&"poland": preload("res://data/formations/pl_mech_battalion.tres"),
	&"russia": preload("res://data/formations/ru_motor_rifle_battalion.tres"),
}
## Real-terrain sample battle (TASK-087): the map imported from the Suwalki Lakeland around
## Szurpily (data/maps/suwalki.tres), deployment columns counted from the west / east map edge.
const SUWALKI_MAP_ID := &"suwalki"
const SUWALKI_OPERATION_NAME := "Szurpily Lakes"
const SUWALKI_FRONT_COLUMN := 9
const SUWALKI_BACK_COLUMN := 7


## Starting state of the scenario `scenario_name` (NAMES); null for an unknown name.
static func build(scenario_name: String, seed_value: int, factions: Array[StringName]) -> GameState:
	var setup := setup_of(scenario_name, seed_value, factions)
	return from_setup(setup) if setup != null else null


## The BattleSetup `build` starts from; null for an unknown name.
static func setup_of(
	scenario_name: String, seed_value: int, factions: Array[StringName]
) -> BattleSetup:
	match scenario_name:
		"suwalki_battle":
			return suwalki_battle_setup(seed_value, factions)
		"contact_battle":
			return contact_battle_setup(seed_value, factions)
	return null


## The default contact battle (SIMULATION_NAMES, TASK-170b) as a prepared BattleSetup: player 0
## attacks with its faction's battalion (CONTACT_FORMATIONS), player 1 defends; every company at
## full strength, ref "<formation id>/<n>". Null (push_error) for a faction without a battalion.
static func contact_battle_setup(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> BattleSetup:
	var setup := BattleSetup.new()
	setup.seed = seed_value
	setup.map_id = CONTACT_THEATRE
	setup.mood = MOODS["contact_battle"]
	setup.operation_name = CONTACT_OPERATION_NAME
	setup.factions = factions.duplicate()
	setup.attacker = 0
	if setup.vehicle_level:
		setup.unit_cap = ExpansionRules.shipped().contact_unit_cap
	for player in factions.size():
		setup.conditions.append(BattleSetup.Conditions.new())
		var formation: FormationDefinition = CONTACT_FORMATIONS.get(factions[player])
		if formation == null:
			push_error("Scenario: no contact battalion for faction '%s'" % factions[player])
			return null
		for i in formation.companies.size():
			var company := BattleSetup.Company.new()
			company.player = player
			company.unit_type = formation.companies[i].id
			company.strength = formation.companies[i].max_hp
			company.ref = "%s/%d" % [formation.id, i + 1]
			setup.companies.append(company)
	return ContactMap.build(setup, CONTACT_ATTACKER_HEX, CONTACT_DEFENDER_HEX)


## Real-terrain sample battle: `from_setup(suwalki_battle_setup(seed_value, factions))`.
static func suwalki_battle(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> GameState:
	return from_setup(suwalki_battle_setup(seed_value, factions))


## The default forces on the imported Suwalki map (SUWALKI_MAP_ID): player 0 deploys in the west,
## player 1 in the east, each company on a real plains or fields tile (`deployment_area`);
## direct-fire units near the front column, indirect-fire units near the back column. Objectives =
## default_objectives(); the seed only seeds GameState.rng (the map is fixed). Units that find no
## place are skipped with push_error.
static func suwalki_battle_setup(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> BattleSetup:
	var setup := BattleSetup.new()
	setup.seed = seed_value
	setup.map_id = SUWALKI_MAP_ID
	setup.mood = MOODS["suwalki_battle"]
	setup.operation_name = SUWALKI_OPERATION_NAME
	setup.factions = factions.duplicate()
	var map := ImportedMap.find(SUWALKI_MAP_ID)
	var grid := map.to_grid() if map != null else null
	if grid == null:
		push_error("Scenario: map '%s' is missing" % SUWALKI_MAP_ID)
		return setup
	var tactical := TacticalMap.from_grid(grid, null, map.metres_per_world_unit())
	var taken: Array[Vector2] = []
	for player in factions.size():
		setup.conditions.append(BattleSetup.Conditions.new())
		var faction := FactionRegistry.get_faction(factions[player])
		if faction == null:
			push_error("Scenario: player %d has an unknown faction" % player)
			continue
		for definition: UnitDefinition in faction.default_force:
			var column := SUWALKI_BACK_COLUMN if definition.is_indirect() else SUWALKI_FRONT_COLUMN
			if player == 1:
				column = map.width - 1 - column
			var area := deployment_area(tactical, map.width, map.height, column)
			var place: Variant = Deployment.first_free(
				area, taken, float(MovementRules.shipped().deployment_spacing_m)
			)
			if place == null:
				push_error("Scenario: no place for '%s' of player %d" % [definition.id, player])
				continue
			taken.append(place)
			var company := BattleSetup.Company.new()
			company.player = player
			company.unit_type = definition.id
			company.position = place
			company.strength = definition.max_hp
			setup.companies.append(company)
	return setup


## The deployment area around offset `column` of an imported map as candidate positions: the centres
## of its plains or fields tiles (open ground: cost 1, no defense bonus), nearest to (`column`,
## middle row) first: by hex distance, then column distance, then row, then column –
## deterministic. The caller keeps the spacing (Deployment.first_free).
static func deployment_area(
	map: TacticalMap, width: int, height: int, column: int
) -> Array[Vector2]:
	var grid := map.grid()
	@warning_ignore("integer_division")
	var anchor := MapTiles.offset_to_axial(column, height / 2)
	var keyed: Array = []
	for row in height:
		for col in width:
			var c := MapTiles.offset_to_axial(col, row)
			var t := grid.get_terrain(c)
			if t != Terrain.Type.PLAINS and t != Terrain.Type.FIELDS:
				continue
			keyed.append([Hex.distance(c, anchor), absi(col - column), row, col, c])
	keyed.sort()
	var result: Array[Vector2] = []
	for entry: Array in keyed:
		result.append(TacticalSpace.snap(map.hex_centre(entry[4])))
	return result


## Starting GameState of `setup`: its map from `map_id` and `map_region`, spawn tiles on water or
## impassable ground forced to plains (`_forces_spawn_terrain`),
## company i as unit id i + 1 with HP = its strength, `GameState.rng` seeded with `seed`.
## null (with push_error) for an unknown map id or a company that cannot be placed: unknown
## player or faction, unit type not in the roster, strength outside 1 … the most it can have
## (CompanyExpansion.max_strength), a detachment without `vehicle_level`, a position
## off the map or too close to another unit, objectives that are inconsistent
## (BattleObjectives.problem) or off the map. Objective tiles that are water become plains; owners
## start at the data's initial owners (a unit spawning on one does not capture it); `starting_hp`
## is recorded after spawning. `conditions[i].command_points` becomes
## `GameState.command_points_per_turn[i]` (a negative value is an error → null; the first player
## starts with their points) and `conditions[i].position_bonus`
## `GameState.position_bonus_per_player[i]`; the other conditions are not read yet (TASK-099).
## `map_region` cuts a tactical layer (TASK-094b). With `setup.vehicle_level` (TASK-281) every
## company instead expands into its vehicles and squads at full HP (`_spawn_expanded`); null when
## the expansion fails (also a side of detachments above the unit cap or mixed with whole
## companies) or the map has no room.
static func from_setup(setup: BattleSetup) -> GameState:
	var map := _build_map(setup.map_id, setup.map_region)
	if map == null:
		push_error("Scenario: unknown map '%s'" % setup.map_id)
		return null
	var grid := map.grid()
	var state := GameState.new(map, setup.factions.size(), setup.seed)
	state.player_factions = setup.factions.duplicate()
	state.operation_name = setup.operation_name
	var anchors: Array[Vector2] = []
	for company in setup.companies:
		var faction := state.faction_of(company.player)
		var definition := faction.find_unit(company.unit_type) if faction != null else null
		if definition == null:
			push_error(
				"Scenario: player %d cannot field '%s'" % [company.player, company.unit_type]
			)
			return null
		if company.detachment and not setup.vehicle_level:
			push_error("Scenario: a detachment needs a vehicle-level battle")
			return null
		if (
			company.strength < 1
			or company.strength > CompanyExpansion.max_strength(company, definition)
		):
			push_error(
				"Scenario: strength %d of '%s' out of range" % [company.strength, company.unit_type]
			)
			return null
		var place := company.position
		if not map.in_bounds(place) or not Deployment.is_free(place, anchors, 1.0):
			push_error("Scenario: position %s is off the map or taken" % place)
			return null
		anchors.append(place)
		if _forces_spawn_terrain(grid, map.hex_at(place)):
			MapTiles.force_terrain(grid, map.hex_at(place), Terrain.Type.PLAINS)
		if not setup.vehicle_level:
			var unit := state.add_unit(company.player, definition, place)
			unit.hp = company.strength
			for other in state.living_units():
				if other.id == unit.id:
					continue
				if not Deployment.is_free(
					place, [other.position], float(state.min_distance(unit, other))
				):
					push_error("Scenario: units %d and %d stand too close" % [other.id, unit.id])
					return null
	if setup.vehicle_level and not _spawn_expanded(setup, state):
		return null
	var problem := setup.objectives.problem(state.player_count)
	if problem != "":
		push_error("Scenario: objectives – %s" % problem)
		return null
	for p in setup.objectives.points:
		var c := map.hex_at(p)
		if not grid.has_tile(c):
			push_error("Scenario: objective %s is off the map" % p)
			return null
		if grid.get_terrain(c) == Terrain.Type.WATER:
			MapTiles.force_terrain(grid, c, Terrain.Type.PLAINS)
	state.set_objectives(setup.objectives)
	var points: Array[int] = []
	for side in setup.conditions:
		if side.command_points < 0:
			push_error("Scenario: negative command points")
			return null
		points.append(side.command_points)
	if setup.vehicle_level:
		points = PlatoonPoints.scaled_for_state(state, setup, points)
		state.per_order_points = true
		state.vehicle_level = true
		# Unit._init gave every unit its definition's move; a damaged IFV starts with one less.
		for unit: Unit in state.units.values():
			unit.move_budget_left = MovementRules.shipped().budget_of(
				VehicleCombat.move_points(state, unit)
			)
	state.set_command_points_per_turn(points)
	for player in mini(setup.conditions.size(), state.player_count):
		state.position_bonus_per_player[player] = setup.conditions[player].position_bonus
		state.fire_support_left[player] = maxi(setup.conditions[player].fire_support, 0)
		state.fire_support_type[player] = setup.conditions[player].fire_support_type
	state.record_starting_hp()
	_face_enemies(state)
	return state


## Turns every unit towards the middle of the enemy units.
static func _face_enemies(state: GameState) -> void:
	for unit in state.living_units():
		var sum := Vector2.ZERO
		var count := 0
		for other in state.living_units():
			if other.owner_id != unit.owner_id:
				sum += other.position
				count += 1
		if count > 0:
			unit.facing = TacticalSpace.facing_of(unit.position, sum / count)


## Spawns the vehicle-level units of `setup` (CompanyExpansion: plan, fieldable parts; the platoons
## in formation around each company's position, PlatoonFormation) in plan order; false (push_error)
## on a plan error or when a side's zone has no room for a unit (`no_deploy_slot`).
static func _spawn_expanded(setup: BattleSetup, state: GameState) -> bool:
	var plan := CompanyExpansion.plan(setup)
	if plan.error != "":
		push_error("Scenario: expansion – %s" % plan.error)
		return false
	var elements := CompanyExpansion.fieldable(plan.elements)
	var places := PlatoonFormation.deploy(state.map, setup, elements)
	if places.error != "":
		push_error(
			(
				"Scenario: %s – placed %d of %d units"
				% [places.error, places.positions.size(), elements.size()]
			)
		)
		return false
	for i in elements.size():
		var element := elements[i]
		var unit := state.add_unit(element.player, element.definition, places.positions[i])
		unit.hp = element.definition.element_hp
		unit.company_index = element.company_index
		unit.company_key = element.company_key
		unit.platoon = element.platoon
	return true


## Whether a spawn tile is turned into plains: only a water or impassable tile (the real terrain
## under a company stays, TASK-094b).
static func _forces_spawn_terrain(grid: HexGrid, c: Vector2i) -> bool:
	var t := grid.get_terrain(c)
	return t == Terrain.Type.WATER or Terrain.move_cost(t) == Terrain.IMPASSABLE


## Map of a BattleSetup: the cut `region` of a theatre's tactical layer
## data/maps/<map_id>/layer.tres (TacticalLayer, TASK-094b; an empty region is an error), or an
## imported map data/maps/<map_id>.tres (ImportedMap); null for an unknown id or a bad region. The
## land cover (line of sight, TacticalMap.obstacle_m_at) is the raster of the same map.
static func _build_map(map_id: StringName, region := Rect2i()) -> TacticalMap:
	var layer := TacticalLayer.find(map_id)
	if layer != null:
		var cut := layer.region_grid(region)
		if cut != null:
			cut.set_water_source(
				func() -> WaterGeometry: return RegionWater.cut(layer, region, WATER_MARGIN_M)
			)
			cut.set_roads_source(
				func() -> RoadGeometry: return RegionRoads.cut(layer, region, WATER_MARGIN_M)
			)
			cut.set_rails_source(func() -> RailGeometry: return RegionRails.cut(layer, region))
			cut.set_buildings_source(
				func() -> BuildingGeometry:
					return RegionBuildings.cut(layer, region, WATER_MARGIN_M),
				func() -> Callable: return RegionBuildings.opened(layer, region, WATER_MARGIN_M)
			)
			cut.set_ring_source(
				func() -> MapRing:
					var margin := WaterTerrainSettings.shipped().ring_margin_units
					return MapRing.for_cut(layer, region, margin)
			)
		if cut == null:
			return null
		return TacticalMap.from_grid(
			cut, layer.region_land_cover(region), layer.metres_per_world_unit()
		)
	var imported := ImportedMap.find(map_id)
	return TacticalMap.from_imported(imported) if imported != null else null
