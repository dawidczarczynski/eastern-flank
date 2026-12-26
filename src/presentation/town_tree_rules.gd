class_name TownTreeRules
extends RefCounted
## Where the trees of the towns stand (TASK-274c): the GDScript reference of the town pass of
## AreaTreeField (assets/shaders/town_trees.gdshaderinc). One candidate per cell of a jittered grid
## of TownGreenRules.tree_cell_m, a pure function of (seed, cell) and the byte maps of TownGreenMap:
## the habitat of its ground gives the chance, the height in metres and the species, the keep-off
## level the distance from footprints and paving. In the clumped habitats only the half of the land
## where a value noise is high carries trees, twice as dense. Trees stand on ground without a town
## class only inside a park or cemetery polygon and off the forest (which has its own).
## Cosmetic only; any order of the cells gives the same trees.

const POINT_SALT := 0x7C01
const VALUE_SALT := 0x7C02
const CLUMP_SALT := 0x7C03
const JITTER := 0.8
## unit() parts of the value hash; those from PART_VARIANT on are AreaTreeRules'.
const PART_CHANCE := 0
const PART_HEIGHT := 1
const PART_WIDTH := 2
const PART_SPECIES := 3
const CLUMP_FROM := 0.5
## Crown width against the species' own shape: min and span.
const WIDTH_MIN := 0.85
const WIDTH_SPAN := 0.3
const FIELDS: Array = [
	[&"town_pass", "bool"],
	[&"town_seed", "uint"],
	[&"town_tree_cell", "float"],
	[&"town_clump_wave", "float"],
	[&"town_tree_chance", "float", 6],
	[&"town_tree_clumps", "int", 6],
	[&"town_tree_height", "vec2", 6],
	[&"town_tree_shares", "vec4", 6],
	[&"town_species_m", "float", 5],
	[&"town_tree_hard", "float"],
]

var green: TownGreenMap
## Side of a cell, world units.
var spacing := 1.0
var _seed := 0
var _open: AreaTreeRules
var _lattice := Callable()
var _chance := PackedFloat32Array()


## `open`: the trees of the open country over the same map (its masks, parcels); `lattice`:
## Callable(x, z) -> float.
func _init(map: TownGreenMap, open: AreaTreeRules, lattice: Callable, seed_value: int) -> void:
	green = map
	_open = open
	_lattice = lattice
	_seed = seed_value & 0xFFFFFFFF
	var rules := map.rules
	spacing = rules.tree_cell_m / map.ground.metres_per_unit
	for k in TownGreenRules.Habitat.size():
		var chance := TownGreenRules.chance(rules.trees_by_habitat[k], rules.tree_cell_m)
		_chance.append(chance * (2.0 if rules.clumps_by_habitat[k] != 0 else 1.0))


func point(cell: Vector2i) -> Vector2:
	return VegetationHash.point(
		VegetationHash.cell_hash(_seed, cell, POINT_SALT), cell, spacing, JITTER
	)


## The trees whose point lies in `rect` (world units, end exclusive), in cell order.
func plan_rect(rect: Rect2) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var first := Vector2i((rect.position / spacing).floor()) - Vector2i.ONE
	var last := Vector2i((rect.end / spacing).ceil())
	for j in range(first.y, last.y + 1):
		for i in range(first.x, last.x + 1):
			if rect.has_point(point(Vector2i(i, j))):
				var tree := cell_tree(Vector2i(i, j))
				if not tree.is_empty():
					result.append(tree)
	return result


## TownGreenRules.Habitat whose tree stands at `p` by the maps, for the cell's value hash `h`.
func _habitat_at(p: Vector2, h: int) -> int:
	var at := green.cell_of(p)
	if at < 0:
		return 0
	var ground := green.ground_class(at)
	var habitat := green.habitat(at)
	if VegetationHash.unit(h, PART_CHANCE) >= _chance[habitat]:
		return 0
	var least := TownGreenRules.Keep.TREES
	if habitat == TownGreenRules.Habitat.ESTATE:
		least = TownGreenRules.Keep.ESTATE
	if green.keep(at) >= least:
		return 0
	if green.rules.clumps_by_habitat[habitat] != 0:
		var wave := green.rules.clump_wave_m / green.ground.metres_per_unit
		if VegetationHash.value_noise(_seed, p.x, p.y, wave, CLUMP_SALT) < CLUMP_FROM:
			return 0
	return 0 if _between_hard(p) or (ground == 0 and _taken(p)) else habitat


## Whether the open country keeps `p` (off the town's ground classes): a mask or the forest.
func _taken(p: Vector2) -> bool:
	return _open.masks.texel_byte(p.x, p.y) == AreaTreeRules.KEEP_OFF or _open.is_forest(p)


