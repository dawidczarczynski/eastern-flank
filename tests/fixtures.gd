extends RefCounted
## Shared test data. Usage: const Fixtures := preload("res://tests/fixtures.gd")

## The densest village of the Suwalki battle map (TASK-195b): the `suwalki/village` perf view's
## focus (tools/perf_views.json, world units) and the square of VILLAGE_HALF_M around it, metres
## in the grid frame (51 buildings within 300 m).
const VILLAGE_FOCUS := Vector2(41.5, 3.0)
const VILLAGE_HALF_M := 300.0

## The Suwalki battle map auto_setup deploys on (built once).
static var _suwalki_map: TacticalMap


## Metre position of the centre of tile `c` at the default map scale (TASK-208): tests about rules
## that are not about distances to the metre place units and orders by tile.
static func at(c: Vector2i) -> Vector2:
	var world := Hex.to_world(c, Hex.SIZE) * TacticalSpace.DEFAULT_METRES_PER_UNIT
	return TacticalSpace.snap(Vector2(world.x, world.z))


## Tile under metre position `p` at the default map scale.
static func hex(p: Vector2) -> Vector2i:
	return Hex.from_world(
		TacticalSpace.to_world(p, TacticalSpace.DEFAULT_METRES_PER_UNIT), Hex.SIZE
	)


## Centres of `hexes`.
static func points(hexes: Array[Vector2i]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for c in hexes:
		result.append(at(c))
	return result


## A battle state on the hand-built rules grid `grid`.
static func battle(grid: HexGrid, player_count := 2, seed_value := 0) -> GameState:
	return GameState.new(TacticalMap.from_grid(grid), player_count, seed_value)


## Movement budget (NavGrid cost units) of `points` movement points.
static func budget(points_count: int) -> int:
	return MovementRules.shipped().budget_of(points_count)


## Hexagonal all-plains map with radius `radius` around (0, 0).
static func plains_grid(radius: int) -> HexGrid:
	var grid := HexGrid.new()
	for q in range(-radius, radius + 1):
		for r in range(-radius, radius + 1):
			var c := Vector2i(q, r)
			if Hex.distance(Vector2i.ZERO, c) <= radius:
				grid.set_terrain(c, Terrain.Type.PLAINS)
	return grid


## A hand-built 12 x 10 map with plains, forest, hills and water (offset layout) and flat per-tile
## elevations in the land / hills / water bands: what tests used the removed noise generator for
## (TASK-269). Deterministic per `seed_value` (a position hash).
static func mixed_map(seed_value := 1, width := 12, height := 10) -> HexGrid:
	var grid := HexGrid.new()
	for row in height:
		for col in width:
			var c := MapTiles.offset_to_axial(col, row)
			var h := absi(hash(Vector3i(col, row, seed_value))) % 100
			var t := Terrain.Type.PLAINS
			var e := 0.2 + 0.004 * h
			if h < 10:
				t = Terrain.Type.WATER
				e = -0.3
			elif h < 30:
				t = Terrain.Type.FOREST
				e = 0.3 + 0.003 * h
			elif h < 38:
				t = Terrain.Type.HILLS
				e = 0.8 + 0.01 * h
			grid.set_terrain(c, t)
			grid.set_elevation(c, e)
	return grid


## A MapView built on `grid` with `quality`, outside a scene tree (its _ready() is run here),
## with every chunk around the map centre built (TASK-072b: the small test maps lie within the
## rings). The caller frees it.
static func map_view(grid: HexGrid, quality: Dictionary = {}) -> MapView:
	var view := MapView.new()
	view._ready()
	view.quality = quality
	view.build(grid)
	finish_at_centre(view)
	return view


## Builds the chunks around `view`'s map centre.
static func finish_at_centre(view: MapView) -> void:
	var c := view.center()
	view.finish_chunks(Vector2(c.x, c.z))


## The built fine terrain chunks of `view` merged into one point-list surface (their surface
## vertices, skirts left out, with every attribute and the terrain material), for tests written
## against the single terrain mesh.
static func terrain_mesh(view: MapView) -> ArrayMesh:
	var merged := []
	merged.resize(Mesh.ARRAY_MAX)
	var keys := [
		Mesh.ARRAY_VERTEX,
		Mesh.ARRAY_NORMAL,
		Mesh.ARRAY_TANGENT,
		Mesh.ARRAY_TEX_UV,
		Mesh.ARRAY_TEX_UV2,
		Mesh.ARRAY_COLOR,
		Mesh.ARRAY_CUSTOM0
	]
	var per_vertex := {Mesh.ARRAY_TANGENT: 4, Mesh.ARRAY_CUSTOM0: 4}
	var material: Material = null
	var nodes := view.terrain().fine_nodes()
	nodes.sort_custom(func(a: Node, b: Node) -> bool: return String(a.name) < String(b.name))
	for node in nodes:
		var mesh := node.mesh as ArrayMesh
		material = mesh.surface_get_material(0)
		var arrays := mesh.surface_get_arrays(0)
		var count: int = node.get_meta(&"surface_vertices")
		for key: int in keys:
			var n: int = per_vertex.get(key, 1)
			if merged[key] == null:
				merged[key] = arrays[key].slice(0, 0)
			merged[key].append_array(arrays[key].slice(0, count * n))
	var result := ArrayMesh.new()
	var format := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	result.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, merged, [], {}, format)
	result.surface_set_material(0, material)
	return result


