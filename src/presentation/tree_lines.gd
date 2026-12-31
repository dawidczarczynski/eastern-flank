class_name TreeLines
extends RefCounted
## The tree lines and hedgerows of the real-scale countryside (TASK-253b, ADR 0041): dense rows of
## trees with an uneven top along the hedge balks of the real parcels (TASK-215b,
## ParcelMap.hedge_lines), the OSM tree rows (TASK-199a, TreeFeatureSet) and the roadside lines
## (TreeFeatures.roadside_lines). This is the GDScript reference of the GPU placement
## (assets/shaders/tree_lines.gdshaderinc): TreeLineField draws the trees with it – the full trees
## in the forest's full-tree lists (tree_line_cells.glsl), the impostors from every slot of the map
## (tree_line_impostor.gdshader).
##
## The CPU does map data only, once per map (on the worker threads): it cuts every source line
## into the runs where a tree may stand (TreeFeatures.stands_at every spacing, at least SAMPLE_M –
## off forest, water, villages, the road and river carriageways, the shore; a hedge on its balk)
## and the runs into pieces of at most PIECE_SLOTS slots, and packs their vertices into two float
## textures (suwalki_battle: ~2.2 s of worker time at load, replacing the CPU hedge-tree and
## roadside plans of the chunks; the battle loads no slower). Nothing per tree: every
## tree is a pure function of (seed, slot, piece) – ScatterPolyline's polyline cells: slot k of a
## piece covers [k, k + 1) x the kind's spacing, its tree moves along the line by at most
## tree_line_jitter / 2 of a slot (no gap longer than 1.5 x the spacing), across it within the
## kind's width, and its species, size, uneven top (a value noise along the line), yaw and colour
## come from the slot's hash, as the forest fill's (ForestFill) do from a cell's.

## STREET and ORCHARD (TASK-274c, TownGreenRules): the trees on the green strips of the towns and
## the fruit trees of the allotments (TownGreen.take_streets).
## OLD_TREES, MIXED and THICKET (TASK-350): the belts between the fields of the open land
## (FieldBelts) and the old trees along its roads.
enum Kind { HEDGE, ROW, ROAD, STREET, ORCHARD, OLD_TREES, MIXED, THICKET }

const KIND_COUNT := 8
const POINT_SALT := 0x7A01
const VALUE_SALT := 0x7A02
const NOISE_SALT := 0x7A03
## unit() parts of the point hash.
const PART_ALONG := 0
const PART_ACROSS := 1
## unit() parts of the value hash.
const PART_SIZE := 0
const PART_HEIGHT := 1
const PART_SPECIES := 2
const PART_VARIANT := 3
const PART_YAW := 4
const PART_HUE := 5
const PART_VALUE := 6
const PART_SATURATION := 7
const PART_PHASE := 8
const PART_AUTUMN := 9
const PART_AUTUMN_HUE := 10
const PART_SPECK := 11
## The longest step (metres) of the stand test along a line.
const STEP_MAX_M := 7.0
const ROAD_COVER_SALT := 0x7A04
## Height jitter of a single tree on top of its size and the line's noise: 0.9 .. 1.1.
const HEIGHT_JITTER_MIN := 0.9
const HEIGHT_JITTER_SPAN := 0.2
## Slots per piece (a piece is one row of the compute window and PIECE_SLOTS impostor instances).
const PIECE_SLOTS := 64
const GONE_BITS := 16
## Sampling step (metres) of the stand test along a source line, and the shortest run kept.
const SAMPLE_M := 2.0
const MIN_RUN_M := 6.0
## Texels per row of the vertex and piece textures.
const TEXTURE_WIDTH := 1024
## The share of a piece's reach added to its bounds' height range (the lattice between vertices).
const BOUNDS_HEIGHT_MARGIN := 0.1
## TreeSpecies.all() indices of the three deciduous species a line grows.
const BIRCH := 2
const OAK := 3
const ALDER := 4

