class_name SceneParts
extends Node3D
## What stands on and in front of the battle look's buildings (TASK-317d, SceneBuildings): parapets,
## stair and lift houses, vents, chimneys and aerials on the roofs, balconies, canopies, steps,
## gutters and the paved strip along the walls. Everything is a unit box placed per instance
## (scene_parts.gdshader), the balconies of a column one instance of a six-storey stack whose
## surplus storeys the vertex shader folds away (scene_balcony.gdshader). One chunk layer of
## LOD0-sized tiles, planned on the workers like the building meshes; a tile is at most three
## draws: large things (parapets, roof houses), small ones (hidden with their tile beyond
## `small_reach_m`) and balconies. Every instance ends at its own distance. The footprints and
## heights of the map stay as they are: parts only add to them.

## Materials of the boxes (scene_parts.gdshader).
enum Kind { PARAPET, HOUSE, CHIMNEY, METAL, CONCRETE, PAVING }

const LAYER := &"building_parts"
const PART_BUILDINGS := 16
const FLOATS := 20
const STACK := 6
const SLAB_M := 0.15
const RAIL_M := 1.05
const SALT := 70
const SHADER := preload("res://assets/shaders/scene_parts.gdshader")
const BALCONY_SHADER := preload("res://assets/shaders/scene_balcony.gdshader")
const WARM_UP_BOUNDS := 100000.0

static var _box: ArrayMesh
static var _stack: ArrayMesh
static var _homes: ArrayMesh
## The wear masks of the running battle (a WeakRef: freed with its last material).
static var _wear: WeakRef

var _look: SceneBuildings
var _meshes: BuildingMeshes
var _set: BuildingSet
var _defaults := BuildingDefaults.shipped()
var _material: ShaderMaterial
var _balcony_material: ShaderMaterial
## How far the things on the balconies are drawn (world units; 0: none).
var _home_reach := 0.0
var _nodes := {}
var _warm_up: Array[Node] = []


## The boxes of one part plan: `large` and `small` instance rows, `stacks` the balconies.
class Rows:
	extends RefCounted
	var large := PackedFloat32Array()
	var small := PackedFloat32Array()
	var stacks := PackedFloat32Array()
	var corner := Vector2.ZERO
	var u := 1.0
	var base := 0.0
	var seed := 0.0

	## A box: `at` the middle of its foot (metres, `y` above the building's base), `size` along
	## `axis`, up and across; drawn to `reach` (world units).
	func box(
		kind: int,
		at: Vector2,
		y: float,
		axis: Vector2,
		size: Vector3,
		colour: Color,
		reach: float,
		is_small: bool
	) -> void:
		var x := axis * (size.x * u)
		var z := Vector2(-axis.y, axis.x) * (size.z * u)
		var row := PackedFloat32Array(
			[
				x.x,
				0.0,
				z.x,
				at.x * u - corner.x,
				0.0,
				size.y * u,
				0.0,
				y * u + base,
				x.y,
				0.0,
				z.y,
				at.y * u - corner.y,
				colour.r,
				colour.g,
				colour.b,
				1.0,
				kind,
				reach * (0.9 + 0.2 * seed),
				seed,
				0.0
			]
		)
		if is_small:
			small.append_array(row)
		else:
			large.append_array(row)

	## A stack of `count` balconies `storey` apart: `at` on the wall, `out` its normal.
	func balcony(
		at: Vector2,
		y: float,
		out: Vector2,
		width: float,
		depth: float,
		storey: float,
		count: int,
		colour: Color,
		reach: float
	) -> void:
		var x := Vector2(out.y, -out.x) * (width * u)
		var z := out * (depth * u)
		stacks.append_array(
			PackedFloat32Array(
				[
					x.x,
					0.0,
					z.x,
					at.x * u - corner.x,
					0.0,
					u,
					0.0,
					y * u + base,
					x.y,
					0.0,
					z.y,
					at.y * u - corner.y,
					colour.r,
					colour.g,
					colour.b,
					1.0,
					storey,
					count,
					reach * (0.9 + 0.2 * seed),
					seed
				]
			)
		)


