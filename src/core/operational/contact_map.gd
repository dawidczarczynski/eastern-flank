class_name ContactMap
extends RefCounted
## The tactical map of a contact battle (TASK-094b, GDD "Battle hand-off and auto-resolve"): cuts
## the real terrain around the contact out of the theatre's TacticalLayer, deploys both
## formations' companies facing each other and sets the objectives. Pure: it reads data and
## returns a new BattleSetup; nothing in the operation changes and no RNG is drawn.
##
## - Region: ContactSettings `width` x `height` tactical hexes centred on the tile under the
##   midpoint of the two formations' operational hexes, clamped into the layer, starting on an
##   even row (`region_around`).
## - Everything handed over is in metres of the battle map (TacticalSpace); the candidate places are
##   the centres of the cut's passable tiles, distances between them are metres (TASK-208).
## - Objective: a circle (`objective_radius_m`) around the passable tile nearest the cut's centre;
##   the defender holds it (initial owner), the attacker must take it (TAKE_HEXES, immediate win),
##   the defender wins when it still owns it at the turn limit (HOLD_HEXES); otherwise the result
##   is a draw, which leaves the field to the defender; ELIMINATE for both.
## - Deployment (`deploy`): the attacker's companies, in setup order, take the passable free tile
##   nearest the middle of the cut's third on its side (along the attacker -> defender direction),
##   at least `deploy_spacing_m` metres from every placed company. The defender's companies cluster
##   around the objective (TASK-163): within `defender_radius_m` metres, best terrain defence bonus
##   first, then nearest the objective; see `_deploy_defender`.

## Slack in metres at the border of the attacker's third (rounding of the projection).
const _EDGE_M := 0.1


## `setup` (a pending contact battle of TASK-094a; `map_id` = the operational map) on the real
## terrain: the theatre ImportedMap `setup.map_id` and its tactical layer from the shipped
## ContactSettings. Null with push_error when the map or its layer is missing (see `build_with`).
static func build(
	setup: BattleSetup, attacker_hex: Vector2i, defender_hex: Vector2i
) -> BattleSetup:
	var settings := ContactSettings.shipped()
	var theatre := ImportedMap.find(setup.map_id)
	var layer := TacticalLayer.find(settings.layer_for(setup.map_id))
	if theatre == null or layer == null:
		push_error("ContactMap: no theatre map or tactical layer for '%s'" % setup.map_id)
		return null
	return build_with(setup, attacker_hex, defender_hex, theatre, layer, settings)


## A copy of `setup` with `map_id` = the layer's id, `map_region` = the cut, every company's
## `position` (local to the cut) and the contact objectives. `attacker_hex` / `defender_hex` are
## the formations' operational hexes on `theatre` (only its geo-reference is read). Null with
## push_error when the layer is smaller than the cut, a company cannot be placed or the setup has
## no valid attacker.
static func build_with(
	setup: BattleSetup,
	attacker_hex: Vector2i,
	defender_hex: Vector2i,
	theatre: ImportedMap,
	layer: TacticalLayer,
	settings: ContactSettings
) -> BattleSetup:
	var result := BattleSetup.from_dict(setup.to_dict())
	if result == null or setup.attacker < 0 or setup.attacker > 1:
		push_error("ContactMap: the setup has no valid attacker")
		return null
	result.unit_cap = setup.unit_cap  # not in the JSON while the vehicle-level flag is off
	var cut := Vector2i(settings.width, settings.height)
	var centre := centre_tile(attacker_hex, defender_hex, theatre, layer)
	var region := region_around(centre, Vector2i(layer.width, layer.height), cut)
	if region.size == Vector2i.ZERO:
		push_error("ContactMap: layer '%s' is smaller than the %s cut" % [layer.id, cut])
		return null
	var grid := layer.region_grid(region)
	if grid == null:
		return null
	var map := TacticalMap.from_grid(grid, null, layer.metres_per_world_unit())
	var objective := TacticalSpace.snap(map.hex_centre(objective_hex(grid, cut)))
	var direction := attack_direction(attacker_hex, defender_hex)
	var places := deploy(
		map,
		cut,
		direction,
		result.companies,
		setup.attacker,
		objective,
		settings.deploy_spacing_m,
		settings.defender_radius_m
	)
	if places.size() != result.companies.size():
		push_error("ContactMap: no room to deploy every company in %s" % region)
		return null
	for i in places.size():
		result.companies[i].position = places[i]
	result.map_id = layer.id
	result.map_region = region
	result.objectives = objectives(
		setup.attacker, objective, settings.turn_limit, settings.objective_radius_m
	)
	return result


## Offset tile of `layer` under the midpoint of the two operational hexes' centres.
static func centre_tile(
	attacker_hex: Vector2i, defender_hex: Vector2i, theatre: ImportedMap, layer: TacticalLayer
) -> Vector2i:
	var size := Hex.SIZE
	var mid := (Hex.to_world(attacker_hex, size) + Hex.to_world(defender_hex, size)) * 0.5
	return layer.projected_to_offset(theatre.easting(mid), theatre.northing(mid))