var seed_value := 0
## Every piece's vertices: x, z (world units), distance from the piece's first vertex, 0.
var vertices := PackedVector4Array()
## Per piece: first vertex, vertex count, Kind, slot count.
var pieces := PackedVector4Array()
## Per piece, its bounds for the shaders' piece-level culling: centre x, z (world units), a radius
## that holds every tree's foot (the vertices' reach, half the line width, the lattice heights'
## half range) and the lattice height midway (y of the centre).
var bounds := PackedVector4Array()
## Per piece the slots without a tree, a bit each, GONE_BITS a component (empty: none are missing).
## TASK-274c: a tree on a sidewalk goes alone; cutting its line would number the pieces anew and so
## roll every later tree of the map again.
var gone := PackedVector4Array()
## The runs (world units) and their kinds: the shrub masks paint them as hedges.
var runs: Array[PackedVector2Array] = []
var run_kinds := PackedInt32Array()
## Per Kind: slot spacing and line width (world units), size range
## (share of the species' real height), cumulative species shares (birch, birch + oak).
var spacing := PackedFloat32Array()
var width := PackedFloat32Array()
var size_min := PackedFloat32Array()
var size_max := PackedFloat32Array()
var birch := PackedFloat32Array()
var oak := PackedFloat32Array()
var jitter := PackedFloat32Array()
## Factor of the crown's width (the models are capped at tree_line_crown_m).
var crown := PackedFloat32Array()
## The uneven top: value noise wavelength (world units) and swing.
var noise_wavelength := 1.0
var noise_share := 0.0
var autumn := 0.0

## Callable(x, z) -> float: the drawn lattice height (the shader's heights texture).
var _lattice := Callable()


## Empty lines with the look's numbers (LookPreset.vegetation(), or `v`) and the drawn lattice
## height `lattice` (Callable(x, z) -> float).
func _init(seed_in: int = 0, lattice: Callable = Callable(), v: Dictionary = {}) -> void:
	seed_value = seed_in & 0xFFFFFFFF
	_lattice = lattice
	var values := v if not v.is_empty() else LookPreset.vegetation()
	var m := MapScale.metres_per_unit
	var town := TownGreenRules.active()
	var streets := town.street_shares
	spacing = _table(
		values["tree_line_spacing_m"],
		town.street_spacing_m,
		town.orchard_spacing_m,
		values["tree_belt_spacing_m"],
		1.0 / m
	)
	width = _table(
		values["tree_line_width_m"], 0.0, town.orchard_width_m, values["tree_belt_width_m"], 1.0 / m
	)
	size_min = _table(
		values["tree_line_size_min"],
		town.street_size.x,
		town.orchard_size.x,
		values["tree_belt_size_min"]
	)
	size_max = _table(
		values["tree_line_size_max"],
		town.street_size.y,
		town.orchard_size.y,
		values["tree_belt_size_max"]
	)
	birch = _table(values["tree_line_birch"], streets.x, 0.0, values["tree_belt_birch"])
	oak = _table(values["tree_line_oak"], streets.y, 1.0, values["tree_belt_oak"])
	var along := Vector3.ONE * float(values["tree_line_jitter"])
	jitter = _table(along, town.street_jitter, town.orchard_jitter, values["tree_belt_jitter"])
	crown = _table(Vector3.ONE, 1.0, 1.0, values["tree_belt_crown"])
	noise_wavelength = float(values["tree_line_noise_m"]) / m
	noise_share = float(values["tree_line_noise_share"])
	autumn = LookPreset.autumn_share()


## A per-kind table: the three kinds of the open country (LookPreset), street and orchard, the
## three belts of the open land.
static func _table(
	open: Vector3, street: float, orchard: float, belt: Vector3, factor := 1.0
) -> PackedFloat32Array:
	var out := PackedFloat32Array([open.x, open.y, open.z, street, orchard, belt.x, belt.y, belt.z])
	for k in out.size():
		out[k] *= factor
	return out


## Whether bushes grow under the lines of `kind`: not in the towns, not under old trees apart.
static func has_bushes(kind: int) -> bool:
	return kind < Kind.STREET or kind == Kind.MIXED or kind == Kind.THICKET


static func largest(table: PackedFloat32Array) -> float:
	var most := table[0]
	for value in table:
		most = maxf(most, value)
	return most


