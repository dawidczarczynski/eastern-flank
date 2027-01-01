extends SceneTree
## Plan time of the town's chunk layers on the contact battle (TASK-315, TASK-318): loads the
## battle, stops its streaming and plans the chunks nearest the town's middle again on the main
## thread, first with empty caches (cold), then once more (warm). Prints per layer the average, the
## worst and the chunks over the limit, and a hash of all plans: an optimisation must not change it.
## TOWN_PLAN_PARTS=1 first makes what the furniture shares between chunks, each timed apart.
## TOWN_PLAN_AHEAD=1 first lets TownAhead choose the whole map: what a chunk costs after it.
## Run by tools/town_plan_cost.sh. TOWN_PLAN_CHUNKS=<n> (default 200) chunks per layer.

const BATTLE := "res://scenes/battle/battle.tscn"
const LIMIT_MS := 20.0

var _battle: Node
var _frames := 0
## The fences TownAhead chose (TOWN_PLAN_AHEAD=1), null without.
var _ahead_fences: TownFences


func _initialize() -> void:
	root.gui_disable_input = true
	BattleOptions.menu_choice = "contact_battle"
	_battle = (load(BATTLE) as PackedScene).instantiate()
	root.add_child(_battle)


func _process(_delta: float) -> bool:
	if not bool(_battle.get("is_built")):
		return false
	_frames += 1
	if _frames < 2:
		return false
	var view: MapView = _battle.get("_map_view")
	view.set_process(false)
	(view.get("_chunks") as ChunkManager).wait()
	_measure(view)
	return true


func _measure(view: MapView) -> void:
	var field := view.road_furniture()
	var planner: RoadFurniturePlanner = field.get("_planner")
	var town := field.town
	town.ready_points()
	var fresh := TownFurniture.new()
	for property in town.get_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var name: String = property["name"]
			if not name.ends_with("mutex") and name not in ["_cache", "keeps_standing"]:
				fresh.set(name, town.get(name))
	fresh.keeps_standing = town.keeps_standing
	var side := RoadFurnitureField.CHUNK_UNITS * MapScale.metres_per_unit
	var plan := func(chunk: Vector2i) -> Variant:
		return fresh.apply(planner, Rect2(Vector2(chunk) * side, Vector2.ONE * side))
	var chunks := _town_chunks(town.paving.ground, side)
	# The looks of the streets are made before either pass: they belong to the road layer.
	for chunk in chunks:
		var box := Rect2(Vector2(chunk) * side, Vector2.ONE * side).grow(200.0)
		for run in town.index.runs_in(box):
			town.paving.look(run)
	if OS.get_environment("TOWN_PLAN_PARTS") == "1":
		_time("segments", "cold", chunks, _segments_around.bind(fresh, side))
		_time("villages", "cold", chunks, _villages_around.bind(fresh, planner, side))
		_time("yards", "cold", chunks, _yards_around.bind(fresh, planner, side))
	if OS.get_environment("TOWN_PLAN_AHEAD") == "1":
		_run_ahead(view, fresh, planner, side)
	_time("furniture", "cold", chunks, plan)
	_time("furniture", "warm", chunks, plan)
	var drawn := view.town_fences()
	if drawn == null:
		return
	var old := drawn.fences
	var fences := _ahead_fences
	if fences == null:
		fences = _fresh_fences(fresh, planner, old)
	var lines := func(chunk: Vector2i) -> Variant:
		var rect := Rect2(Vector2(chunk) * side, Vector2.ONE * side)
		var out: Array = [fences.line_stretches(rect)]
		for span: TownSupply.Span in fences.spans_in(rect):
			out.append([span.a, span.b])
		return out
	var supply := func(chunk: Vector2i) -> Variant:
		return fences.supply_stretches(Rect2(Vector2(chunk) * side, Vector2.ONE * side))
	for pass_name: String in ["cold", "warm"]:
		_time("fences", pass_name, chunks, lines)
		_time("supply", pass_name, chunks, supply)


func _fresh_fences(
	town: TownFurniture, planner: RoadFurniturePlanner, old: TownFences
) -> TownFences:
	var fences := TownFences.make(town, planner, old.index, old.rules)
	fences.ground = old.ground
	fences.hedges = old.hedges
	return fences