## The `cut`-sized rectangle (offset columns x rows) centred on `centre` – tile `centre` is at
## local (cut.x / 2, cut.y / 2), one row lower when the start row had to be made even – clamped
## into a layer of `layer_size`. Empty when the layer is smaller than the cut.
static func region_around(centre: Vector2i, layer_size: Vector2i, cut: Vector2i) -> Rect2i:
	if cut.x > layer_size.x or cut.y > layer_size.y or cut.x <= 0 or cut.y <= 0:
		return Rect2i()
	@warning_ignore("integer_division")
	var x := clampi(centre.x - cut.x / 2, 0, layer_size.x - cut.x)
	@warning_ignore("integer_division")
	var y := clampi(centre.y - cut.y / 2, 0, layer_size.y - cut.y)
	y -= y % 2
	return Rect2i(x, y, cut.x, cut.y)


## Unit vector (world x, z) from the attacker's operational hex towards the defender's.
static func attack_direction(attacker_hex: Vector2i, defender_hex: Vector2i) -> Vector2:
	var a := Hex.to_world(attacker_hex, Hex.SIZE)
	var b := Hex.to_world(defender_hex, Hex.SIZE)
	var d := Vector2(b.x - a.x, b.z - a.z)
	return Vector2.RIGHT if d.is_zero_approx() else d.normalized()


## The local axial tile of the cut's objective: the passable tile nearest (hex distance, then
## row, then column) the centre tile (cut.x / 2, cut.y / 2).
static func objective_hex(grid: HexGrid, cut: Vector2i) -> Vector2i:
	@warning_ignore("integer_division")
	var centre := MapTiles.offset_to_axial(cut.x / 2, cut.y / 2)
	var best := centre
	var best_key: Array = []
	for r in cut.y:
		for c in cut.x:
			var tile := MapTiles.offset_to_axial(c, r)
			if not _passable(grid, tile):
				continue
			var key := [Hex.distance(tile, centre), r, c]
			if best_key.is_empty() or key < best_key:
				best_key = key
				best = tile
	return best


## Contact objectives: the circle of `radius_m` around `point`, held by the defender (1 - attacker),
## taken by the attacker.
static func objectives(
	attacker: int, point: Vector2, turn_limit: int, radius_m: int
) -> BattleObjectives:
	var defender := 1 - attacker
	var points: Array[Vector2] = [point]
	var result := BattleObjectives.new()
	result.turn_limit = turn_limit
	result.points = points.duplicate()
	result.radius_m = radius_m
	result.initial_owners = [defender]
	result.conditions = [
		VictoryCondition.make(VictoryCondition.Kind.TAKE_HEXES, attacker, points),
		VictoryCondition.make(VictoryCondition.Kind.HOLD_HEXES, defender, points),
		VictoryCondition.make(VictoryCondition.Kind.ELIMINATE, -1),
	]
	return result


## Position of each company (same order); shorter than `companies` when one cannot be placed. The
## attacker's companies go to the third of the cut nearest the attacker (along `direction`, attacker
## -> defender); each takes the free place (a passable tile's centre, not `objective`) nearest the
## middle of its third that is at least `spacing_m` from every placed company – then any place of
## the third one tile pitch from the others, then of the whole cut. The defender's companies (the
## other player) are placed after the attacker's by `_deploy_defender` around the objective within
## `radius_m`. Ties: row, then column. Deterministic.
static func deploy(
	map: TacticalMap,
	cut: Vector2i,
	direction: Vector2,
	companies: Array[BattleSetup.Company],
	attacker: int,
	objective: Vector2,
	spacing_m: float,
	radius_m: float
) -> Array[Vector2]:
	var placed: Array = []
	placed.resize(companies.size())
	var taken: Array[Vector2] = []
	var goals: Array[Vector2] = [objective]
	if deploy_third(map, cut, direction, companies, attacker, goals, spacing_m, taken, placed):
		deploy_around(map, cut, companies, 1 - attacker, goals, spacing_m, radius_m, taken, placed)
	return _placed_prefix(placed)