## The tree lines of a map (null on any other): the hedges of `parcels`, the
## rows of `features` (may be null) and the roadside lines of `grid`'s roads, cut to the runs where
## a tree may stand inside `rect` (world units). `lattice`: Callable(x, z) -> the drawn lattice
## height. `threads`: the source lines are cut on the worker threads (the planners' caches must be
## filled, as MapView.build does before; the result is the same in any order). `cells`
## (TASK-275o): the stand test asks the ribbon questions through RibbonNearCells – the same answers
## as the clearance index's whole tile lists (false: the reference path of the tests); at Suwalki
## 47:45 those scans were ~85 % of the cut (~8 of 9.4 s single-threaded). Measured on
## suwalki_battle: ~1660 hedge lines, 3.3 km of OSM rows and the roads, ~1500 pieces.
## `Cut.new(...)` with the same arguments starts the same work and lets the caller wait without
## blocking (MapView yields frames meanwhile).
static func build(
	grid: HexGrid,
	surface: TerrainSurface,
	seed_in: int,
	rect: Rect2,
	parcels: ParcelMap,
	look: CoverLook,
	features: TreeFeatureSet,
	lattice: Callable,
	threads := false,
	cells := true
) -> TreeLines:
	return (
		Cut
		. new(grid, surface, seed_in, rect, parcels, look, features, lattice, threads, cells)
		. result()
	)


