class_name Scenario
extends RefCounted
## Battle setups built headless from a seed (shared by the game, replays and AI simulations).

const MAP_WIDTH := 12
const MAP_HEIGHT := 10
## Spawn slots per player, as offset [column, rows in fill order]: direct-fire units take the
## front slots, indirect-fire units (artillery) the back slots.
const FRONT_SLOTS := [[1, [3, 5, 7, 1, 9]], [MAP_WIDTH - 2, [2, 4, 6, 8, 0]]]
const BACK_SLOTS := [[0, [5, 3, 7]], [MAP_WIDTH - 1, [4, 2, 6]]]
## A river between the armies: its offset column for each row (north to south, consecutive
## tiles adjacent). Water is impassable, so the rows in RIVER_FORDS are plains crossings.
const RIVER_COLUMNS := [6, 5, 5, 5, 6, 6, 6, 5, 5, 5]
const RIVER_FORDS := [2, 7]
const OPERATION_NAME := "Iron Shore"
## Scenario names a MatchRecord can name (Scenario.build).
const NAMES: Array[String] = [
	"default_battle",
	"objective_battle",
	"command_points_battle",
	"fire_support_battle",
	"suwalki_battle",
]
## Headless-only scenarios (AI-vs-AI simulation, tools/simulate.sh), not offered in the menu.
const SIMULATION_NAMES: Array[String] = ["contact_battle"]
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
## Fire-support missions of both players in the fire support test battle (TASK-099b).
const FIRE_SUPPORT_BATTLE_MISSIONS := 2
## Command points per turn of both players in the command points test battle (TASK-091).
const COMMAND_POINTS_BATTLE_POINTS := 2
## Objectives of the objective test battle (TASK-088).
const OBJECTIVE_BATTLE_OBJECTIVES := preload("res://data/scenarios/objective_battle.tres")
## Real-terrain sample battle (TASK-087): the map imported from the Suwalki Lakeland around
## Szurpily (data/maps/suwalki.tres), deployment columns counted from the west / east map edge.
const SUWALKI_MAP_ID := &"suwalki"
const SUWALKI_OPERATION_NAME := "Szurpily Lakes"
const SUWALKI_FRONT_COLUMN := 9
const SUWALKI_BACK_COLUMN := 7


## Starting state of the scenario `scenario_name` (NAMES); null for an unknown name.
static func build(scenario_name: String, seed_value: int, factions: Array[StringName]) -> GameState:
	match scenario_name:
		"default_battle":
			return default_battle(seed_value, factions)
		"objective_battle":
			return objective_battle(seed_value, factions)
		"command_points_battle":
			return command_points_battle(seed_value, factions)
		"fire_support_battle":
			return fire_support_battle(seed_value, factions)
		"suwalki_battle":
			return suwalki_battle(seed_value, factions)
		"contact_battle":
			var setup := contact_battle_setup(seed_value, factions)
			return from_setup(setup) if setup != null else null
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
	setup.operation_name = CONTACT_OPERATION_NAME
	setup.factions = factions.duplicate()
	setup.attacker = 0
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