## TownAhead over the whole map: its time, its longest job and the memory its results take.
func _run_ahead(
	view: MapView, town: TownFurniture, planner: RoadFurniturePlanner, side: float
) -> void:
	_ahead_fences = _fresh_fences(town, planner, view.town_fences().fences)
	var mpu := MapScale.metres_per_unit
	var area := (view.get("_lattice") as TerrainLattice).rect()
	var rect := Rect2(area.position * mpu, area.size * mpu)
	var ahead := TownAhead.new(town, planner, _ahead_fences, rect, side)
	var memory := OS.get_static_memory_usage()
	var began := Time.get_ticks_usec()
	var longest := 0
	var jobs := 0
	while not ahead.is_done():
		var started := Time.get_ticks_usec()
		ahead.process(rect.get_center(), true, false)
		longest = maxi(longest, Time.get_ticks_usec() - started)
		jobs += 1
	print(
		(
			"TOWN PLAN ahead: %d chunks in %.1f s, longest %.0f ms, %.1f MB"
			% [
				jobs,
				(Time.get_ticks_usec() - began) / 1e6,
				longest / 1000.0,
				(OS.get_static_memory_usage() - memory) / 1048576.0
			]
		)
	)


func _segments_around(chunk: Vector2i, town: TownFurniture, side: float) -> int:
	var box := Rect2(Vector2(chunk) * side, Vector2.ONE * side).grow(town.rules.road_reach_m * 2.0)
	var count := 0
	for run in town.index.runs_in(box):
		count += town.segments(run, town.paving.look(run)).size() + town.junctions(run).size()
	return count


func _villages_around(
	chunk: Vector2i, town: TownFurniture, planner: RoadFurniturePlanner, side: float
) -> Array:
	var out := []
	var box := Rect2(Vector2(chunk) * side, Vector2.ONE * side).grow(town.rules.village_reach_m)
	var settlements := town.paving.ground.settlements()
	for n in settlements.size():
		if (
			TownFurniturePlanner._is_village(settlements[n])
			and box.grow(32.0).has_point(settlements[n]["centre"])
		):
			out.append(town.village(planner, n))
	return out


func _yards_around(
	chunk: Vector2i, town: TownFurniture, planner: RoadFurniturePlanner, side: float
) -> Array:
	var out := []
	var cell := town.rules.bin_shelter_cell_m
	var box := Rect2(Vector2(chunk) * side, Vector2.ONE * side).grow(
		town.rules.margin_m + town.rules.yard_reach_m
	)
	var lo := Vector2i((box.position / cell).floor())
	var hi := Vector2i((box.end / cell).floor())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			out.append(town.yard(planner, Vector2i(x, y)))
	return out


## The chunks of `side` metres with a town zone, the ones nearest the middle of them all first.
func _town_chunks(ground: TownGround, side: float) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	var middle := Vector2.ZERO
	var area := ((_battle.get("_map_view") as MapView).get("_lattice") as TerrainLattice).rect()
	var mpu := MapScale.metres_per_unit
	var lo := Vector2i((area.position * mpu / side).floor())
	var hi := Vector2i((area.end * mpu / side).floor())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			if ground.zone_at((Vector2(x, y) + Vector2(0.5, 0.5)) * side) > 0:
				found.append(Vector2i(x, y))
				middle += Vector2(x, y)
	middle /= maxf(found.size(), 1.0)
	found.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool:
			var da := Vector2(a).distance_squared_to(middle)
			var db := Vector2(b).distance_squared_to(middle)
			return da < db or (da == db and a < b)
	)
	var most := OS.get_environment("TOWN_PLAN_CHUNKS")
	return found.slice(0, int(most) if most != "" else 200)


func _time(layer: String, pass_name: String, chunks: Array[Vector2i], plan: Callable) -> void:
	var total := 0.0
	var worst := 0.0
	var over := 0
	var hashes := PackedInt64Array()
	for chunk in chunks:
		var started := Time.get_ticks_usec()
		var made: Variant = plan.call(chunk)
		var ms := (Time.get_ticks_usec() - started) / 1000.0
		total += ms
		worst = maxf(worst, ms)
		over += int(ms > LIMIT_MS)
		hashes.append(var_to_bytes(made).hex_encode().hash())
	print(
		(
			"TOWN PLAN %-10s %-4s %d chunks  avg %6.1f ms  worst %6.1f ms  %d over %d ms  hash %d"
			% [
				layer,
				pass_name,
				chunks.size(),
				total / maxf(chunks.size(), 1.0),
				worst,
				over,
				int(LIMIT_MS),
				hash(hashes),
			]
		)
	)