## One cut of the tree lines (TreeLines.build): started at once, on the pool with `threads`, in two
## steps – the ribbon cells beside the roadside lines of every road, then the source lines – so
## `poll` (main thread) can start the second step and tell when all is done without blocking.
## `result` waits for whatever is left and lists the runs in source order.
class Cut:
	extends RefCounted
	var lines: TreeLines
	var _threads: bool
	var _ctx: RefCounted
	var _m: float
	var _grid: HexGrid
	var _area_m: Rect2
	var _parcels: ParcelMap
	var _sources: Array[PackedVector2Array] = []
	var _kinds := PackedInt32Array()
	## The first sources, which stand on a balk, and the look of the open land (null: other maps).
	var _hedges := 0
	var _settings: RealParcelLook
	## The farmsteads (TASK-350; null: none) and the lines of each.
	var _farms: FarmGreen
	var _farm_lines: Array = []
	var _roads: Array[PackedVector2Array] = []
	var _roadside: Array = []
	var _near: Array = [null]
	var _cut: Array = []
	var _cells_task := -1
	var _side_group := -1
	var _cut_group := -1
	var _step := 0
	var _done := false

	func _init(  # gdlint: ignore=function-arguments-number
		grid: HexGrid,
		surface: TerrainSurface,
		seed_in: int,
		rect: Rect2,
		parcels: ParcelMap,
		look: CoverLook,
		features: TreeFeatureSet,
		lattice: Callable,
		threads: bool,
		cells: bool,
		footprints: BuildingFootprints = null
	) -> void:
		lines = TreeLines.new(seed_in, lattice)
		_threads = threads
		_grid = grid
		_parcels = parcels
		_ctx = TreeFeatures.context(grid, surface, seed_in, rect, parcels, look)
		_m = MapScale.metres_per_unit
		_area_m = Rect2(rect.position * _m, rect.size * _m)
		# Every source line (metres) with its kind, in a fixed order: hedges, rows, roadsides.
		if parcels != null:
			var belts := parcels.real.belts if parcels.real != null else null
			if belts != null:
				_sources.append_array(belts.trees)
				_kinds.append_array(belts.tree_kinds)
				_settings = parcels.real.settings
			else:
				for line in parcels.hedge_lines():
					_sources.append(line)
					_kinds.append(Kind.HEDGE)
			_hedges = _sources.size()
		if _settings != null and footprints != null and _settings.farm_distance_m > 0.0:
			_farms = FarmGreen.new(footprints, _settings, seed_in, _area_m)
			_farm_lines.resize(_farms.count())
		if features != null:
			for i in features.rows.size():
				if features.row_bounds[i].grow(SAMPLE_M).intersects(_area_m):
					_sources.append(features.rows[i])
					_kinds.append(Kind.ROW)
		var near := _near
		var make_cells := func() -> void: pass
		if FeatureRibbonPlanner.has_features(grid):
			# The plans are taken here (main thread): the workers only read them.
			_roads = FeatureRibbonPlanner.lines(grid, FeatureRibbonPlanner.Kind.ROAD)
			if cells:
				var plans := FeatureRibbonPlanner.index_plans(grid)
				make_cells = func() -> void: near[0] = TreeFeatures.near_cells(grid, plans)
		_roadside.resize(_roads.size())
		if not threads:
			make_cells.call()
			for j in _roads.size():
				_roadside_of(j)
			_start_cut()
			return
		_cells_task = WorkerThreadPool.add_task(
			LoadJobs.wrap(make_cells, "Tree lines cells"), true, "Tree lines"
		)
		if _roads.size() > 0:
			_side_group = WorkerThreadPool.add_group_task(
				LoadJobs.wrap_group(_roadside_of, _roads.size(), "Tree lines roadside"),
				_roads.size(),
				-1,
				true,
				"Tree lines"
			)
		_step = 1

	## True when the cut is done (main thread; starts the second step once the first is done).
	func poll() -> bool:
		if _step == 1:
			if not WorkerThreadPool.is_task_completed(_cells_task):
				return false
			if _side_group >= 0 and not WorkerThreadPool.is_group_task_completed(_side_group):
				return false
			_finish_first()
		if _step == 2:
			return WorkerThreadPool.is_group_task_completed(_cut_group)
		return true

	## The lines (waits for the cut; the runs are listed once).
	func result() -> TreeLines:
		if _step == 1:
			_finish_first()
		if _step == 2:
			WorkerThreadPool.wait_for_group_task_completion(_cut_group)
			_step = 0
		if not _done:
			_done = true
			for n in _sources.size():
				lines.add_runs(_cut[n], _kinds[n] as Kind)
			for made: Array in _farm_lines:
				for entry: Array in made:
					lines.add_runs(entry[0], entry[1])
		return lines

	func _finish_first() -> void:
		WorkerThreadPool.wait_for_task_completion(_cells_task)
		if _side_group >= 0:
			WorkerThreadPool.wait_for_group_task_completion(_side_group)
		_step = 0
		_start_cut()

	func _roadside_of(j: int) -> void:
		var to_m := Transform2D.IDENTITY.scaled(Vector2(_m, _m))
		_roadside[j] = (
			TreeFeatures.roadside_lines(
				to_m * _roads[j], j, TreeFeatures.roadside_extra_m(_grid, j)
			)
			if TreeFeatures.roadside_allowed(_grid, j)
			else []
		)

	## The roadside lines in road order after the other sources, then the cut of every source.
	func _start_cut() -> void:
		TreeFeatures.use_cells(_ctx, _near[0])
		for j in _roads.size():
			for i: int in _roadside[j].size():
				var kind := _road_kind(j, i)
				if kind >= 0:
					_sources.append(_roadside[j][i])
					_kinds.append(kind)
		_cut.resize(_sources.size())
		var count := _sources.size() + _farm_lines.size()
		if _threads and count > 1:
			_cut_group = WorkerThreadPool.add_group_task(
				LoadJobs.wrap_group(_cut_one, count, "Tree lines"), count, -1, true, "Tree lines"
			)
			_step = 2
		else:
			for n in count:
				_cut_one(n)

	## The kind of piece `i` of the roadside lines of road `j` (-1: no trees): on the open land
	## some stretches carry old trees and some none (RealParcelLook, TASK-350).
	func _road_kind(j: int, i: int) -> int:
		if _settings == null:
			return Kind.ROAD
		var roll := FieldParcels.unit_hash(j, i, lines.seed_value, ROAD_COVER_SALT)
		if roll < _settings.road_old_share:
			return Kind.OLD_TREES
		return -1 if roll >= 1.0 - _settings.road_bare_share else Kind.ROAD

	func _cut_one(n: int) -> void:
		if n >= _sources.size():
			_cut_farm(n - _sources.size())
			return
		var step := clampf(lines.spacing[_kinds[n]] * _m, SAMPLE_M, STEP_MAX_M)
		var allowed := _hedge_ok if n < _hedges else _open_ok
		_cut[n] = TreeLines.runs_of(_sources[n], allowed, step)

	func _cut_farm(n: int) -> void:
		var made: Array = []
		for entry: Array in _farms.lines_of(n, _yard_ok):
			var kind: int = entry[1]
			var allowed := func(p: Vector2) -> bool: return _farms.has_room(p, kind) and _yard_ok(p)
			made.append([TreeLines.runs_of(entry[0], allowed), kind])
		_farm_lines[n] = made

	## Beside a farmhouse: open or built-up ground, no crop.
	func _yard_ok(p: Vector2) -> bool:
		if not _area_m.has_point(p):
			return false
		var kind := _parcels.kind_at_metres(p.x, p.y)
		return (
			(kind == FieldParcels.Kind.NONE or kind == FieldParcels.Kind.MEADOW)
			and TreeFeatures.stands_by_house(_ctx, p)
		)

	func _hedge_ok(p: Vector2) -> bool:
		return (
			_area_m.has_point(p)
			and _parcels.kind_at_metres(p.x, p.y) == FieldParcels.Kind.BALK
			and TreeFeatures.stands_at(_ctx, p, true)
		)

	func _open_ok(p: Vector2) -> bool:
		return _area_m.has_point(p) and TreeFeatures.stands_at(_ctx, p, false)