## Places the companies of `player` in the third of the cut at the start of `direction` (its own
## side -> the other): each takes the free place (a passable tile's centre, not one of `excluded`)
## nearest the middle of that third at least `spacing_m` from every `taken` one, then any place of
## the third one tile pitch from the others, then of the whole cut. Writes `placed[i]` (i = index
## in `companies`) and appends to `taken`; false when one cannot be placed. Also used by Skirmish.
static func deploy_third(
	map: TacticalMap,
	cut: Vector2i,
	direction: Vector2,
	companies: Array[BattleSetup.Company],
	player: int,
	excluded: Array[Vector2],
	spacing_m: float,
	taken: Array[Vector2],
	placed: Array
) -> bool:
	@warning_ignore("integer_division")
	var centre := map.hex_centre(MapTiles.offset_to_axial(cut.x / 2, cut.y / 2))
	var low := INF
	var high := -INF
	for r in cut.y:
		for c in cut.x:
			var p := (map.hex_centre(MapTiles.offset_to_axial(c, r)) - centre).dot(direction)
			low = minf(low, p)
			high = maxf(high, p)
	var third := (high - low) / 3.0
	var anchor := centre + direction * (low + third * 0.5)
	var limit := low + third
	var anywhere := _places(map, cut, excluded, anchor)
	var in_third: Array[Vector2] = []
	for p in anywhere:
		if (p - centre).dot(direction) <= limit + _EDGE_M:
			in_third.append(p)
	for i in companies.size():
		if companies[i].player != player:
			continue
		var place: Variant = Deployment.first_free(in_third, taken, spacing_m)
		if place == null:
			place = Deployment.first_free(in_third, taken, TacticalSpace.TILE_PITCH_M)
		if place == null:
			place = Deployment.first_free(anywhere, taken, TacticalSpace.TILE_PITCH_M)
		if place == null:
			return false
		taken.append(place)
		placed[i] = place
	return true


## Places the companies of `player` around `goals`, the first around goals[0], the next around
## goals[1] and so on in turn: within `radius_m` metres, best terrain defence bonus first, then
## nearest the goal; see `_deploy_defender`. Never on a goal. Writes `placed` and `taken` as
## `deploy_third`; false when one cannot be placed.
static func deploy_around(
	map: TacticalMap,
	cut: Vector2i,
	companies: Array[BattleSetup.Company],
	player: int,
	goals: Array[Vector2],
	spacing_m: float,
	radius_m: float,
	taken: Array[Vector2],
	placed: Array
) -> bool:
	var rankings: Array[Array] = []
	for goal in goals:
		rankings.append(_defender_ranking(map, cut, goal, goals))
	var next := 0
	for i in companies.size():
		if companies[i].player != player:
			continue
		var place: Variant = _deploy_defender(
			rankings[next % rankings.size()], taken, spacing_m, radius_m
		)
		if place == null:
			return false
		next += 1
		taken.append(place)
		placed[i] = place
	return true


## The leading positions of `placed` (Variant entries, null = not placed yet) as a typed array; it
## stops at the first gap, so a failed placement yields fewer positions than companies.
static func _placed_prefix(placed: Array) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for place: Variant in placed:
		if place == null:
			break
		result.append(place)
	return result


## Every place of the cut except `excluded`, best defensive ground first: [defence bonus
## descending, whole metres to `objective`, row, column] -> entries [place, metres].
static func _defender_ranking(
	map: TacticalMap, cut: Vector2i, objective: Vector2, excluded: Array[Vector2]
) -> Array:
	var entries: Array = []
	for r in cut.y:
		for c in cut.x:
			var tile := MapTiles.offset_to_axial(c, r)
			var place := TacticalSpace.snap(map.hex_centre(tile))
			if excluded.has(place) or not _passable(map.grid(), tile):
				continue
			var bonus := map.defense_bonus_at(place)
			entries.append([-bonus, roundi(place.distance_to(objective)), r, c, place])
	entries.sort()
	return entries


## The place for one defender company: from `radius_m` outwards (one tile pitch at a time up to the
## whole cut) the best free place within that distance of the objective, first at least `spacing_m`
## from every taken one, then (same radius) one tile pitch; null when nothing is free.
static func _deploy_defender(
	ranked: Array, taken: Array[Vector2], spacing_m: float, radius_m: float
) -> Variant:
	var farthest := 0.0
	for entry: Array in ranked:
		farthest = maxf(farthest, entry[1])
	var reach := radius_m
	while true:
		var within: Array[Vector2] = []
		for entry: Array in ranked:
			if entry[1] <= reach:
				within.append(entry[4])
		for min_gap: float in [spacing_m, float(TacticalSpace.TILE_PITCH_M)]:
			var place: Variant = Deployment.first_free(within, taken, min_gap)
			if place != null:
				return place
		if reach >= farthest:
			break
		reach += TacticalSpace.TILE_PITCH_M
	return null


## The centres of the cut's passable tiles except `excluded`, nearest `anchor` first (ties: row,
## then column).
static func _places(
	map: TacticalMap, cut: Vector2i, excluded: Array[Vector2], anchor: Vector2
) -> Array[Vector2]:
	var entries: Array = []
	for r in cut.y:
		for c in cut.x:
			var tile := MapTiles.offset_to_axial(c, r)
			var place := TacticalSpace.snap(map.hex_centre(tile))
			if excluded.has(place) or not _passable(map.grid(), tile):
				continue
			entries.append([roundi(place.distance_to(anchor) * 10.0), r, c, place])
	entries.sort()
	var result: Array[Vector2] = []
	for entry: Array in entries:
		result.append(entry[3])
	return result


static func _passable(grid: HexGrid, tile: Vector2i) -> bool:
	var t := grid.get_terrain(tile)
	return t != Terrain.Type.WATER and Terrain.move_cost(t) != Terrain.IMPASSABLE