## Default 2-player battle on a generated 12x10 map with a river (RIVER_COLUMNS) between the
## armies: `from_setup(default_battle_setup(seed_value, factions))`.
static func default_battle(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> GameState:
	return from_setup(default_battle_setup(seed_value, factions))


## Objective test battle: the default battle with the objectives of
## data/scenarios/objective_battle.tres (two east-bank hexes behind the fords held by player 1,
## player 0 must take both, player 1 holds them at the turn limit of 8, eliminate for both).
static func objective_battle(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> GameState:
	return from_setup(objective_battle_setup(seed_value, factions))


## Fire support test battle (TASK-099b): the default battle where each player has
## FIRE_SUPPORT_BATTLE_MISSIONS fire-support missions, so the button can be tried without an
## operation (whose airfields the strikes keep destroying).
static func fire_support_battle(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> GameState:
	return from_setup(fire_support_battle_setup(seed_value, factions))


## fire_support_battle as a BattleSetup.
static func fire_support_battle_setup(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> BattleSetup:
	var setup := default_battle_setup(seed_value, factions)
	for side in setup.conditions:
		side.fire_support = FIRE_SUPPORT_BATTLE_MISSIONS
	return setup


## Command points test battle: the default battle where each player has
## COMMAND_POINTS_BATTLE_POINTS command points per turn (only that many companies can act).
static func command_points_battle(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> GameState:
	return from_setup(command_points_battle_setup(seed_value, factions))


## Real-terrain sample battle: `from_setup(suwalki_battle_setup(seed_value, factions))`.
static func suwalki_battle(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> GameState:
	return from_setup(suwalki_battle_setup(seed_value, factions))


## The default forces on the imported Suwalki map (SUWALKI_MAP_ID): player 0 deploys in the west,
## player 1 in the east, each company on a real plains or fields tile (`_deployment_tiles`);
## direct-fire units near the front column, indirect-fire units near the back column. Objectives =
## default_objectives(); the seed only seeds GameState.rng (the map is fixed). Units that find no
## tile are skipped with push_error.
static func suwalki_battle_setup(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> BattleSetup:
	var setup := BattleSetup.new()
	setup.seed = seed_value
	setup.map_id = SUWALKI_MAP_ID
	setup.operation_name = SUWALKI_OPERATION_NAME
	setup.factions = factions.duplicate()
	var map := ImportedMap.find(SUWALKI_MAP_ID)
	var grid := map.to_grid() if map != null else null
	if grid == null:
		push_error("Scenario: map '%s' is missing" % SUWALKI_MAP_ID)
		return setup
	var taken := {}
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
			var tiles := _deployment_tiles(grid, map.width, map.height, column, taken)
			if tiles.is_empty():
				push_error("Scenario: no tile for '%s' of player %d" % [definition.id, player])
				continue
			taken[tiles[0]] = true
			var company := BattleSetup.Company.new()
			company.player = player
			company.unit_type = definition.id
			company.coord = tiles[0]
			company.strength = definition.max_hp
			setup.companies.append(company)
	return setup


## Free plains or fields tiles (open ground: cost 1, no defense bonus) of an imported map
## nearest to (`column`, middle row), nearest first: by hex distance, then column distance, then
## row, then column – deterministic.
static func _deployment_tiles(
	grid: HexGrid, width: int, height: int, column: int, taken: Dictionary
) -> Array[Vector2i]:
	@warning_ignore("integer_division")
	var anchor := MapGenerator.offset_to_axial(column, height / 2)
	var keyed: Array = []
	for row in height:
		for col in width:
			var c := MapGenerator.offset_to_axial(col, row)
			var t := grid.get_terrain(c)
			if (t != Terrain.Type.PLAINS and t != Terrain.Type.FIELDS) or taken.has(c):
				continue
			keyed.append([Hex.distance(c, anchor), absi(col - column), row, col, c])
	keyed.sort()
	var result: Array[Vector2i] = []
	for entry: Array in keyed:
		result.append(entry[4])
	return result


## command_points_battle as a BattleSetup.
static func command_points_battle_setup(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> BattleSetup:
	var setup := default_battle_setup(seed_value, factions)
	for side in setup.conditions:
		side.command_points = COMMAND_POINTS_BATTLE_POINTS
	return setup


## objective_battle as a BattleSetup; its objectives are a fresh copy of the resource.
static func objective_battle_setup(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> BattleSetup:
	var setup := default_battle_setup(seed_value, factions)
	setup.objectives = BattleObjectives.from_dict(OBJECTIVE_BATTLE_OBJECTIVES.to_dict())
	return setup


## The default battle as a BattleSetup (ADR 0015); objectives = default_objectives().
## `factions` = faction id of player 0 and player 1 (FactionRegistry). Each player gets their
## faction's `default_force` in list order (unit ids follow it); factions don't change the map.
## Direct-fire units take FRONT_SLOTS, indirect-fire units BACK_SLOTS. A unit not in its owner's
## roster, or one beyond the free slots, is skipped with push_error (its slot stays used; since
## TASK-086 the tile of a roster-skipped unit is no longer forced to plains).
static func default_battle_setup(
	seed_value: int, factions: Array[StringName] = FactionRegistry.DEFAULT_IDS
) -> BattleSetup:
	var setup := BattleSetup.new()
	setup.seed = seed_value
	setup.map_id = BattleSetup.MAP_GENERATED_RIVER
	setup.operation_name = OPERATION_NAME
	setup.factions = factions.duplicate()
	for player in factions.size():
		setup.conditions.append(BattleSetup.Conditions.new())
		var faction := FactionRegistry.get_faction(factions[player])
		if faction == null:
			push_error("Scenario: player %d has an unknown faction" % player)
			continue
		var used := {true: 0, false: 0}  # front? -> slots taken
		for definition: UnitDefinition in faction.default_force:
			var front := not definition.is_indirect()
			var slots: Array = (FRONT_SLOTS if front else BACK_SLOTS)[player]
			var rows: Array = slots[1]
			if used[front] >= rows.size():
				push_error("Scenario: no free slot for '%s' of player %d" % [definition.id, player])
				continue
			var coord := MapGenerator.offset_to_axial(slots[0], rows[used[front]])
			used[front] += 1
			if not faction.has_unit(definition):
				push_error(
					(
						"Scenario: '%s' is not in player %d's roster – skipped"
						% [definition.id, player]
					)
				)
				continue
			var company := BattleSetup.Company.new()
			company.player = player
			company.unit_type = definition.id
			company.coord = coord
			company.strength = definition.max_hp
			setup.companies.append(company)
	return setup


## Starting GameState of `setup`: its map from `map_id`, `map_region` and `seed`, spawn tiles
## forced to plains (`_forces_spawn_terrain`),
## company i as unit id i + 1 with HP = its strength, `GameState.rng` seeded with `seed`.
## null (with push_error) for an unknown map id or a company that cannot be placed: unknown
## player or faction, unit type not in the roster, strength outside 1 … max_hp, a taken or
## missing tile, objectives that are inconsistent (BattleObjectives.problem) or have a hex off
## the map. Objective hexes that are water become plains; owners start at the data's initial
## owners (a unit spawning on one does not capture it); `starting_hp` is recorded after spawning.
## `conditions[i].command_points` becomes `GameState.command_points_per_turn[i]` (a negative value
## is an error → null; the first player starts with their points) and
## `conditions[i].position_bonus` `GameState.position_bonus_per_player[i]`; the other conditions
## are not read yet (TASK-099). `map_region` cuts a tactical layer (TASK-094b); spawn tiles of an
## imported map keep their terrain unless it is water or impassable.
static func from_setup(setup: BattleSetup) -> GameState:
	var grid := _build_map(setup.map_id, setup.seed, setup.map_region)
	if grid == null:
		push_error("Scenario: unknown map '%s'" % setup.map_id)
		return null
	var state := GameState.new(grid, setup.factions.size(), setup.seed)
	state.player_factions = setup.factions.duplicate()
	state.operation_name = setup.operation_name
	for company in setup.companies:
		var faction := state.faction_of(company.player)
		var definition := faction.find_unit(company.unit_type) if faction != null else null
		if definition == null:
			push_error(
				"Scenario: player %d cannot field '%s'" % [company.player, company.unit_type]
			)
			return null
		if company.strength < 1 or company.strength > definition.max_hp:
			push_error(
				"Scenario: strength %d of '%s' out of range" % [company.strength, company.unit_type]
			)
			return null
		if not grid.has_tile(company.coord) or state.unit_at(company.coord) != null:
			push_error("Scenario: tile %s is missing or taken" % company.coord)
			return null
		if _forces_spawn_terrain(setup, grid, company.coord):
			MapGenerator.force_terrain(grid, company.coord, Terrain.Type.PLAINS)
		state.add_unit(company.player, definition, company.coord).hp = company.strength
	var problem := setup.objectives.problem(state.player_count)
	if problem != "":
		push_error("Scenario: objectives – %s" % problem)
		return null
	for c in setup.objectives.hexes:
		if not grid.has_tile(c):
			push_error("Scenario: objective hex %s is off the map" % c)
			return null
		if grid.get_terrain(c) == Terrain.Type.WATER:
			MapGenerator.force_terrain(grid, c, Terrain.Type.PLAINS)
	state.set_objectives(setup.objectives)
	var points: Array[int] = []
	for side in setup.conditions:
		if side.command_points < 0:
			push_error("Scenario: negative command points")
			return null
		points.append(side.command_points)
	state.set_command_points_per_turn(points)
	for player in mini(setup.conditions.size(), state.player_count):
		state.position_bonus_per_player[player] = setup.conditions[player].position_bonus
		state.fire_support_left[player] = maxi(setup.conditions[player].fire_support, 0)
	state.record_starting_hp()
	return state


## Whether a spawn tile is turned into plains: always on the generated map except fields (open
## ground with the plains rules, TASK-108); on an imported map or a tactical-layer cut only a
## water or impassable tile (the real terrain under a company stays, TASK-094b).
static func _forces_spawn_terrain(setup: BattleSetup, grid: HexGrid, c: Vector2i) -> bool:
	var t := grid.get_terrain(c)
	if t == Terrain.Type.FIELDS:
		return false
	if setup.map_id == BattleSetup.MAP_GENERATED_RIVER:
		return true
	return t == Terrain.Type.WATER or Terrain.move_cost(t) == Terrain.IMPASSABLE


## Map of a BattleSetup: the generated river map, the cut `region` of a theatre's tactical layer
## data/maps/<map_id>/layer.tres (TacticalLayer, TASK-094b; an empty region is an error), or an
## imported map data/maps/<map_id>.tres (ImportedMap); null for an unknown id or a bad region.
static func _build_map(map_id: StringName, seed_value: int, region := Rect2i()) -> HexGrid:
	if map_id == BattleSetup.MAP_GENERATED_RIVER:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var grid := MapGenerator.generate(MAP_WIDTH, MAP_HEIGHT, rng)
		_add_river(grid)
		return grid
	var layer := TacticalLayer.find(map_id)
	if layer != null:
		var cut := layer.region_grid(region)
		if cut != null:
			cut.set_water_source(
				func() -> WaterGeometry: return RegionWater.cut(layer, region, WATER_MARGIN_M)
			)
		return cut
	var imported := ImportedMap.find(map_id)
	return imported.to_grid() if imported != null else null


static func _add_river(grid: HexGrid) -> void:
	for row in RIVER_COLUMNS.size():
		var coord := MapGenerator.offset_to_axial(RIVER_COLUMNS[row], row)
		var t := Terrain.Type.PLAINS if row in RIVER_FORDS else Terrain.Type.WATER
		MapGenerator.force_terrain(grid, coord, t)