## The runs of `line` (metres) where `allowed` (Callable(Vector2 metres) -> bool) holds at every
## sample `step` metres apart (and at the end): each run from its first to its last allowed sample
## through the line's vertices between them; runs shorter than MIN_RUN_M are left out.
static func runs_of(
	line: PackedVector2Array, allowed: Callable, step := SAMPLE_M
) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	if line.size() < 2:
		return result
	var along := ScatterPolyline.cumulative(line)
	var total := along[along.size() - 1]
	if total <= 0.0:
		return result
	var packed := ScatterPolyline.packed(line)
	var count := ceili(total / step)
	var start := -1.0
	var last := -1.0
	for n in count + 1:
		var t := minf(n * step, total)
		var at := ScatterPolyline.point_at(packed, t)
		if allowed.call(Vector2(at.x, at.y)):
			if start < 0.0:
				start = t
			last = t
		elif start >= 0.0:
			_add_run(result, line, along, start, last)
			start = -1.0
	if start >= 0.0:
		_add_run(result, line, along, start, last)
	return result


static func _add_run(
	result: Array[PackedVector2Array],
	line: PackedVector2Array,
	along: PackedFloat32Array,
	t0: float,
	t1: float
) -> void:
	if t1 - t0 < MIN_RUN_M:
		return
	result.append(sub_line(line, along, t0, t1))


## The part of `line` (cumulative distances `along`) from distance t0 to t1: the point at t0, the
## vertices strictly between, the point at t1.
static func sub_line(
	line: PackedVector2Array, along: PackedFloat32Array, t0: float, t1: float
) -> PackedVector2Array:
	var packed := PackedVector4Array()
	for n in line.size():
		packed.append(Vector4(line[n].x, line[n].y, along[n], 0.0))
	var a := ScatterPolyline.point_at(packed, t0)
	var result := PackedVector2Array([Vector2(a.x, a.y)])
	for n in line.size():
		if along[n] > t0 and along[n] < t1:
			result.append(line[n])
	var b := ScatterPolyline.point_at(packed, t1)
	result.append(Vector2(b.x, b.y))
	return result


