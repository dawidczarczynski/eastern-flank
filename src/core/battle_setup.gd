class_name BattleSetup
extends RefCounted
## Everything a tactical battle starts from – the only channel from the operational layer into a
## battle (ADR 0015). A scenario battle is a BattleSetup too (`Scenario.suwalki_battle_setup`);
## `Scenario.from_setup` builds the battle's GameState from it.
## JSON form (`to_dict`): {"seed", "map_id", "map_region": [x, y, w, h], "operation_name",
## "factions": [ids], "companies": [Company], "conditions": [Conditions per player],
## "objectives": BattleObjectives, "attacker", "terrain", "missions": [Mission]}; with the
## vehicle-level flag on also "vehicle_level": true and "unit_cap" (>= 1; left out when 0 = the
## rules' cap; both left out when the flag is off, so setups and
## records of company-level battles keep their JSON); "mood" only when the battle names one.
## `from_dict` returns null on anything malformed (incl. a negative region size, a company's
## "toe" that is unknown or made for another unit type, a "detachment" without "vehicle_level",
## not one `conditions` entry per faction or inconsistent objectives);
## "objectives": {} reads as BattleObjectives.default_objectives().


## One company entering the battle. Company i becomes unit id i + 1 (spawn order).
class Company:
	extends RefCounted
	## Player (side index) the company fights for.
	var player: int
	## UnitDefinition id; it must be in the player's faction roster.
	var unit_type: StringName
	## Metres on the battle map (TacticalSpace; a contact battle gets it from ContactMap).
	var position: Vector2
	## Starting HP (company strength), 1 … the unit's max_hp.
	var strength: int
	## Operational id of the company (e.g. "pl_15bde/2"), "" in scenario battles; BattleResult
	## reports losses under it.
	var ref: String = ""
	## TO&E variant the company expands by (CompanyToe id, TASK-285); &"" = the default TO&E of its
	## unit type. Read only with `vehicle_level`; in the JSON only when set.
	var toe: StringName = &""
	## One bought detachment of a brigade (TASK-345a): a single platoon of the unit type instead of a
	## whole company, never scaled by the unit cap; `strength` is at most
	## CompanyExpansion.max_strength. Needs `vehicle_level`; in the JSON only when set.
	var detachment := false

	func to_dict() -> Dictionary:
		var d := {
			"player": player,
			"unit_type": String(unit_type),
			"position": TacticalSpace.to_cm(position),
			"strength": strength,
			"ref": ref,
		}
		if toe != &"":
			d["toe"] = String(toe)
		if detachment:
			d["detachment"] = true
		return d

	static func from_dict(d: Variant) -> Company:
		if not d is Dictionary:
			return null
		var player_value: Variant = CommandCodec.to_int_or_null(d.get("player"))
		var position_value: Variant = TacticalSpace.from_cm_or_null(d.get("position"))
		var strength_value: Variant = CommandCodec.to_int_or_null(d.get("strength"))
		var type_value: Variant = d.get("unit_type")
		var ref_value: Variant = d.get("ref")
		if player_value == null or position_value == null or strength_value == null:
			return null
		if not type_value is String or not ref_value is String:
			return null
		var company := Company.new()
		company.player = player_value
		company.unit_type = StringName(type_value)
		company.position = position_value
		company.strength = strength_value
		company.ref = ref_value
		if d.has("toe"):
			var toe_value: Variant = d["toe"]
			if not toe_value is String or toe_value == "":
				return null
			company.toe = StringName(toe_value as String)
			if CompanyToe.for_company(company.unit_type, company.toe) == null:
				return null
		var detachment_value: Variant = d.get("detachment", false)
		if not detachment_value is bool:
			return null
		company.detachment = detachment_value
		return company


## Battle conditions of one side, shaped by the operation (VISION 2.2). `command_points` is read
## by Scenario.from_setup (TASK-091); the rest by no rule yet (TASK-099).
class Conditions:
	extends RefCounted
	## Activations per turn; 0 = unlimited.
	var command_points: int = 0
	## Ammunition supply in percent of full.
	var ammunition: int = 100
	## Morale in percent of normal.
	var morale: int = 100
	## Fire support missions available (artillery / air), 0 = none.
	var fire_support: int = 0
	## Who fires them (BattleConditionsRules.SUPPORT_TYPES): the area of a salvo in a vehicle-level
	## battle (TASK-297). In the JSON only when it is not the default.
	var fire_support_type: StringName = BattleConditionsRules.TUBE
	## Operational posture of the side's formation (TASK-094a), &"" in scenario battles.
	var posture: StringName = &""
	## Defence bonus of that posture (OperationalPosture.position_bonus), resolved by the
	## operation; the tactical layer never reads operational data.
	var position_bonus: int = 0

	func to_dict() -> Dictionary:
		var d := {
			"command_points": command_points,
			"ammunition": ammunition,
			"morale": morale,
			"fire_support": fire_support,
			"posture": String(posture),
			"position_bonus": position_bonus,
		}
		if fire_support_type != BattleConditionsRules.TUBE:
			d["fire_support_type"] = String(fire_support_type)
		return d

	static func from_dict(d: Variant) -> Conditions:
		if not d is Dictionary:
			return null
		var values := {}
		for key: String in [
			"command_points", "ammunition", "morale", "fire_support", "position_bonus"
		]:
			values[key] = CommandCodec.to_int_or_null(d.get(key))
			if values[key] == null:
				return null
		var type: Variant = d.get("fire_support_type", String(BattleConditionsRules.TUBE))
		if not d.get("posture") is String or not type is String:
			return null
		if not BattleConditionsRules.SUPPORT_TYPES.has(StringName(type as String)):
			return null
		var conditions := Conditions.new()
		conditions.fire_support_type = StringName(type as String)
		conditions.command_points = values["command_points"]
		conditions.ammunition = values["ammunition"]
		conditions.morale = values["morale"]
		conditions.fire_support = values["fire_support"]
		conditions.position_bonus = values["position_bonus"]
		conditions.posture = StringName(d["posture"] as String)
		return conditions


