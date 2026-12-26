class_name TownPlacesField
extends Node3D
## The places and small plants of the towns on the GPU (TASK-274c): graves, clipped hedges, sheds,
## playground pieces, goals, planters, beds, flowers and weeds (LOW builds no vegetation at all).
## One CompactedScatterLayer; assets/shaders/town_places_cells.glsl runs one thread per slot of
## TownPlaces' pieces, and as a second source (herb_pass) one per metre round the camera
## (TownHerbs). One list per model; the merged prop model picks its part by INSTANCE_CUSTOM.r.
## Without a RenderingDevice nothing is drawn.

enum List { STONE, CROSS, STONE_LITE, HEDGE, SHED, PROP, FLOWER, HERB, LAWN }

const SHADER_CELLS := "res://assets/shaders/town_places_cells.glsl"
const SHADER_PROP := preload("res://assets/shaders/town_prop.gdshader")
const SHADER_HERB := preload("res://assets/shaders/town_herb.gdshader")
const SHADER_LAWN := preload("res://assets/shaders/town_lawn.gdshader")
const NODE := "TownPlaces"
const LAYER := &"town_places"
const NAMES: Array[String] = [
	"stone", "cross", "stone_lite", "hedge", "shed", "prop", "flower", "herb", "lawn"
]
const OWN_FIELDS: Array = [
	[&"place_seed", "uint"],
	[&"place_piece_count", "int"],
	[&"metres_per_unit", "float"],
	[&"place_range", "float"],
	[&"grave_lite", "float"],
	[&"grave_share", "float"],
	[&"grave_cross_share", "float"],
	[&"grave_lap", "ivec2"],
	[&"hedge_size", "vec2"],
	[&"bed_size", "vec2"],
	[&"planter_size", "vec3"],
	[&"flower_range", "float"],
	[&"flower_height", "vec2"],
	[&"herb_pass", "bool"],
	[&"herb_range", "float"],
	[&"herb_chance", "float", 6],
	[&"herb_patch", "float"],
	[&"herb_goldenrod", "float"],
	[&"herb_heights", "vec4"],
	[&"lawn_pass", "bool"],
	[&"lawn_range", "float"],
	[&"lawn_chance", "float"],
	[&"lawn_heights", "vec4"],
	[&"worn_on", "bool"],
	[&"worn_corner_m", "vec2"],
	[&"height_origin", "vec2"],
	[&"height_step", "float"],
	[&"height_cells", "ivec2"],
	[&"water_surface", "float"],
	[&"min_ground", "float"],
	[&"use_near", "bool"],
	[&"near_origin", "vec2"],
	[&"near_step", "float"],
	[&"damage_on", "float"],
	[&"damage_rect", "vec4"],
	[&"damage_depth_max", "float"],
]
const BLOCK_FIELDS: Array = OWN_FIELDS + TownGreenMap.BLOCK_FIELDS
## The share of its patches' density a disk of weeds holds at most (patches cover about half).
const HERB_FULL := 0.75

static var _block: Std430Block

var damage: DamageField
var places: TownPlaces
## The trodden paths the lawn keeps off (MapView, at the end of the build; null: none).
var worn: WornPaths
var _layer: CompactedScatterLayer
var _source := -1
var _lawn := -1
var _forest: ForestField
var _values := {}
var _heights: Texture2D
var _vertices: ImageTexture
var _pieces: ImageTexture
var _near := ShaderMaterial.new()
var _use_near := false


## The GPU resources go with the node.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		clear()


static func block_layout() -> Std430Block:
	if _block == null:
		_block = Std430Block.new(BLOCK_FIELDS)
	return _block


## The camera distance beyond which nothing is drawn, world units.
func reach() -> float:
	return MapScale.to_units(places.rules.place_range_m) if places != null else 0.0