## Adds runs (metres) of `kind`: world units, cut into pieces of at most PIECE_SLOTS slots.
func add_runs(list: Array[PackedVector2Array], kind: Kind) -> void:
	var to_units := 1.0 / MapScale.metres_per_unit
	var step: float = spacing[kind]
	for run_m in list:
		var run := PackedVector2Array()
		for p in run_m:
			run.append(p * to_units)
		runs.append(run)
		run_kinds.append(kind)
		var along := ScatterPolyline.cumulative(run)
		var total := along[along.size() - 1]
		var piece_length := PIECE_SLOTS * step
		var t0 := 0.0
		while t0 < total - 1.0e-9:
			var t1 := minf(total, t0 + piece_length)
			var part := sub_line(run, along, t0, t1)
			var first := vertices.size()
			var part_along := ScatterPolyline.cumulative(part)
			for n in part.size():
				vertices.append(Vector4(part[n].x, part[n].y, part_along[n], 0.0))
			var slots := mini(PIECE_SLOTS, ceili((t1 - t0) / step))
			pieces.append(Vector4(first, part.size(), kind, slots))
			bounds.append(_bounds_of(part, width[kind] * 0.5))
			t0 = t1


## The bounds texel of a piece's vertices `part` (world units): see `bounds`. The lattice between
## two vertices may rise a little above both: one height_margin share of the span is added.
func _bounds_of(part: PackedVector2Array, half_width: float) -> Vector4:
	var lo := part[0]
	var hi := part[0]
	var y_lo := INF
	var y_hi := -INF
	for p in part:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	for n in part.size():
		var y: float = _lattice.call(part[n].x, part[n].y) if _lattice.is_valid() else 0.0
		y_lo = minf(y_lo, y)
		y_hi = maxf(y_hi, y)
	var centre := (lo + hi) * 0.5
	var reach := 0.0
	for p in part:
		reach = maxf(reach, p.distance_to(centre))
	var half_y := (y_hi - y_lo) * 0.5 + BOUNDS_HEIGHT_MARGIN * reach
	return Vector4(centre.x, centre.y, reach + half_width + half_y, (y_lo + y_hi) * 0.5)


func piece_count() -> int:
	return pieces.size()


## Slots of every piece (the impostor instances and the compute window: pieces x PIECE_SLOTS).
func slot_capacity() -> int:
	return pieces.size() * PIECE_SLOTS


## The vertices of piece `piece` (ScatterPolyline.packed format).
func piece_line(piece: int) -> PackedVector4Array:
	var entry := pieces[piece]
	return vertices.slice(int(entry.x), int(entry.x) + int(entry.y))


## The point (x, z, world units) of slot `slot` of piece `piece` and its Kind (z, -1: none): the
## slot's place along the piece, moved across by the point hash. Twin of tree_line_point.
func slot_point(piece: int, slot: int) -> Vector3:
	var entry := pieces[piece]
	var kind := int(entry.z)
	if slot >= int(entry.w) or is_gone(piece, slot):
		return Vector3(0.0, 0.0, -1.0)
	var step: float = spacing[kind]
	var h := VegetationHash.cell_hash(seed_value, Vector2i(slot, piece), POINT_SALT)
	var s := (float(slot) + 0.5 + jitter[kind] * (VegetationHash.unit(h, PART_ALONG) - 0.5)) * step
	var line := piece_line(piece)
	if s > line[line.size() - 1].z:
		return Vector3(0.0, 0.0, -1.0)
	var at := ScatterPolyline.point_at(line, s)
	var offset: float = (VegetationHash.unit(h, PART_ACROSS) - 0.5) * width[kind]
	return Vector3(at.x + at.w * offset, at.y - at.z * offset, kind)