## What one side is told to do in a contact battle (TASK-094a, GDD "Player roles"): the
## briefing of the commander.
class Mission:
	extends RefCounted
	## &"attack", &"defend" or &"hold_out" (a formation caught on the march).
	var task: StringName = &""
	## Translation key of the intent text (the order's destination) and its format arguments.
	var intent_key := ""
	var intent_args: Array = []
	## Display name (translation key) of the side's formation.
	var formation_name := ""

	func to_dict() -> Dictionary:
		return {
			"task": String(task),
			"intent_key": intent_key,
			"intent_args": intent_args.duplicate(),
			"formation_name": formation_name,
		}

	static func from_dict(d: Variant) -> Mission:
		if not d is Dictionary:
			return null
		var task_value: Variant = d.get("task")
		var key_value: Variant = d.get("intent_key")
		var args_value: Variant = d.get("intent_args")
		var name_value: Variant = d.get("formation_name")
		if not (task_value is String and key_value is String and name_value is String):
			return null
		if not args_value is Array:
			return null
		var mission := Mission.new()
		mission.task = StringName(task_value)
		mission.intent_key = key_value
		mission.formation_name = name_value
		for arg: Variant in args_value:
			if arg is String:
				mission.intent_args.append(arg)
				continue
			var number: Variant = CommandCodec.to_int_or_null(arg)
			if number == null:
				return null
			mission.intent_args.append(number)
		return mission


## Dev flag of the vehicle-level rollout (ADR 0046; switched by the devtools, DevTunables): the
## `vehicle_level` of every setup built afterwards. Off by default; recorded in each setup, so a
## battle replays the same whatever the flag is later.
static var vehicle_level_default := false

## Seed of the battle: GameState.rng. In a campaign it is
## drawn from the operational RNG at contact (ADR 0015). Within +-2^53 to survive JSON.
var seed: int
## The id of a map imported from real terrain (data/maps/<id>.tres) or of a
## theatre's tactical layer (data/maps/<id>/layer.tres, TacticalLayer – cut by `map_region`). A
## pending contact battle carries the operational map's id until ContactMap.build (TASK-094b).
var map_id: StringName = &""
## Cut of a tactical layer (offset columns / rows, even start row; ContactMap, TASK-094b); not read
## for an imported map, where an empty rect = the whole map.
var map_region := Rect2i()
## Display name of the operation (GameState.operation_name).
var operation_name := ""
## Faction id of each player (index = player id).
var factions: Array[StringName] = []
var companies: Array[Company] = []
## One entry per player.
var conditions: Array[Conditions] = []
## Victory conditions, objectives and turn limit (TASK-088).
var objectives: BattleObjectives = BattleObjectives.default_objectives()
## Player who attacks (the formation that halted on contact), -1 in scenario battles (TASK-094a).
var attacker: int = -1
## Terrain id of the defender's operational hex; &"" (= plains) in scenario battles.
var terrain: StringName = &""
## One Mission per player (index = player id); empty in scenario battles.
var missions: Array[Mission] = []
## Vehicle-level battle (TASK-281, ADR 0046): every company expands into its vehicles and squads
## (CompanyExpansion) and reports its strength back by the losses-back formula. Starts from
## `vehicle_level_default`; off = today's company-level battle.
var vehicle_level: bool = vehicle_level_default
## Most units per side after the expansion; 0 = the rules' scenario cap
## (ExpansionRules.scenario_unit_cap 32, resolved by `effective_unit_cap` only when a battle
## expands); contact setups with the flag on set ExpansionRules.contact_unit_cap. Read only with
## `vehicle_level`.
var unit_cap: int = 0
## Time of day and weather the battle is drawn in (a BattleMood name, TASK-324), &"" = the default.
## Look only: no rule reads it. In the JSON only when set.
var mood: StringName = &""