func setup(look: SceneBuildings, meshes: BuildingMeshes) -> void:
	_look = look
	_meshes = meshes
	_set = meshes.bset
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_balcony_material = ShaderMaterial.new()
	_balcony_material.shader = BALCONY_SHADER
	var textures := BuildingTextures.shipped()
	var style := BuildingStyleData.shipped()
	for material: ShaderMaterial in [_material, _balcony_material]:
		material.set_shader_parameter(&"units_per_m", _set.units_per_m)
		material.set_shader_parameter(&"wear_map", wear_map())
		if textures != null and style != null:
			material.set_shader_parameter(&"albedo_rough", BuildingTextures.albedo_rough())
			material.set_shader_parameter(
				&"concrete_layer", float(style.layer_names.find("concrete_slab"))
			)
	var life := SceneGround.life()
	_balcony_material.set_shader_parameter(&"scene_homes", SceneFacade.homes(life))
	_balcony_material.set_shader_parameter(&"scene_cloth", SceneFacade.cloth(life))
	_home_reach = MapScale.to_units(life.home_reach_m) if life != null else 0.0
	_balcony_material.set_shader_parameter(&"home_reach", _home_reach)
	_add_warm_up()


## The wear masks (tools/make_wall_wear.py) with mip maps.
static func wear_map() -> ImageTexture:
	var kept: ImageTexture = _wear.get_ref() if _wear != null else null
	if kept != null:
		return kept
	var image := (
		(load("res://assets/third_party/textures/wall_wear/wear.png") as Texture2D).get_image()
	)
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGB8)
	image.generate_mipmaps()
	kept = ImageTexture.create_from_image(image)
	_wear = weakref(kept)
	return kept


func layer(area: Rect2) -> ChunkLayer:
	var result := ChunkLayer.new(
		LAYER, BuildingLod.TILE_UNITS, area, _build, _free, Callable(), _set.origin
	)
	result.reach_m = _look.parts_reach_m
	result.parts = func(tile: Vector2i) -> int:
		return maxi(1, ceili(_set.in_tile(tile).size() / float(PART_BUILDINGS)))
	result.plan_part = plan_tile
	result.assemble = _assemble
	result.extra_stats = func() -> Dictionary: return counts()
	return result


## Instances of the built tiles.
func counts() -> Dictionary:
	var out := {"large": 0, "small": 0, "balconies": 0, "homes": 0}
	for node: Node3D in _nodes.values():
		for child in node.get_children():
			var multi := (child as MultiMeshInstance3D).multimesh
			out[String(child.get_meta(&"rows"))] += multi.instance_count
	return out


## Pure, worker threads: the rows of part `part` of `count` of `tile`.
func plan_tile(tile: Vector2i, part: int, count: int) -> Rows:
	var rows := Rows.new()
	rows.corner = _set.tile_rect(tile).position
	rows.u = _set.units_per_m
	var memo := {}
	for i in BuildingMeshes.part_of(_set.in_tile(tile), part, count):
		plan_building(rows, i, memo)
	return rows


func _assemble(_tile: Vector2i, parts: Array) -> Rows:
	var all: Rows = parts[0]
	for k in range(1, parts.size()):
		all.large.append_array(parts[k].large)
		all.small.append_array(parts[k].small)
		all.stacks.append_array(parts[k].stacks)
	return all


## Adds the parts of building `i` to `rows`.
func plan_building(rows: Rows, i: int, memo: Dictionary = {}) -> void:
	var mass := BuildingMass.build(_set.geometry, i, _defaults, 0, 1.0, _look.flat_from_storeys)
	var plan: Dictionary = mass["plan"]
	if plan.is_empty():
		return
	var set_name := _meshes.facade_set(i, plan)
	if set_name == &"":
		return
	rows.base = _meshes.ground.fit(i, memo).x
	rows.seed = _set.phase[i]
	var walls := walls_of(mass, i, set_name)
	var colours := _meshes._colours(i, true)
	var wall_colour: Color = colours["wall"]
	var flat: bool = plan["roof_name"] == "flat"
	var blocky := set_name == &"block" or set_name == &"tower" or set_name == &"public"
	if set_name != &"shed":
		var strip := _look.strip_m.x if blocky else _look.strip_m.y
		_strip(rows, walls, strip)
	if flat and (blocky or set_name == &"hall"):
		_parapet(rows, walls, plan["wall_height"], wall_colour)
	if blocky or set_name == &"house":
		_facade_parts(rows, walls, plan, set_name)
	if flat and blocky:
		_roof_things(rows, i, walls, plan, wall_colour, set_name)
	elif not flat:
		_gutters(rows, plan)
		_chimneys(rows, i, plan, wall_colour, set_name)


