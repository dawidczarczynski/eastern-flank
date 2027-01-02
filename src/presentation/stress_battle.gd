class_name StressBattle
extends RefCounted
## The crowded battlefield of the frame suite (TASK-230, tools/perf.sh --suite, view "stress"):
## where its company groups, wrecks, craters and burnt circles go. Pure and deterministic (an own
## RNG with a fixed seed, never GameState.rng: nothing here is part of a game). BattleController.
## debug_stress builds the views from this plan through the same paths a real battle uses.

const SEED := 230
## Ids of the views a stress battle adds (the simulation never knows them).
const FIRST_UNIT_ID := 100000
## Models per group, as TASK-136 draws a company: alternating 4 and 3 (3.5 on average).
const GROUP_SIZES: Array[int] = [4, 3]
## A model stands this far from its hex centre (world units; TASK-136: 50-80 m at 144 m a unit).
const SLOT_MIN := 0.35
const SLOT_MAX := 0.55
## A wreck lies this far from its hex centre.
const WRECK_OFFSET := 0.5
## The second force of `expanded_setup` stands this far south of the first.
const SECOND_FORCE_M := 1200.0


## The plan around `center` (world x, z) on hexes of `hex_size`:
## "models": Array of {"pos": Vector2, "yaw": float, "owner": int, "kind": int, "lead": bool}
##   (`kind` picks a unit type of the owner's faction, modulo its force size; `lead`: the first
##   model of its group, the one that keeps the unit's marker), exactly `units` of them;
## "wrecks": Array of {"pos", "yaw", "owner", "kind"}, `wrecks` of them;
## "strikes": Array of Vector2 impact centres (about `craters` / 2 + 1; the caller stops when the
##   craters it asked for exist);
## "burns": Array of Vector2, `burns` of them;
## "radius": the disc (world units) everything lies in.
static func plan(
	center: Vector2, hex_size: float, units: int, wrecks: int, craters: int, burns: int
) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var group_count := ceili(units / 3.5) if units > 0 else 0
	var ring := 1
	while 1 + 3 * ring * (ring + 1) < maxi(group_count, 1):
		ring += 1
	var hexes := _hexes_around(center, hex_size, ring)
	var models: Array[Dictionary] = []
	var placed := 0
	for group in group_count:
		var hex_center := _center_of(hexes[group], hex_size)
		var size := mini(GROUP_SIZES[group % GROUP_SIZES.size()], units - placed)
		var owner_id := 0 if hex_center.x < center.x else 1
		var start := rng.randf() * TAU
		for slot in size:
			var angle := start + TAU * slot / float(size) + rng.randf_range(-0.2, 0.2)
			var distance := rng.randf_range(SLOT_MIN, SLOT_MAX)
			(
				models
				. append(
					{
						"pos": hex_center + Vector2(cos(angle), sin(angle)) * distance,
						"yaw": rng.randf() * TAU,
						"owner": owner_id,
						"kind": rng.randi(),
						"lead": slot == 0,
					}
				)
			)
		placed += size
	var wreck_list: Array[Dictionary] = []
	for i in wrecks:
		# Spread over the groups' hexes (a wreck beside a living group, as after a fight).
		var hex_center := _center_of(hexes[(i * 5 + 2) % maxi(group_count, 1)], hex_size)
		var angle := rng.randf() * TAU
		(
			wreck_list
			. append(
				{
					"pos": hex_center + Vector2(cos(angle), sin(angle)) * WRECK_OFFSET,
					"yaw": rng.randf() * TAU,
					"owner": i % 2,
					"kind": rng.randi(),
				}
			)
		)
	var radius := (ring + 1) * hex_size * Hex.SQRT3
	var strikes: Array[Vector2] = []
	var strike_count := craters / 2 + 1 if craters > 0 else 0
	for i in strike_count:
		strikes.append(_in_disc(rng, center, radius))
	var burn_list: Array[Vector2] = []
	for i in burns:
		burn_list.append(_in_disc(rng, center, radius))
	return {
		"models": models,
		"wrecks": wreck_list,
		"strikes": strikes,
		"burns": burn_list,
		"radius": radius,
	}