## The vertices of every built grid line chunk of `view`.
static func grid_line_vertices(view: MapView) -> PackedVector3Array:
	var result := PackedVector3Array()
	for node in view.grid_line_nodes():
		result.append_array(node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	return result


## Undoes what tests change on a MapView shared between them (TestCase.before_all): highlights,
## hover, path dots, grid mode and camera distance. The built terrain stays.
static func reset_map_view(view: MapView) -> void:
	view.clear_highlights()
	view.set_hover(null)
	view.clear_path()
	if not view._grid_auto:
		view.cycle_grid_mode()
	view.set_camera_distance(CameraRig.DEFAULT_DISTANCE)


static func infantry() -> UnitDefinition:
	var definition := UnitDefinition.new()
	definition.id = &"test_infantry"
	definition.max_hp = 10
	definition.move_points = 3
	definition.attack = 4
	definition.defense = 2
	return definition


## Unit definition with custom combat stats (3 move points), direct fire reaching `range_hexes`
## hexes at full effect (effective = maximum range, no falloff, no minimum).
static func fighter(
	attack: int, defense: int, max_hp: int = 10, range_hexes: int = 1
) -> UnitDefinition:
	var definition := infantry()
	definition.id = &"test_fighter"
	definition.attack = attack
	definition.defense = defense
	definition.max_hp = max_hp
	set_range(definition, range_hexes, range_hexes)
	return definition


## Sets `definition`'s weapon range in hexes (TASK-131a): effective / maximum / minimum hexes
## and the fire mode. Returns the definition.
static func set_range(
	definition: UnitDefinition,
	effective_hexes: int,
	max_hexes: int,
	min_hexes: int = 0,
	fire_mode: StringName = UnitDefinition.FIRE_DIRECT
) -> UnitDefinition:
	definition.effective_range_m = effective_hexes * UnitDefinition.HEX_METRES
	definition.max_range_m = max_hexes * UnitDefinition.HEX_METRES
	definition.min_range_m = min_hexes * UnitDefinition.HEX_METRES
	definition.fire_mode = fire_mode
	return definition


## A unit whose every shot hits (per-element rolls, TASK-089a): its attack is so high that
## hit_on is capped at max_hp, the size of its die. A strike therefore deals exactly the
## striker's current HP in damage – the tool for tests that need a certain result.
static func sure_fighter(max_hp: int, defense: int = 2, range_hexes: int = 1) -> UnitDefinition:
	var definition := fighter(100, defense, max_hp, range_hexes)
	definition.id = &"test_sure_fighter"
	return definition


## The generic cavalry calibration unit of the GDD (8 HP, move 5, A5 D2, range 1), class tank.
static func generic_tank() -> UnitDefinition:
	var definition := UnitDefinition.new()
	definition.id = &"test_generic_tank"
	definition.display_name = "Test Tank"
	definition.short_name = "TNK"
	definition.unit_class = &"tank"
	definition.mobility = &"tracked"
	definition.max_hp = 8
	definition.move_points = 5
	definition.attack = 5
	definition.defense = 2
	return definition


## Victory condition of `kind` (VictoryCondition.Kind) for `player` (-1 = both).
static func condition(
	kind: VictoryCondition.Kind, player: int, hexes: Array[Vector2i] = [], share_percent: int = 0
) -> VictoryCondition:
	return VictoryCondition.make(kind, player, points(hexes), share_percent)


## BattleObjectives with `turn_limit`, objectives at the centres of `hexes` (initial owners
## parallel to them, -1 = neutral) and `conditions`.
static func objectives(
	turn_limit: int, hexes: Array[Vector2i], owners: Array[int], conditions: Array[VictoryCondition]
) -> BattleObjectives:
	var result := BattleObjectives.new()
	result.turn_limit = turn_limit
	result.points = points(hexes)
	result.initial_owners = owners
	result.conditions = conditions
	return result


## A contact on the real theatre (TASK-094c): a player-1 formation whose companies its faction
## fields is put on a free land hex next to such a player-0 formation and ContactRules starts the
## battle as the end of a turn would. Returns the events (formation_halted + battle_pending);
## empty when no pair fits. `skip` pairs are passed over (a second contact uses other formations).
static func theatre_contact(state: OperationalState, skip := 0) -> Array[Dictionary]:
	var own: Array[Formation] = []
	var enemy: Array[Formation] = []
	for formation in state.formations:
		if _fieldable(state, formation):
			(own if formation.owner_id == 0 else enemy).append(formation)
	if skip >= mini(own.size(), enemy.size()):
		return []
	var attacker := enemy[skip]
	var defender := own[skip]
	var placed := false
	for neighbor in Hex.neighbors(defender.coord):
		if (
			state.grid.has_tile(neighbor)
			and state.grid.get_terrain(neighbor) != Terrain.Type.WATER
			and state.formation_at(neighbor) == null
		):
			attacker.coord = neighbor
			placed = true
			break
	if not placed:
		return []
	var events: Array[Dictionary] = [
		{
			"type": &"formation_halted",
			"formation_id": attacker.id,
			"at": attacker.coord,
			"reason": &"contact",
		}
	]
	ContactRules.start_battles(state, events)
	return events


static func _fieldable(state: OperationalState, formation: Formation) -> bool:
	var faction := FactionRegistry.get_faction(state.player_factions[formation.owner_id])
	for company in formation.companies:
		if faction == null or faction.find_unit(company.unit_type) == null:
			return false
	return true


## A battle setup for the auto-resolve tests (TASK-120). `rows` = [player, unit type, strength];
## `postures` = [[posture, position bonus], ...] per player; attacker 0, plains, no turn limit,
## command points 0 unless the caller changes them. Company i has ref "t/<i>". On the Suwalki map,
## each company on the first free place of its side's front column (as the Suwalki battle
## deploys), so Scenario.from_setup can play it.
static func auto_setup(
	factions: Array[StringName],
	rows: Array,
	postures: Array,
	terrain: StringName = &"plains",
	seed_value := 1
) -> BattleSetup:
	var setup := BattleSetup.new()
	setup.seed = seed_value
	setup.factions = factions
	setup.attacker = 0
	setup.terrain = terrain
	setup.map_id = Scenario.SUWALKI_MAP_ID
	var map := ImportedMap.find(Scenario.SUWALKI_MAP_ID)
	if _suwalki_map == null:
		_suwalki_map = TacticalMap.from_grid(map.to_grid(), null, map.metres_per_world_unit())
	var taken: Array[Vector2] = []
	for i in rows.size():
		var company := BattleSetup.Company.new()
		company.player = rows[i][0]
		company.unit_type = rows[i][1]
		company.strength = rows[i][2]
		company.ref = "t/%d" % i
		var column := Scenario.SUWALKI_FRONT_COLUMN
		if company.player == 1:
			column = map.width - 1 - column
		var area := Scenario.deployment_area(_suwalki_map, map.width, map.height, column)
		company.position = Deployment.first_free(
			area, taken, float(MovementRules.shipped().deployment_spacing_m)
		)
		taken.append(company.position)
		setup.companies.append(company)
	for posture: Array in postures:
		var side := BattleSetup.Conditions.new()
		side.posture = posture[0]
		side.position_bonus = posture[1]
		setup.conditions.append(side)
	return setup


## The named auto-resolve setups of TASK-120: "salvo", "crush", "mirror", "fortress".
static func auto_case(kind: String, seed_value := 1) -> BattleSetup:
	var pl_ru: Array[StringName] = [&"poland", &"russia"]
	var pl_pl: Array[StringName] = [&"poland", &"poland"]
	var advance := [&"advance", 0]
	match kind:
		"salvo":
			return auto_setup(
				pl_ru,
				[[0, &"homar_k", 3], [0, &"homar_k", 6], [1, &"bm27_uragan", 6]],
				[advance, [&"march", -1]],
				&"plains",
				seed_value
			)
		"crush":
			return auto_setup(
				pl_ru,
				[
					[0, &"m1a2_sepv3", 10],
					[0, &"m1a2_sepv3", 10],
					[0, &"m1a2_sepv3", 10],
					[0, &"pl_mech_infantry", 10],
					[1, &"ru_motor_rifle", 10],
				],
				[advance, [&"defend", 1]],
				&"plains",
				seed_value
			)
	var rows: Array = []
	for player in 2:
		for i in 3:
			rows.append([player, &"pl_mech_infantry", 10])
		rows.append([player, &"m1a2_sepv3", 10])
	if kind == "fortress":
		return auto_setup(pl_pl, rows, [advance, [&"defend", 1]], &"hills", seed_value)
	return auto_setup(pl_pl, rows, [advance, advance], &"plains", seed_value)


## A strike means built in code (TASK-141a: the generic test weapons never come from data/strike/),
## usable by either side unless `side` says otherwise.
static func strike_means(
	id: StringName,
	numbers: Array = [80, 100, 35, 2, 4, 50],
	side: int = StrikeMeansDefinition.ANY_SIDE,
) -> StrikeMeansDefinition:
	var means := StrikeMeansDefinition.new()
	means.id = id
	means.display_name = String(id)
	means.accuracy_pct = numbers[0]
	means.interceptability_pct = numbers[1]
	means.damage = numbers[2]
	means.formation_damage = numbers[3]
	means.max_salvo = numbers[4]
	means.range_hexes = numbers[5]
	means.side = side
	return means


## The generic weapons of TASK-097a with their old numbers (accuracy, interceptability, damage,
## formation damage, max salvo, range) and names, built in code and usable by either side.
static func generic_strike_means() -> Dictionary:
	var result := {
		&"cruise": strike_means(&"cruise", [80, 100, 35, 2, 4, 50]),
		&"ballistic": strike_means(&"ballistic", [70, 40, 45, 3, 2, 80]),
		&"strike_drone": strike_means(&"strike_drone", [55, 150, 15, 1, 6, 20]),
	}
	(result[&"ballistic"] as StrikeMeansDefinition).weapon_class = &"ballistic"
	(result[&"strike_drone"] as StrikeMeansDefinition).weapon_class = &"drone"
	(result[&"cruise"] as StrikeMeansDefinition).display_name = "Cruise missile"
	(result[&"ballistic"] as StrikeMeansDefinition).display_name = "Ballistic missile"
	(result[&"strike_drone"] as StrikeMeansDefinition).display_name = "Strike drone"
	return result


## Adds the generic weapons to `state` with the old TASK-097a stock (player 0: cruise 8,
## ballistic 4, strike_drone 6; player 1: 8, 6, 16), for tests that are about the rules, not the
## named weapons.
static func add_generic_strike_means(state: OperationalState) -> void:
	state.strike_means.merge(generic_strike_means(), true)
	state.strike_stock[0].merge({&"cruise": 8, &"ballistic": 4, &"strike_drone": 6}, true)
	state.strike_stock[1].merge({&"cruise": 8, &"ballistic": 6, &"strike_drone": 16}, true)


## A bare formation (no definition data) of `owner` on `coord` with one company of `strength` /
## `max_strength` (TASK-151 unit card tests).
static func formation(
	id: StringName, owner: int, coord := Vector2i.ZERO, strength := 40, max_strength := 40
) -> Formation:
	var f := Formation.new()
	f.id = id
	f.display_name = "2nd Light Infantry Battalion"
	f.parent = "1st Division"
	f.owner_id = owner
	f.coord = coord
	f.definition = FormationDefinition.new()
	var company := Formation.Company.new(&"infantry", max_strength, "%s/1" % id)
	company.strength = strength
	f.companies.append(company)
	return f


## A BuildingGeometry of `buildings`: each entry is an Array of rings (PackedVector2Array: the
## outer ring, then the holes) or a Vector2 (a point structure of type `point_type`, untagged by
## default). Ids 1 .. n, all tags untagged.
static func building_geometry(buildings: Array, point_type := 0) -> BuildingGeometry:
	var b := BuildingGeometry.new()
	var ids := PackedInt64Array()
	var types := PackedByteArray()
	var flags := PackedByteArray()
	var zeros := PackedByteArray()
	var ints := PackedInt32Array()
	var counts := PackedInt32Array()
	var sizes := PackedInt32Array()
	var points := PackedVector2Array()
	for i in buildings.size():
		ids.append((i + 1) * 1024)
		zeros.append(0)
		ints.append(0)
		var entry: Variant = buildings[i]
		if entry is Vector2:
			types.append(point_type)
			flags.append(BuildingGeometry.FLAG_POINT)
			counts.append(1)
			sizes.append(1)
			points.append(entry)
			continue
		types.append(0)
		flags.append(0)
		var rings: Array = entry
		counts.append(rings.size())
		for ring: PackedVector2Array in rings:
			sizes.append(ring.size())
			points.append_array(ring)
	b.ids = ids
	b.types = types
	b.flags = flags
	for field: String in ["levels", "materials", "roof_shapes", "roof_materials"]:
		b.set(field, zeros)
	b.heights_dm = ints
	b.roof_colours = ints
	b.ring_counts = counts
	b.ring_sizes = sizes
	b.points = points
	return b


## An axis-aligned rectangle ring from `lo` to `hi`, counter-clockwise seen from above with north
## up (`clockwise` for a hole).
static func rect_ring(lo: Vector2, hi: Vector2, clockwise := false) -> PackedVector2Array:
	var ring := PackedVector2Array([lo, Vector2(lo.x, hi.y), hi, Vector2(hi.x, lo.y)])
	if clockwise:
		ring.reverse()
	return ring


static func suwalki_village_m() -> Rect2:
	var m := ImportedMap.find(Scenario.SUWALKI_MAP_ID).metres_per_world_unit()
	var centre := VILLAGE_FOCUS * m
	return Rect2(centre - Vector2.ONE * VILLAGE_HALF_M, Vector2.ONE * VILLAGE_HALF_M * 2.0)


## Synthetic real water over a tilted DEM (TASK-275q), metres = world units * `metres_per_unit`:
## a lake with an island at (-500, 0), a straight river along z = 500, an arc of a stream around
## the origin and a pond on a hill far above the DEM (it pulls the ground towards its rim, so the
## reaches are indexed twice). Bounds -1500..1500 m.
static func lake_and_rivers_water(metres_per_unit := 1.0) -> WaterTerrain:
	var water := WaterGeometry.new()
	_water_polygon(
		water,
		[
			rect_ring(Vector2(-800, -300), Vector2(-200, 300)),
			rect_ring(Vector2(-560, -60), Vector2(-440, 60), true)
		],
		90.0
	)
	_water_polygon(water, [rect_ring(Vector2(560, -660), Vector2(640, -580))], 130.0)
	var straight := PackedVector2Array()
	for i in 161:
		straight.append(Vector2(-1200.0 + i * 15.0, 500.0))
	_water_reach(water, straight, 24.0)
	var arc := PackedVector2Array()
	for i in 41:
		var a := -1.0 + i * 0.05
		arc.append(Vector2(cos(a), sin(a)) * 700.0)
	_water_reach(water, arc, 8.0)
	var s := WaterTerrainSettings.shipped().duplicate() as WaterTerrainSettings
	s.smoothing_m = 0.0
	var field := RenderHeightfield.from_dem(
		func(p: Vector2) -> float: return 100.0 + p.x * 0.004,
		Rect2(-1500.0, -1500.0, 3000.0, 3000.0),
		s
	)
	return WaterTerrain.from_field(field, water, metres_per_unit, Vector2(0.01, 0.0), s)


static func _water_polygon(water: WaterGeometry, rings: Array, level: float) -> void:
	water.polygon_ids.append(water.polygon_count() + 1)
	water.polygon_kinds.append(WaterGeometry.PolygonKind.STILL)
	water.polygon_levels.append(level)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(rings.size())
	for ring: PackedVector2Array in rings:
		water.ring_sizes.append(ring.size())
		water.ring_points.append_array(ring)


static func _water_reach(water: WaterGeometry, points: PackedVector2Array, width: float) -> void:
	water.reach_ids.append(water.reach_count() + 1)
	water.reach_starts.append(0)
	water.reach_sizes.append(points.size())
	water.reach_classes.append(WaterGeometry.ReachClass.RIVER)
	water.reach_flags.append(0)
	water.reach_names.append("")
	for p in points:
		water.reach_points.append(p)
		water.reach_widths.append(width)
		water.reach_width_sources.append(WaterGeometry.WidthSource.TAG)