## The walls over the footprint, in ring order: {start, dir, out, length, pattern, door, next (index
## of the wall that goes on from its end)}.
func walls_of(mass: Dictionary, i: int, set_name: StringName) -> Array[Dictionary]:
	var surface: Dictionary = mass["walls"]
	var info: PackedFloat32Array = surface["wall_info"]
	var points: PackedVector3Array = surface["vertices"]
	var by_id := BuildingFacadeLayout.walls_of(info)
	var style := _meshes._facade_style(i)
	var roles := BuildingFacadeLayout.wall_roles(
		info,
		style / BuildingStyleData.ERAS,
		_set.box_axis[i],
		_set.street_dir[i],
		BuildingStyleData.shipped()
	)
	roles = _meshes.scene_roles(i, surface, roles)
	var plans := _meshes.scene_plans(i, surface, roles, set_name)
	var out: Array[Dictionary] = []
	var ring_start := 0
	for v in range(0, points.size(), 4):
		if v + 3 >= points.size() or points[v].y >= 0.0:
			break  # the gable pieces stand on the eaves
		var id := int(info[4 * v])
		var a := Vector2(points[v].x, points[v].z)
		var b := Vector2(points[v + 1].x, points[v + 1].z)
		var length := a.distance_to(b)
		var chosen: Vector2i = plans.get(id, Vector2i(0, SceneFacade.NO_DOOR))
		(
			out
			. append(
				{
					"start": a,
					"dir": (b - a) / maxf(length, 1e-4),
					"out": by_id[id][0],
					"length": length,
					"pattern": chosen.x,
					"door": chosen.y,
					"next": out.size() + 1,
				}
			)
		)
		if b.distance_to(out[ring_start]["start"]) < 0.02:
			out[-1]["next"] = ring_start
			ring_start = out.size()
	if not out.is_empty() and int(out[-1]["next"]) >= out.size():
		out[-1]["next"] = ring_start if ring_start < out.size() else 0
	return out


## +1 where the outline turns away from the wall's outside at its end (a corner of a box), -1 in an
## inner corner, 0 straight on.
static func turn_at_end(walls: Array[Dictionary], k: int) -> int:
	var after := walls[int(walls[k]["next"])]
	var d := (walls[k]["out"] as Vector2).dot(after["dir"])
	return 0 if absf(d) < 0.2 else (1 if d < 0.0 else -1)


## The paved strip along the walls: one slab a wall, overlapping at no corner.
func _strip(rows: Rows, walls: Array[Dictionary], width: float) -> void:
	var colour := Color(0.17, 0.165, 0.155)
	for k in walls.size():
		var w := walls[k]
		var length: float = w["length"] + width * turn_at_end(walls, k)
		if length < 0.3:
			continue
		var at: Vector2 = w["start"] + w["dir"] * (0.5 * length) + w["out"] * (0.5 * width)
		# The kerb is on the side the box's third axis points to.
		rows.box(
			Kind.PAVING,
			at,
			-0.55,
			w["dir"],
			Vector3(length, 0.63, width),
			colour,
			MapScale.to_units(_look.middle_reach_m),
			false
		)


func _parapet(rows: Rows, walls: Array[Dictionary], eaves: float, colour: Color) -> void:
	var thick := _look.parapet_m.x
	for k in walls.size():
		var w := walls[k]
		var length: float = w["length"]
		if length < 0.4:
			continue
		var ends := 0.05 if turn_at_end(walls, k) >= 0 else -thick
		var at: Vector2 = (
			w["start"] + w["dir"] * (0.5 * (length + ends)) - w["out"] * (0.5 * thick - 0.05)
		)
		rows.box(
			Kind.PARAPET,
			at,
			eaves - 0.12,
			w["dir"],
			Vector3(length + ends, _look.parapet_m.y + 0.12, thick),
			colour,
			MapScale.to_units(_look.large_reach_m),
			false
		)


