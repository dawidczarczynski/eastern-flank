class_name Skirmish
extends RefCounted
## A single battle with the player's own brigade (TASK-345d, GDD "Skirmish"): turns the choices
## into a BattleSetup on a cut of the theatre's tactical layer, played by Scenario.from_setup.
## Pure: reads data, draws from no RNG (the seed only seeds the battle's GameState.rng). The
## AI's "Any" enemy is drawn by BrigadeDraw before `build`.


## The battle of `side` (faction id, with brigade `own`) against the other side's brigade
## `enemy` at `place_id` with `mission_id`; `limit` is the point budget of both. The player is
## player SkirmishMission.player_index(). Company refs are "skirmish_<player>/<n>". Null with
## push_error for an unknown side, place or mission, a brigade of the wrong faction or one that
## may not fight at `limit` (Brigade.validate says why), or a map or deployment that fails.
static func build(
	side: StringName,
	place_id: StringName,
	mission_id: StringName,
	limit: int,
	own: Brigade,
	enemy: Brigade,
	seed_value: int,
	settings: SkirmishSettings = null
) -> BattleSetup:
	if settings == null:
		settings = SkirmishSettings.shipped()
	var rules := BrigadeRules.shipped()
	var place := settings.place(place_id)
	var mission := settings.mission(mission_id)
	var enemy_side := settings.enemy_of(side)
	if place == null or mission == null or enemy_side == &"":
		push_error(
			"Skirmish: unknown side, place or mission %s / %s / %s" % [side, place_id, mission_id]
		)
		return null
	for entry: Array in [[own, side], [enemy, enemy_side]]:
		var brigade := entry[0] as Brigade
		if brigade == null or brigade.faction != entry[1] or brigade.validate(rules, limit) != "":
			push_error("Skirmish: a brigade of '%s' cannot fight at %d points" % [entry[1], limit])
			return null

	var player := mission.player_index()
	var setup := BattleSetup.new()
	setup.seed = seed_value
	setup.mood = BattleMood.pick(BattleMood.NAMES, seed_value, 0)
	setup.operation_name = place.name_key
	setup.vehicle_level = true
	setup.unit_cap = rules.unit_limit
	setup.attacker = mission.attacking_player()
	var brigades: Array[Brigade] = [own, enemy]
	setup.factions = [side, enemy_side]
	if player == 1:
		brigades.reverse()
		setup.factions.reverse()
	for i in 2:
		setup.conditions.append(BattleSetup.Conditions.new())
		var task := BattleSetup.Mission.new()
		task.task = mission.task_of(i)
		task.intent_key = mission.text_key
		setup.missions.append(task)
		setup.companies.append_array(brigades[i].battle_companies(i, "skirmish_%d" % i, rules))
	return _place(setup, mission, place, settings)


## A new seed for "Fight again", derived from the previous one.
static func next_seed(seed_value: int) -> int:
	return hash("skirmish_again:%d" % seed_value)


## Cuts the map of `place`, sets the goals and victory conditions and deploys every company.
static func _place(
	setup: BattleSetup, mission: SkirmishMission, place: SkirmishPlace, settings: SkirmishSettings
) -> BattleSetup:
	var contact := ContactSettings.shipped()
	var theatre := ImportedMap.find(settings.theatre)
	var layer := TacticalLayer.find(contact.layer_for(settings.theatre))
	if theatre == null or layer == null:
		push_error("Skirmish: no theatre map or tactical layer for '%s'" % settings.theatre)
		return null
	var cut := Vector2i(contact.width, contact.height)
	var centre := ContactMap.centre_tile(place.west_hex, place.east_hex, theatre, layer)
	var region := ContactMap.region_around(centre, Vector2i(layer.width, layer.height), cut)
	var grid := layer.region_grid(region) if region.size != Vector2i.ZERO else null
	if grid == null:
		push_error("Skirmish: place '%s' cannot be cut" % place.id)
		return null
	var map := TacticalMap.from_grid(grid, null, layer.metres_per_world_unit())
	var goals := goal_points(map, cut, settings)
	if goals.size() != 2:
		push_error("Skirmish: no ground for two goals at '%s'" % place.id)
		return null
	setup.map_id = layer.id
	setup.map_region = region
	setup.objectives = _objectives(mission, goals, contact)

	var placed: Array = []
	placed.resize(setup.companies.size())
	var taken: Array[Vector2] = []
	var done := true
	for player in 2:
		# Towards the other side: the west side looks east.
		var west := setup.factions[player] == settings.sides[0]
		var direction := ContactMap.attack_direction(
			place.west_hex if west else place.east_hex, place.east_hex if west else place.west_hex
		)
		if mission.layout == SkirmishMission.Layout.AROUND_GOALS and player != setup.attacker:
			done = ContactMap.deploy_around(
				map,
				cut,
				setup.companies,
				player,
				goals,
				contact.deploy_spacing_m,
				contact.defender_radius_m,
				taken,
				placed
			)
		else:
			done = ContactMap.deploy_third(
				map,
				cut,
				direction,
				setup.companies,
				player,
				goals,
				contact.deploy_spacing_m,
				taken,
				placed
			)
		if not done:
			push_error("Skirmish: no room to deploy every company at '%s'" % place.id)
			return null
	for i in setup.companies.size():
		setup.companies[i].position = placed[i]
	return setup


## The two goals, north then south of the cut's centre: the passable tile centre nearest the
## point `goal_offset_m` away (ties: row, then column), at least `min_goal_gap_m` from the other.
## Fewer than two when the cut has no such ground.
static func goal_points(
	map: TacticalMap, cut: Vector2i, settings: SkirmishSettings
) -> Array[Vector2]:
	@warning_ignore("integer_division")
	var centre := map.hex_centre(MapTiles.offset_to_axial(cut.x / 2, cut.y / 2))
	var result: Array[Vector2] = []
	for sign: float in [-1.0, 1.0]:  # north is -y
		var target := centre + Vector2(0.0, sign * settings.goal_offset_m)
		var best: Variant = null
		var best_m := INF
		for r in cut.y:
			for c in cut.x:
				var at := TacticalSpace.snap(map.hex_centre(MapTiles.offset_to_axial(c, r)))
				var d := at.distance_to(target)
				if d >= best_m or not map.passable_at(at):
					continue
				if not result.is_empty() and at.distance_to(result[0]) < settings.min_goal_gap_m:
					continue
				best = at
				best_m = d
		if best != null:
			result.append(best)
	return result


static func _objectives(
	mission: SkirmishMission, goals: Array[Vector2], contact: ContactSettings
) -> BattleObjectives:
	var result := BattleObjectives.new()
	result.turn_limit = contact.turn_limit
	result.radius_m = contact.objective_radius_m
	result.points = goals.duplicate()
	var defender := 1 - mission.attacking_player()
	var owner := defender if mission.goals == SkirmishMission.Goals.DEFENDERS else -1
	result.initial_owners = [owner, owner]
	if mission.victory == SkirmishMission.Victory.TAKE_OR_HOLD:
		result.conditions = [
			VictoryCondition.make(
				VictoryCondition.Kind.TAKE_HEXES, mission.attacking_player(), goals
			),
			VictoryCondition.make(VictoryCondition.Kind.HOLD_HEXES, defender, goals),
		]
	else:
		result.conditions = [VictoryCondition.make(VictoryCondition.Kind.HOLD_MOST, -1, goals)]
	result.conditions.append(VictoryCondition.make(VictoryCondition.Kind.ELIMINATE, -1))
	return result