## The tree of slot `slot` of piece `piece`, {} when the slot holds none: {piece, slot, kind,
## position (world, y: lattice height), species (TreeSpecies.all() index), variant, scale (crown
## size share), height_scale (height share, with the uneven top), yaw, custom (hue, value,
## saturation, phase: the forest's INSTANCE_CUSTOM), speck (the size floor's own roll)}. Twin of
## tree_line_tree.
func slot_tree(piece: int, slot: int) -> Dictionary:
	var at := slot_point(piece, slot)
	if at.z < 0.0:
		return {}
	var kind := int(at.z)
	var p := Vector2(at.x, at.y)
	var ground: float = _lattice.call(p.x, p.y) if _lattice.is_valid() else 0.0
	# Off the buildings (TASK-195b).
	if ground < ScatterPlanner.MIN_TREE_GROUND or BuildingMask.blocks(p.x, p.y):
		return {}
	var h := VegetationHash.cell_hash(seed_value, Vector2i(slot, piece), VALUE_SALT)
	var roll := VegetationHash.unit(h, PART_SPECIES)
	var species := ALDER
	if roll < birch[kind]:
		species = BIRCH
	elif roll < oak[kind]:
		species = OAK
	var variant := mini(
		int(VegetationHash.unit(h, PART_VARIANT) * TreeMeshes.VARIANTS), TreeMeshes.VARIANTS - 1
	)
	var size := lerpf(size_min[kind], size_max[kind], VegetationHash.unit(h, PART_SIZE))
	var top := uneven_top(p)
	var height := (
		size * top * (HEIGHT_JITTER_MIN + HEIGHT_JITTER_SPAN * VegetationHash.unit(h, PART_HEIGHT))
	)
	var hue := (VegetationHash.unit(h, PART_HUE) * 2.0 - 1.0) * TreeSpecies.HUE_SHIFT
	if VegetationHash.unit(h, PART_AUTUMN) < autumn:
		hue = lerpf(
			TreeSpecies.AUTUMN_HUE_MIN,
			TreeSpecies.AUTUMN_HUE_MAX,
			VegetationHash.unit(h, PART_AUTUMN_HUE)
		)
	var custom := Color(
		hue,
		lerpf(TreeSpecies.VALUE_MIN, TreeSpecies.VALUE_MAX, VegetationHash.unit(h, PART_VALUE)),
		lerpf(
			TreeSpecies.SATURATION_MIN,
			TreeSpecies.SATURATION_MAX,
			VegetationHash.unit(h, PART_SATURATION)
		),
		VegetationHash.unit(h, PART_PHASE)
	)
	return {
		"piece": piece,
		"slot": slot,
		"kind": kind,
		"position": Vector3(p.x, ground, p.y),
		"species": species,
		"variant": variant,
		"scale": size * crown[kind],
		"height_scale": height,
		"yaw": VegetationHash.unit(h, PART_YAW) * TAU,
		"custom": custom,
		"speck": VegetationHash.unit(h, PART_SPECK),
	}


## The uneven top at `p` (world XZ): 1 +- noise_share by a value noise of noise_wavelength.
func uneven_top(p: Vector2) -> float:
	var n := VegetationHash.value_noise(seed_value, p.x, p.y, noise_wavelength, NOISE_SALT)
	return 1.0 + noise_share * (2.0 * n - 1.0)


## The `gone` entry of a piece: the slots whose tree stands where `blocked` (Callable(x, z) -> bool,
## world units) holds. Any thread.
func gone_of(piece: int, blocked: Callable) -> Vector4:
	var out := Vector4.ZERO
	for slot in int(pieces[piece].w):
		var at := slot_point(piece, slot)
		if at.z >= 0.0 and blocked.call(at.x, at.y):
			@warning_ignore("integer_division")
			out[slot / GONE_BITS] += float(1 << (slot % GONE_BITS))
	return out


func is_gone(piece: int, slot: int) -> bool:
	if piece >= gone.size():
		return false
	@warning_ignore("integer_division")
	return int(gone[piece][slot / GONE_BITS]) >> (slot % GONE_BITS) & 1 != 0