## Balconies, canopies and steps: whatever the wall's pattern has there (SceneFacade.kind_at).
func _facade_parts(
	rows: Rows, walls: Array[Dictionary], plan: Dictionary, set_name: StringName
) -> void:
	var floors := int(plan["floors"])
	var eaves: float = plan["wall_height"]
	var small := MapScale.to_units(_look.small_reach_m)
	var reach := MapScale.to_units(_look.balcony_reach_m)
	var rail: Color = _look.rail_colours[rail_pick(rows.seed)].srgb_to_linear()
	for w in walls:
		if int(w["pattern"]) == 0:
			continue
		var lay := SceneFacade.layout(w["length"], eaves, floors, w["pattern"], _look)
		var pitch: float = lay["pitch"]
		var out: Vector2 = w["out"]
		for column in int(lay["columns"]):
			var at: Vector2 = w["start"] + w["dir"] * ((column + 0.5) * pitch)
			var ground := _look.kinds[SceneFacade.kind_at(
				w["pattern"], column, 0, lay, w["door"], _look
			)]
			if int(ground[SceneBuildings.K_STYLE]) == SceneBuildings.Style.DOOR:
				var wide := ground[SceneBuildings.K_WIDTH] + (0.9 if set_name != &"house" else 0.5)
				var deep := 1.6 if set_name != &"house" else 0.9
				rows.box(
					Kind.CONCRETE,
					at + out * (0.5 * deep),
					2.42,
					w["dir"],
					Vector3(wide, 0.16, deep),
					Color(0.22, 0.215, 0.2),
					small,
					true
				)
				rows.box(
					Kind.CONCRETE,
					at + out * (0.45 * deep),
					-0.1,
					w["dir"],
					Vector3(wide, 0.26, 0.9 * deep),
					Color(0.24, 0.235, 0.22),
					small,
					true
				)
			if floors < 2:
				continue
			var kind := _look.kinds[SceneFacade.kind_at(
				w["pattern"], column, 1, lay, w["door"], _look
			)]
			if int(kind[SceneBuildings.K_STYLE]) != SceneBuildings.Style.BALCONY:
				continue
			var storey: float = lay["storey"]
			var first := 1
			while first < floors:
				var count := mini(STACK, floors - first)
				rows.balcony(
					at,
					float(lay["base"]) + first * storey,
					out,
					pitch - 2.0 * SceneFacade.BALCONY_SIDE_M,
					_look.balcony_depth_m,
					storey,
					count,
					rail,
					reach
				)
				first += count


## The entry of `rail_colours` of a building: the shader's scene_rail_pick.
static func rail_pick(seed: float) -> int:
	return int(fposmod(seed * 57.31 + 0.13, 1.0) * 7.99)