## `forest` gives the lattice heights. Main thread.
func setup(made: TownPlaces, forest: ForestField) -> void:
	clear()
	if made == null or forest.fill() == null or not CompactedScatterLayer.available(SHADER_CELLS):
		return
	var rules := made.rules
	var herbs := TownHerbs.wanted(rules)
	var lawn := TownLawn.wanted(rules)
	if made.piece_count() == 0 and not herbs and not lawn:
		return
	places = made
	_forest = forest
	var of_forest := forest.impostor_material()
	for name: StringName in [&"height_origin", &"height_step", &"height_cells"]:
		_values[name] = of_forest.get_shader_parameter(name)
	_heights = of_forest.get_shader_parameter(&"heights")
	_vertices = ImageTexture.create_from_image(made.vertex_image())
	_pieces = ImageTexture.create_from_image(made.piece_image())
	_fill_values(rules)
	_layer = CompactedScatterLayer.new()
	_layer.name_prefix = NODE
	_layer.verify = OS.get_environment("TOWN_PLACES_VERIFY") == "1"
	var caps := capacities(made)
	var prop := ShaderMaterial.new()
	prop.shader = SHADER_PROP
	var card: ShaderMaterial
	if caps[List.FLOWER] + caps[List.HERB] > 0:
		card = ShaderMaterial.new()
		card.shader = SHADER_HERB
		card.set_shader_parameter(&"card", TownHerbTexture.texture())
	var models: Array = []
	var count := List.LAWN if card != null else List.FLOWER
	for list in List.size() if lawn else count as int:
		(
			models
			. append(
				{
					"mesh": TownPlaceMeshes.mesh_of(list, rules),
					"material": _material_of(list, prop, card),
					"capacity": caps[list],
					"name": NAMES[list],
				}
			)
		)
	_layer.setup(self, SHADER_CELLS, models, block_layout().size, _textures)
	for list in models.size():
		if list == List.STONE_LITE or list >= List.FLOWER:
			_layer.nodes()[list].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if herbs:
		_source = _layer.add_source(SHADER_CELLS, block_layout().size, _textures)
	if lawn:
		_lawn = _layer.add_source(SHADER_CELLS, block_layout().size, _textures)
	_layer.add_warm_up(self)


func _material_of(list: int, prop: Material, card: Material) -> Material:
	if list < List.FLOWER:
		return prop
	if list < List.LAWN:
		return card
	var material := ShaderMaterial.new()
	material.shader = SHADER_LAWN
	var look := TownLookSettings.shipped()
	material.set_shader_parameter(&"lawn_color", look.colours[TownGroundRules.Ground.LAWN])
	material.set_shader_parameter(&"rough_color", look.colours[TownGroundRules.Ground.ROUGH_GRASS])
	return material


## The size of each list: the most slots within its range, the most weeds a disk may hold.
static func capacities(made: TownPlaces) -> PackedInt32Array:
	var rules := made.rules
	var kinds := TownPlaces.Kind
	var near := made.most[TownPlaces.NEAR_GRAVES]
	var out := PackedInt32Array()
	out.resize(List.size())
	out[List.STONE] = near
	out[List.CROSS] = CompactedScatterLayer.list_capacity(near, rules.grave_cross_share)
	out[List.STONE_LITE] = made.most[kinds.STONE]
	out[List.HEDGE] = made.most[kinds.HEDGE]
	out[List.SHED] = made.most[kinds.SHED]
	out[List.PROP] = made.most[kinds.PROP]
	out[List.FLOWER] = made.most[kinds.FLOWER]
	if TownHerbs.wanted(rules):
		var densest := 0.0
		for chance in TownHerbs.chances(rules):
			densest = maxf(densest, chance)
		var cells := CompactedScatterLayer.disk_cells(rules.herb_range_m, TownHerbs.CELL_M)
		out[List.HERB] = CompactedScatterLayer.list_capacity(cells, densest * HERB_FULL)
	if TownLawn.wanted(rules):
		var tufts := CompactedScatterLayer.disk_cells(rules.lawn_range_m, TownLawn.CELL_M)
		out[List.LAWN] = CompactedScatterLayer.list_capacity(tufts, TownLawn.chance(rules))
	return out


func _fill_values(rules: TownGreenRules) -> void:
	_values.merge(TownGreenMap.block_values(places.green))
	(
		_values
		. merge(
			{
				&"place_seed": places.seed_value,
				&"place_piece_count": places.piece_count(),
				&"metres_per_unit": MapScale.metres_per_unit,
				&"place_range": reach(),
				&"grave_lite": MapScale.to_units(rules.grave_lite_m),
				&"grave_share": rules.grave_share,
				&"grave_cross_share": rules.grave_cross_share,
				&"grave_lap": Vector2i(rules.grave_block, rules.grave_aisle),
				&"hedge_size": rules.hedge_size_m,
				&"bed_size": rules.bed_size_m,
				&"planter_size": rules.planter_size_m,
				&"flower_range": MapScale.to_units(rules.flower_range_m),
				&"flower_height": rules.flower_height_m,
				&"herb_range": MapScale.to_units(rules.herb_range_m),
				&"herb_chance": TownHerbs.chances(rules),
				&"herb_patch": MapScale.to_units(rules.herb_patch_m),
				&"herb_goldenrod": rules.herb_goldenrod,
				&"herb_heights":
				Vector4(
					rules.herb_goldenrod_m.x,
					rules.herb_goldenrod_m.y,
					rules.herb_weed_m.x,
					rules.herb_weed_m.y
				),
				&"lawn_range": MapScale.to_units(rules.lawn_range_m),
				&"lawn_chance": TownLawn.chance(rules),
				&"lawn_heights":
				Vector4(
					rules.lawn_height_m.x,
					rules.lawn_height_m.y,
					rules.lawn_rough_m.x,
					rules.lawn_rough_m.y
				),
				&"water_surface": TerrainSurface.WATER_SURFACE,
				&"min_ground": TownPlaces.MIN_GROUND,
			}
		)
	)