func to_dict() -> Dictionary:
	var faction_ids: Array[String] = []
	for faction_id in factions:
		faction_ids.append(String(faction_id))
	var company_list: Array[Dictionary] = []
	for company in companies:
		company_list.append(company.to_dict())
	var condition_list: Array[Dictionary] = []
	for side in conditions:
		condition_list.append(side.to_dict())
	var mission_list: Array[Dictionary] = []
	for mission in missions:
		mission_list.append(mission.to_dict())
	var d := {
		"attacker": attacker,
		"terrain": String(terrain),
		"missions": mission_list,
		"seed": seed,
		"map_id": String(map_id),
		"map_region":
		[map_region.position.x, map_region.position.y, map_region.size.x, map_region.size.y],
		"operation_name": operation_name,
		"factions": faction_ids,
		"companies": company_list,
		"conditions": condition_list,
		"objectives": objectives.to_dict(),
	}
	if vehicle_level:
		d["vehicle_level"] = true
		if unit_cap > 0:
			d["unit_cap"] = unit_cap
	if mood != &"":
		d["mood"] = String(mood)
	return d


## `to_dict` without what only the picture needs: two setups with equal ones play the same battle.
func rules_dict() -> Dictionary:
	var d := to_dict()
	d.erase("mood")
	return d


## null when a field is missing or has the wrong type (JSON floats are accepted when integral).
static func from_dict(d: Dictionary) -> BattleSetup:
	var seed_value: Variant = CommandCodec.to_int_or_null(d.get("seed"))
	var map_value: Variant = d.get("map_id")
	var region_value: Variant = d.get("map_region")
	var name_value: Variant = d.get("operation_name")
	var faction_list: Variant = d.get("factions")
	var company_list: Variant = d.get("companies")
	var condition_list: Variant = d.get("conditions")
	var objective_value: Variant = d.get("objectives")
	var attacker_value: Variant = CommandCodec.to_int_or_null(d.get("attacker"))
	var terrain_value: Variant = d.get("terrain")
	var mission_list: Variant = d.get("missions")
	var vehicle_value: Variant = d.get("vehicle_level", false)
	var cap_value: Variant = CommandCodec.to_int_or_null(d.get("unit_cap", 0))
	var mood_value: Variant = d.get("mood", "")
	if not vehicle_value is bool or cap_value == null or not mood_value is String:
		return null
	if d.has("unit_cap") and cap_value < 1:
		return null
	if attacker_value == null or not terrain_value is String or not mission_list is Array:
		return null
	if seed_value == null or not map_value is String or not name_value is String:
		return null
	if not faction_list is Array or not company_list is Array or not condition_list is Array:
		return null
	if not objective_value is Dictionary or not region_value is Array or region_value.size() != 4:
		return null
	var setup := BattleSetup.new()
	setup.seed = seed_value
	setup.vehicle_level = vehicle_value
	setup.unit_cap = cap_value
	setup.mood = StringName(mood_value as String)
	setup.map_id = StringName(map_value)
	setup.operation_name = name_value
	var objectives := BattleObjectives.from_dict(objective_value)
	if objectives == null:
		return null
	setup.objectives = objectives
	setup.attacker = attacker_value
	setup.terrain = StringName(terrain_value as String)
	for entry: Variant in mission_list:
		var mission := Mission.from_dict(entry)
		if mission == null:
			return null
		setup.missions.append(mission)
	var position: Variant = vector_or_null(region_value.slice(0, 2))
	var size: Variant = vector_or_null(region_value.slice(2, 4))
	if position == null or size == null:
		return null
	if size.x < 0 or size.y < 0:
		return null
	setup.map_region = Rect2i(position, size)
	for entry: Variant in faction_list:
		if not entry is String:
			return null
		setup.factions.append(StringName(entry))
	for entry: Variant in company_list:
		var company := Company.from_dict(entry)
		if company == null or (company.detachment and not setup.vehicle_level):
			return null
		setup.companies.append(company)
	for entry: Variant in condition_list:
		var side := Conditions.from_dict(entry)
		if side == null:
			return null
		setup.conditions.append(side)
	if setup.conditions.size() != setup.factions.size():
		return null
	if not setup.missions.is_empty() and setup.missions.size() != setup.factions.size():
		return null
	return setup


## The unit cap the expansion uses: `unit_cap`, or the scenario cap of `rules` when it is 0.
func effective_unit_cap(rules: ExpansionRules) -> int:
	return unit_cap if unit_cap > 0 else rules.scenario_unit_cap


## Vector2i from a JSON pair [x, y] of integral numbers; null otherwise.
static func vector_or_null(value: Variant) -> Variant:
	if not value is Array or value.size() != 2:
		return null
	var x: Variant = CommandCodec.to_int_or_null(value[0])
	var y: Variant = CommandCodec.to_int_or_null(value[1])
	if x == null or y == null:
		return null
	return Vector2i(x, y)