## Stair and lift houses above the stairwells, vents along the roof's middle, aerials.
func _roof_things(
	rows: Rows,
	i: int,
	walls: Array[Dictionary],
	plan: Dictionary,
	wall_colour: Color,
	set_name: StringName
) -> void:
	var id := _set.geometry.ids[i]
	var eaves: float = plan["wall_height"]
	var floors := int(plan["floors"])
	var rings := rings_of(walls)
	var large := MapScale.to_units(_look.large_reach_m)
	var middle := MapScale.to_units(_look.middle_reach_m)
	var small := MapScale.to_units(_look.small_reach_m)
	var plaster := wall_colour * 0.85
	var aerials := 0
	for w in walls:
		if int(w["pattern"]) == 0 or set_name == &"public":
			continue
		var lay := SceneFacade.layout(w["length"], eaves, floors, w["pattern"], _look)
		for column in int(lay["columns"]):
			var kind := _look.kinds[SceneFacade.kind_at(
				w["pattern"], column, 1, lay, w["door"], _look
			)]
			if int(kind[SceneBuildings.K_STYLE]) != SceneBuildings.Style.STAIRS:
				continue
			var tall := floors >= 7
			if not tall and _roll(id, column * 5 + int(w["length"])) < 0.35:
				continue
			var size := Vector3(5.2, 3.1, 4.6) if tall else Vector3(2.7, 1.8, 3.4)
			var at: Vector2 = (
				w["start"]
				+ w["dir"] * ((column + 0.5) * float(lay["pitch"]))
				- w["out"] * (1.6 + 0.5 * size.z)
			)
			if not _inside(rings, at, w["dir"], size):
				continue
			rows.box(Kind.HOUSE, at, eaves - 0.1, w["dir"], size, plaster, large, false)
			if tall:
				rows.box(
					Kind.HOUSE,
					at - w["out"] * 0.6,
					eaves + size.y - 0.15,
					w["dir"],
					Vector3(2.4, 1.3, 2.6),
					plaster,
					large,
					false
				)
			if aerials < 3 and _roll(id, column + 3) < 0.6:
				aerials += 1
				_aerial(rows, at, eaves + size.y - 0.1, w["dir"], 3.2, small)
	# Vents, flues and hatches along the longest walls, a little inside.
	var step := 5.5
	for w in walls:
		var length: float = w["length"]
		if length < 12.0:
			continue
		for k in floori((length - 3.0) / step):
			var r := _roll(id, k * 7 + int(length))
			if r < 0.3:
				continue
			var deep := 2.6 + 3.2 * _roll(id, k * 7 + 1 + int(length))
			var at: Vector2 = (
				w["start"] + w["dir"] * (2.4 + (k + _roll(id, k * 7 + 2)) * step) - w["out"] * deep
			)
			var size := Vector3(0.55, 0.8, 0.55)
			var kind := Kind.METAL
			var colour := Color(0.2, 0.2, 0.195)
			if r > 0.72:
				size = Vector3(1.9 + 1.4 * _roll(id, k * 7 + 3), 1.25, 0.65)
				kind = Kind.CHIMNEY
				colour = plaster
			elif r > 0.55:
				size = Vector3(1.0, 0.45, 1.0)
				kind = Kind.CONCRETE
			if _inside(rings, at, w["dir"], size + Vector3(0.6, 0.0, 0.6)):
				rows.box(
					kind, at, eaves - 0.05, w["dir"], size, colour, middle, kind != Kind.CHIMNEY
				)


func _aerial(rows: Rows, at: Vector2, y: float, axis: Vector2, height: float, reach: float) -> void:
	var grey := Color(0.12, 0.12, 0.12)
	rows.box(Kind.METAL, at, y, axis, Vector3(0.05, height, 0.05), grey, reach, true)
	for k in 3:
		rows.box(
			Kind.METAL,
			at,
			y + height * (0.72 + 0.12 * k),
			axis,
			Vector3(1.1 - 0.25 * k, 0.03, 0.03),
			grey,
			reach * 0.6,
			true
		)