## Every tree of piece `piece` in slot order (tests, the CPU reference).
func piece_trees(piece: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for slot in int(pieces[piece].w):
		var tree := slot_tree(piece, slot)
		if not tree.is_empty():
			result.append(tree)
	return result


## The most slots (centres) of any disk of `radius` (world units) over the map: an upper bound
## from the slots per square of `radius` summed over 3 x 3 squares. Sizes the full-tree lists.
func max_slots_within(radius: float) -> int:
	var buckets := {}
	for piece in pieces.size():
		var line := piece_line(piece)
		var step: float = spacing[int(pieces[piece].z)]
		for slot in int(pieces[piece].w):
			var at := ScatterPolyline.point_at(line, (slot + 0.5) * step)
			var key := Vector2i(floori(at.x / radius), floori(at.y / radius))
			buckets[key] = int(buckets.get(key, 0)) + 1
	var most := 0
	for key: Vector2i in buckets:
		var sum := 0
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				sum += int(buckets.get(key + Vector2i(dx, dz), 0))
		most = maxi(most, sum)
	return most


## The vertices as an RGBA float texture, TEXTURE_WIDTH texels a row (texel n at (n % width,
## n / width)).
func vertex_image() -> Image:
	return _image(vertices)


## The pieces as an RGBA float texture: texel n the piece (first vertex, vertex count, kind, slot
## count), texel piece_count() + n its bounds, texel 2 piece_count() + n its `gone`.
func piece_image() -> Image:
	var both := pieces.duplicate()
	both.append_array(bounds)
	var missing := gone.duplicate()
	missing.resize(pieces.size())
	both.append_array(missing)
	return _image(both)


static func _image(values: PackedVector4Array) -> Image:
	var rows := maxi(1, ceili(float(values.size()) / TEXTURE_WIDTH))
	var data := PackedFloat32Array()
	data.resize(rows * TEXTURE_WIDTH * 4)
	for n in values.size():
		var v := values[n]
		data[n * 4] = v.x
		data[n * 4 + 1] = v.y
		data[n * 4 + 2] = v.z
		data[n * 4 + 3] = v.w
	return Image.create_from_data(
		TEXTURE_WIDTH, rows, false, Image.FORMAT_RGBAF, data.to_byte_array()
	)


## The model-to-world scale of a line tree of `species` / `variant` at scale 1 (x: width, y:
## height): its real height (VisualScale.tree_size), the crown at most `crown` world units wide;
## `lite`: of the species' lite mesh (variant 0's shape) to the same size (ForestField._lite_scale).
static func model_scale(species: StringName, variant: int, crown: float, lite := false) -> Vector2:
	var size := VisualScale.tree_size(species, variant)
	var model := TreeField.model_size(species, variant)
	var natural := maxf(model.x, model.z) * size
	var narrow := clampf(crown / maxf(natural, 1.0e-6), 0.2, 1.0)
	var result := Vector2(size * narrow, size)
	if lite:
		var own := TreeField.model_size(species, variant)
		var lite_model := TreeField.model_size(species, 0)
		result = Vector2(
			result.x * maxf(own.x, own.z) / maxf(maxf(lite_model.x, lite_model.z), 1.0e-6),
			result.y * own.y / maxf(lite_model.y, 1.0e-6)
		)
	return result


## The shader inputs of the lines (tree_lines.gdshaderinc) on `material`: seed, tables, textures.
func bind(material: ShaderMaterial) -> void:
	material.set_shader_parameter(&"line_seed", seed_value)
	material.set_shader_parameter(&"line_piece_count", pieces.size())
	material.set_shader_parameter(&"line_spacing", _rows(spacing))
	material.set_shader_parameter(&"line_width", _rows(width))
	material.set_shader_parameter(&"line_size_min", _rows(size_min))
	material.set_shader_parameter(&"line_size_max", _rows(size_max))
	material.set_shader_parameter(&"line_birch", _rows(birch))
	material.set_shader_parameter(&"line_oak", _rows(oak))
	material.set_shader_parameter(&"line_jitter", _rows(jitter))
	material.set_shader_parameter(&"line_crown", _rows(crown))
	material.set_shader_parameter(&"line_noise_wavelength", noise_wavelength)
	material.set_shader_parameter(&"line_noise_share", noise_share)
	material.set_shader_parameter(&"line_autumn", autumn)
	material.set_shader_parameter(&"line_min_ground", ScatterPlanner.MIN_TREE_GROUND)
	material.set_shader_parameter(&"line_vertices", ImageTexture.create_from_image(vertex_image()))
	material.set_shader_parameter(&"line_pieces", ImageTexture.create_from_image(piece_image()))


## A per-kind table as the shader's two vec4.
static func _rows(table: PackedFloat32Array) -> PackedVector4Array:
	var out := PackedVector4Array([Vector4.ZERO, Vector4.ZERO])
	for k in table.size():
		var row := out[k >> 2]
		row[k & 3] = table[k]
		out[k >> 2] = row
	return out