## The expanded armies of the frame suite (TASK-294, group "suwalki_vehicles"): the Suwalki battle
## with both forces twice, every company in vehicles and squads, 60 units a side at most.
static func expanded_setup(seed_value: int) -> BattleSetup:
	var setup := Scenario.suwalki_battle_setup(seed_value)
	setup.vehicle_level = true
	setup.unit_cap = ExpansionRules.shipped().contact_unit_cap
	for company in setup.companies.duplicate():
		var second := BattleSetup.Company.new()
		second.player = company.player
		second.unit_type = company.unit_type
		second.strength = company.strength
		second.position = company.position + Vector2(0.0, SECOND_FORCE_M)
		setup.companies.append(second)
	return setup


## Where the units of `state` stand in the crowd of `plan`: {unit id: index in plan["models"]}.
## Each takes the next place on its own side; who finds none there takes one left on the other.
static func places_of(state: GameState, plan: Dictionary) -> Dictionary:
	var models: Array = plan["models"]
	var free: Array[int] = []
	for i in models.size():
		free.append(i)
	var places := {}
	var ids: Array = state.units.keys()
	ids.sort()
	var late: Array[int] = []
	for id: int in ids:
		var owner_id := (state.units[id] as Unit).owner_id
		var at := free.find_custom(func(i: int) -> bool: return models[i]["owner"] == owner_id)
		if at < 0:
			late.append(id)
			continue
		places[id] = free[at]
		free.remove_at(at)
	for id in late:
		if not free.is_empty():
			places[id] = free.pop_front()
	return places


## The hexes within `ring` steps of the one `center` lies on, nearest first (ties by q, r).
static func _hexes_around(center: Vector2, hex_size: float, ring: int) -> Array[Vector2i]:
	var middle := Hex.from_world(Vector3(center.x, 0.0, center.y), hex_size)
	var found: Array[Vector2i] = []
	for dq in range(-ring, ring + 1):
		for dr in range(-ring, ring + 1):
			var coord := middle + Vector2i(dq, dr)
			if Hex.distance(middle, coord) <= ring:
				found.append(coord)
	found.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool:
			var da := Hex.distance(middle, a)
			var db := Hex.distance(middle, b)
			if da != db:
				return da < db
			return a.x < b.x if a.x != b.x else a.y < b.y
	)
	return found


static func _center_of(coord: Vector2i, hex_size: float) -> Vector2:
	var world := Hex.to_world(coord, hex_size)
	return Vector2(world.x, world.z)


static func _in_disc(rng: RandomNumberGenerator, center: Vector2, radius: float) -> Vector2:
	var angle := rng.randf() * TAU
	var distance := radius * sqrt(rng.randf())
	return center + Vector2(cos(angle), sin(angle)) * distance


## The pair of the frame suite's `first_fight` view (TASK-239): the volley- or barrage-capable
## unit and the enemy vehicle closest to it, as Vector2i(attacker id, target id); ties go to the
## lower ids; (-1, -1) when the battle has no such pair. Reads the state only.
static func first_fight_pair(state: GameState) -> Vector2i:
	var ids: Array = state.units.keys()
	ids.sort()
	var best := Vector2i(-1, -1)
	var best_distance := INF
	for attacker_id: int in ids:
		var attacker: Unit = state.units[attacker_id]
		if (
			not attacker.is_alive()
			or not (
				UnitModels.fires_volley(attacker.definition)
				or UnitModels.fires_barrage(attacker.definition)
			)
		):
			continue
		for target_id: int in ids:
			var target: Unit = state.units[target_id]
			if (
				not target.is_alive()
				or target.owner_id == attacker.owner_id
				or not WreckPlan.leaves_wreck(target.definition)
			):
				continue
			var distance := attacker.position.distance_to(target.position)
			if distance < best_distance:
				best_distance = distance
				best = Vector2i(attacker_id, target_id)
	return best