## The outline the walls stand on and its courtyards (each closes on its first wall).
static func rings_of(walls: Array[Dictionary]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var ring := PackedVector2Array()
	for k in walls.size():
		ring.append(walls[k]["start"])
		if int(walls[k]["next"]) <= k:
			out.append(ring)
			ring = PackedVector2Array()
	return out


## Whether a box on the roof stands wholly on it: inside the outline, clear of every courtyard and
## of the outline's inner corners.
static func _inside(
	rings: Array[PackedVector2Array], at: Vector2, axis: Vector2, size: Vector3
) -> bool:
	if rings.is_empty():
		return false
	var x := axis * (0.5 * size.x)
	var z := Vector2(-axis.y, axis.x) * (0.5 * size.z)
	var box := PackedVector2Array([at - x - z, at + x - z, at + x + z, at - x + z])
	for p in box:
		if not Geometry2D.is_point_in_polygon(p, rings[0]):
			return false
	for k in rings.size():
		for p in rings[k]:
			if Geometry2D.is_point_in_polygon(p, box):
				return false
		if k > 0:
			for p in box:
				if Geometry2D.is_point_in_polygon(p, rings[k]):
					return false
			if not Geometry2D.intersect_polygons(box, rings[k]).is_empty():
				return false
	return true


static func _roll(id: int, k: int) -> float:
	return BuildingMass.hash01(id * 13 + k, SALT)


## Gutters under the eaves of pitched roofs.
func _gutters(rows: Rows, plan: Dictionary) -> void:
	var cls := _defaults.class_names.find(plan["class"])
	var overhang := _defaults.overhangs_m[cls]
	var eaves: float = plan["wall_height"]
	var reach := MapScale.to_units(_look.small_reach_m)
	var grey := Color(0.17, 0.165, 0.155)
	for box: Dictionary in plan["rectangles"]:
		var half: Vector2 = box["half"]
		var axis: Vector2 = box["axis"]
		var across := Vector2(-axis.y, axis.x)
		var low := eaves - overhang * float(box["rise"]) / maxf(half.y, 0.1)
		if plan["roof_name"] == "skillion":
			continue
		for side: float in [-1.0, 1.0]:
			rows.box(
				Kind.METAL,
				box["centre"] + across * (side * (half.y + overhang + 0.03)),
				low - 0.13,
				axis,
				Vector3(2.0 * (half.x + overhang), 0.12, 0.13),
				grey,
				reach,
				true
			)
			if plan["roof_name"] == "hipped" or plan["roof_name"] == "pyramidal":
				rows.box(
					Kind.METAL,
					box["centre"] + axis * (side * (half.x + overhang + 0.03)),
					low - 0.13,
					across,
					Vector3(2.0 * (half.y + overhang), 0.12, 0.13),
					grey,
					reach,
					true
				)


## The chimneys BuildingMass planned; a house without any gets one beside its ridge.
func _chimneys(
	rows: Rows, i: int, plan: Dictionary, wall_colour: Color, set_name: StringName
) -> void:
	if set_name != &"house" and set_name != &"block" and set_name != &"public":
		return
	var id := _set.geometry.ids[i]
	var boxes: Array = plan["rectangles"]
	if boxes.is_empty():
		return
	var main: Dictionary = boxes[0]
	var axis: Vector2 = main["axis"]
	var middle := MapScale.to_units(_look.middle_reach_m)
	var brick := Color(0.13, 0.085, 0.065) if _roll(id, 1) < 0.6 else wall_colour * 0.8
	var places: Array[Dictionary] = []
	for chimney: Dictionary in plan["chimneys"]:
		places.append({"at": chimney["centre"], "from": chimney["base_y"], "to": chimney["top_y"]})
	if places.is_empty():
		var ridge: float = plan["ridge_height"]
		var half: Vector2 = main["half"]
		var off := 0.35 * half.y
		var along := (_roll(id, 2) - 0.5) * maxf(half.x - half.y, 0.4)
		var at: Vector2 = main["centre"] + axis * along + Vector2(-axis.y, axis.x) * off
		places.append({"at": at, "from": ridge - float(main["rise"]) * 0.75, "to": ridge + 0.6})
	for place in places:
		var wide := 0.55 + 0.5 * _roll(id, 5)
		var height: float = place["to"] - place["from"]
		rows.box(
			Kind.CHIMNEY,
			place["at"],
			place["from"],
			axis,
			Vector3(wide, height, 0.5),
			brick,
			middle,
			false
		)
		rows.box(
			Kind.CONCRETE,
			place["at"],
			place["to"] - 0.02,
			axis,
			Vector3(wide + 0.14, 0.08, 0.64),
			Color(0.2, 0.195, 0.185),
			MapScale.to_units(_look.small_reach_m),
			true
		)
	if _roll(id, 6) < 0.45:
		_aerial(
			rows,
			places[0]["at"] + axis * 0.4,
			float(plan["ridge_height"]) - 0.4,
			axis,
			2.2,
			MapScale.to_units(_look.small_reach_m) * 0.7
		)


func _build(tile: Vector2i, plan: Variant) -> void:
	_free(tile)
	var rows: Rows = plan
	var node := Node3D.new()
	node.name = "Parts_%d_%d" % [tile.x, tile.y]
	var rect := _set.tile_rect(tile)
	node.position = Vector3(rect.position.x, 0.0, rect.position.y)
	_add(node, &"large", rows.large, box_mesh(), _material, true, 0.0)
	var ends := MapScale.to_units(_look.middle_reach_m) * 1.1 + BuildingLod.TILE_UNITS
	_add(node, &"small", rows.small, box_mesh(), _material, false, ends)
	_add(node, &"balconies", rows.stacks, stack_mesh(), _balcony_material, true, 0.0)
	if _home_reach > 0.0:
		var home_ends := _home_reach + BuildingLod.TILE_UNITS
		_add(node, &"homes", rows.stacks, home_mesh(), _balcony_material, false, home_ends)
	add_child(node)
	_nodes[tile] = node


func _add(
	parent: Node3D,
	rows_name: StringName,
	rows: PackedFloat32Array,
	mesh: ArrayMesh,
	material: ShaderMaterial,
	shadows: bool,
	ends: float
) -> void:
	if rows.is_empty():
		return
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.use_custom_data = true
	multi.mesh = mesh
	@warning_ignore("integer_division")
	multi.instance_count = rows.size() / FLOATS
	multi.buffer = rows
	var low := INF
	var high := -INF
	for k in range(7, rows.size(), FLOATS):
		low = minf(low, rows[k])
		high = maxf(high, rows[k])
	var size := BuildingLod.TILE_UNITS
	var room := MapScale.to_units(60.0)
	multi.custom_aabb = AABB(
		Vector3(-room, low - 0.05, -room),
		Vector3(size + 2.0 * room, high - low + 0.3, size + 2.0 * room)
	)
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.material_override = material
	node.set_meta(&"rows", rows_name)
	node.visibility_range_end = ends
	node.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	parent.add_child(node)


func _free(tile: Vector2i) -> void:
	var node: Node3D = _nodes.get(tile)
	_nodes.erase(tile)
	if node != null:
		remove_child(node)
		node.queue_free()


## Folded instances in view behind the loading screen: the first town in play would compile the
## pipelines in that frame otherwise (as RoadJunctionProps, TASK-317b).
func _add_warm_up() -> void:
	var rows := PackedFloat32Array()
	rows.resize(FLOATS)
	var entries := [[box_mesh(), _material, true], [stack_mesh(), _balcony_material, true]]
	entries.append([home_mesh(), _balcony_material, false])
	for entry: Array in entries:
		var holder := Node3D.new()
		_add(holder, &"large", rows, entry[0], entry[1], entry[2], 0.0)
		var multi := holder.get_child(0) as MultiMeshInstance3D
		multi.multimesh.custom_aabb = AABB(
			Vector3.ONE * -WARM_UP_BOUNDS, Vector3.ONE * 2.0 * WARM_UP_BOUNDS
		)
		add_child(holder)
		_warm_up.append(holder)


func end_warm_up() -> void:
	for node in _warm_up:
		node.queue_free()
	_warm_up.clear()


static func _quad(
	arrays: Array[PackedVector3Array],
	uv2: PackedVector2Array,
	indices: PackedInt32Array,
	corners: Array[Vector3],
	normal: Vector3,
	mark: Vector2
) -> void:
	var first := arrays[0].size()
	for p in corners:
		arrays[0].append(p)
		arrays[1].append(normal)
		uv2.append(mark)
	var turned := (corners[1] - corners[0]).cross(corners[2] - corners[0]).dot(normal) > 0.0
	for k: int in [0, 2, 1, 0, 3, 2] if turned else [0, 1, 2, 0, 2, 3]:
		indices.append(first + k)


## The faces of a box between `low` and `high`; `faces` picks among -x, +x, -y, +y, -z, +z.
static func _faces(
	arrays: Array[PackedVector3Array],
	uv2: PackedVector2Array,
	indices: PackedInt32Array,
	low: Vector3,
	high: Vector3,
	faces: PackedInt32Array,
	mark: Vector2
) -> void:
	for face in faces:
		@warning_ignore("integer_division")
		var axis := face / 2
		var normal := Vector3.ZERO
		normal[axis] = 1.0 if face % 2 == 1 else -1.0
		var b := (axis + 1) % 3
		var c := (axis + 2) % 3
		var corners: Array[Vector3] = []
		for q: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			var p := Vector3.ZERO
			p[axis] = high[axis] if face % 2 == 1 else low[axis]
			p[b] = lerpf(low[b], high[b], q.x)
			p[c] = lerpf(low[c], high[c], q.y)
			corners.append(p)
		_quad(arrays, uv2, indices, corners, normal, mark)


static func _mesh(
	arrays: Array[PackedVector3Array], uv2: PackedVector2Array, indices: PackedInt32Array
) -> ArrayMesh:
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	all[Mesh.ARRAY_VERTEX] = arrays[0]
	all[Mesh.ARRAY_NORMAL] = arrays[1]
	all[Mesh.ARRAY_TEX_UV2] = uv2
	all[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)
	return mesh


## A box 1 x 1 x 1 standing on y = 0.
static func box_mesh() -> ArrayMesh:
	if _box == null:
		var arrays: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
		var uv2 := PackedVector2Array()
		var indices := PackedInt32Array()
		_faces(
			arrays,
			uv2,
			indices,
			Vector3(-0.5, 0.0, -0.5),
			Vector3(0.5, 1.0, 0.5),
			PackedInt32Array([0, 1, 2, 3, 4, 5]),
			Vector2.ZERO
		)
		_box = _mesh(arrays, uv2, indices)
	return _box


## What people keep on the balconies of stack_mesh (scene_balcony.gdshader folds away what a balcony
## has not): sheets on a washing line, a flower box and its plants on the rail, a cupboard in the
## corner, a dish. UV2: the storey, 2 + kind + part / 10.
static func home_mesh() -> ArrayMesh:
	if _homes != null:
		return _homes
	var arrays: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
	var uv2 := PackedVector2Array()
	var indices := PackedInt32Array()
	for storey in STACK:
		for k in 6:
			var x := -0.42 + 0.14 * k
			_faces(
				arrays,
				uv2,
				indices,
				Vector3(x, 1.15, 0.60),
				Vector3(x + 0.125, 1.95, 0.61),
				PackedInt32Array([4, 5]),
				Vector2(storey, 2.0 + 0.1 * k)
			)
		_box_of(
			arrays, uv2, indices, storey, 3.0, Vector3(-0.36, 0.86, 1.0), Vector3(0.1, 1.06, 1.18)
		)
		_box_of(
			arrays, uv2, indices, storey, 4.0, Vector3(-0.35, 1.06, 0.98), Vector3(0.09, 1.2, 1.2)
		)
		_box_of(
			arrays, uv2, indices, storey, 5.0, Vector3(0.27, 0.0, 0.05), Vector3(0.46, 1.35, 0.5)
		)
		_box_of(
			arrays, uv2, indices, storey, 6.0, Vector3(0.36, 1.1, 1.05), Vector3(0.55, 1.65, 1.1)
		)
	_homes = _mesh(arrays, uv2, indices)
	return _homes


static func _box_of(
	arrays: Array[PackedVector3Array],
	uv2: PackedVector2Array,
	indices: PackedInt32Array,
	storey: int,
	mark: float,
	low: Vector3,
	high: Vector3
) -> void:
	_faces(arrays, uv2, indices, low, high, PackedInt32Array([0, 1, 3, 5]), Vector2(storey, mark))


## STACK balconies above each other at y = 0: x -0.5 .. 0.5, z 0 (wall) .. 1, y in metres; UV2 the
## storey and 1 on the rails.
static func stack_mesh() -> ArrayMesh:
	if _stack == null:
		var arrays: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
		var uv2 := PackedVector2Array()
		var indices := PackedInt32Array()
		for storey in STACK:
			var rail := Vector2(storey, 1.0)
			_faces(
				arrays,
				uv2,
				indices,
				Vector3(-0.5, -SLAB_M, 0.0),
				Vector3(0.5, 0.0, 1.0),
				PackedInt32Array([0, 1, 2, 3, 5]),
				Vector2(storey, 0.0)
			)
			_faces(
				arrays,
				uv2,
				indices,
				Vector3(-0.5, 0.08, 0.95),
				Vector3(0.5, RAIL_M, 1.0),
				PackedInt32Array([3, 4, 5]),
				rail
			)
			for side: float in [-0.5, 0.48]:
				_faces(
					arrays,
					uv2,
					indices,
					Vector3(side, 0.08, 0.0),
					Vector3(side + 0.02, RAIL_M, 0.95),
					PackedInt32Array([0, 1, 3]),
					rail
				)
		_stack = _mesh(arrays, uv2, indices)
	return _stack