## Whether hard ground lies within TownGreenRules.tree_hard_m of `p` on two opposite sides.
func _between_hard(p: Vector2) -> bool:
	var reach := green.rules.tree_hard_m / green.ground.metres_per_unit
	if reach <= 0.0:
		return false
	for way: Vector2 in [Vector2(1, 0), Vector2(0, 1), Vector2(0.7, 0.7), Vector2(0.7, -0.7)]:
		if _hard(p + way * reach) and _hard(p - way * reach):
			return true
	return false


func _hard(p: Vector2) -> bool:
	var at := green.cell_of(p)
	var ground := green.ground_class(at) if at >= 0 else 0
	return ground >= TownGreenMap.HARD_FIRST and ground <= TownGreenMap.HARD_LAST


## The tree of a cell as AreaTreeRules.cell_tree gives it (kind OPEN, with "habitat"); {} without.
func cell_tree(cell: Vector2i) -> Dictionary:
	var p := point(cell)
	if not _open.masks.area.has_point(p):
		return {}
	var h := VegetationHash.cell_hash(_seed, cell, VALUE_SALT)
	var habitat := _habitat_at(p, h)
	if habitat == 0 or green.by_field(p, _open.parcel_blocks) or BuildingMask.blocks(p.x, p.y):
		return {}
	var y: float = _lattice.call(p.x, p.y)
	if y < AreaTreeRules.MIN_GROUND:
		return {}
	var species := species_of(
		green.rules.tree_shares_by_habitat[habitat], VegetationHash.unit(h, PART_SPECIES)
	)
	var limits := green.rules.tree_height_by_habitat[habitat]
	var tall := (
		lerpf(limits.x, limits.y, VegetationHash.unit(h, PART_HEIGHT))
		/ VegetationRanges.species_height_m(TreeSpecies.all()[species])
	)
	var variant := int(VegetationHash.unit(h, AreaTreeRules.PART_VARIANT) * TreeMeshes.VARIANTS)
	return {
		"cell": cell,
		"position": Vector3(p.x, y, p.y),
		"kind": AreaTreeRules.Kind.OPEN,
		"habitat": habitat,
		"species": species,
		"variant": mini(variant, TreeMeshes.VARIANTS - 1),
		"scale": tall * (WIDTH_MIN + WIDTH_SPAN * VegetationHash.unit(h, PART_WIDTH)),
		"height_scale": tall,
		"yaw": VegetationHash.unit(h, AreaTreeRules.PART_YAW) * TAU,
		"phase": VegetationHash.unit(h, AreaTreeRules.PART_PHASE),
	}


## TreeSpecies.all() index for the cumulative `shares` (birch, oak, alder, spruce; the rest pine).
static func species_of(shares: Vector4, roll: float) -> int:
	if roll < shares.x:
		return 2
	if roll < shares.y:
		return 3
	if roll < shares.z:
		return 4
	return 1 if roll < shares.w else 0


## The values of FIELDS.
func values() -> Dictionary:
	var heights := PackedFloat32Array()
	for species in TreeSpecies.all():
		heights.append(VegetationRanges.species_height_m(species))
	var rules := green.rules
	return {
		&"town_seed": _seed,
		&"town_tree_cell": spacing,
		&"town_clump_wave": rules.clump_wave_m / green.ground.metres_per_unit,
		&"town_tree_chance": _chance,
		&"town_tree_clumps": rules.clumps_by_habitat,
		&"town_tree_height": rules.tree_height_by_habitat,
		&"town_tree_shares": rules.tree_shares_by_habitat,
		&"town_species_m": heights,
		&"town_tree_hard": rules.tree_hard_m / green.ground.metres_per_unit,
	}


## The most trees a disk of `radius` (world units) may hold per species: its densest habitat all
## over it.
static func species_capacity(rules: TownGreenRules, radius: float) -> PackedFloat32Array:
	var hectares := PI * pow(radius * MapScale.metres_per_unit, 2.0) / 10000.0
	var out := PackedFloat32Array()
	out.resize(TreeSpecies.all().size())
	for k in TownGreenRules.Habitat.size():
		var shares := rules.tree_shares_by_habitat[k]
		var dense := rules.trees_by_habitat[k] * (2.0 if rules.clumps_by_habitat[k] != 0 else 1.0)
		var parts := [
			1.0 - shares.w, shares.w - shares.z, shares.x, shares.y - shares.x, shares.z - shares.y
		]
		for s in parts.size():
			out[s] = maxf(out[s], dense * hectares * parts[s])
	return out


## The most trees of the whole map.
func total_bound() -> float:
	var total := 0.0
	var cells := green.habitat_bound()
	for k in cells.size():
		total += (
			cells[k]
			* TownGreenMap.CELL_M
			* TownGreenMap.CELL_M
			/ 10000.0
			* (green.rules.trees_by_habitat[k])
		)
	return total