func use_near_heights(cache: NearHeightCache) -> void:
	_use_near = cache != null
	if cache != null:
		cache.bind(_near)


func block(herbs := false, lawn := false) -> PackedByteArray:
	var paths := worn != null and not worn.is_empty()
	var now := {
		&"herb_pass": herbs,
		&"lawn_pass": lawn,
		&"worn_on": paths,
		&"worn_corner_m": worn.corner if paths else Vector2.ZERO,
		&"use_near": _use_near,
		&"near_origin": _near.get_shader_parameter(&"near_origin") if _use_near else Vector2.ZERO,
		&"near_step": float(_near.get_shader_parameter(&"near_step")) if _use_near else 1.0,
		&"damage_on": 0.0,
	}
	if damage != null:
		now.merge(damage.block_values(), true)
	var values := _values
	return block_layout().pack(
		func(name: StringName) -> Variant: return now[name] if now.has(name) else values.get(name)
	)


## `on`: the camera is low enough; the layer runs only where a town is near `camera` (world).
func set_active(on: bool, camera: Vector3) -> void:
	if _layer != null:
		_layer.set_active(on and places.near(Vector2(camera.x, camera.z)))


## The passes for a camera at `camera` (RealScaleVegetation's compacted passes; main thread).
func update(camera: Vector3, planes: PackedVector4Array, toward_sun: Vector3) -> void:
	if _layer == null or not _layer.is_active():
		return
	_layer.set_view(planes, toward_sun)
	var centre := Vector2(camera.x, camera.z)
	var rect := Rect2(centre - Vector2.ONE * reach(), Vector2.ONE * reach() * 2.0)
	var span := _forest.height_span(rect)
	var margin := MapScale.to_units(10.0)
	var bounds := AABB(
		Vector3(rect.position.x, span.x - margin, rect.position.y),
		Vector3(rect.size.x, span.y - span.x + 2.0 * margin, rect.size.y)
	)
	var step := MapScale.to_units(TownHerbs.CELL_M)
	var sources: Array = []
	if _source >= 0:
		var window := CompactedScatterLayer.window_around(
			centre, MapScale.to_units(places.rules.herb_range_m), step
		)
		sources.append([_source, window, step, block(true)])
	if _lawn >= 0:
		var fine := MapScale.to_units(TownLawn.CELL_M)
		var around := CompactedScatterLayer.window_around(
			centre, MapScale.to_units(places.rules.lawn_range_m), fine
		)
		sources.append([_lawn, around, fine, block(false, true)])
	var slots := Rect2i(0, 0, TownPlaces.PIECE_SLOTS, places.piece_count())
	_layer.dispatch(camera, step, slots, block(), bounds, sources)


## Render thread: bindings 4.. of the pass.
func _textures() -> Array:
	var out: Array = [_vertices, _pieces, _heights]
	out.append(_near.get_shader_parameter(&"near_heights") if _use_near else null)
	var field := damage.rd_texture() if damage != null else RID()
	out.append(field if field.is_valid() else null)
	var town := places.green.textures()
	for name: StringName in TownGreenMap.TEXTURES:
		out.append(town.get(name))
	out.append_array(worn.textures() if worn != null else [null, null])
	return out


func layer() -> CompactedScatterLayer:
	return _layer


func end_warm_up() -> void:
	if _layer != null:
		_layer.end_warm_up()


func clear() -> void:
	if _layer != null:
		_layer.free_all()
	_layer = null
	_source = -1
	_lawn = -1
	worn = null
	places = null
	_forest = null
	_values = {}
	_use_near = false
	_near = ShaderMaterial.new()
