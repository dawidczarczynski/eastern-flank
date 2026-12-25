class_name TownFenceField
extends Node3D
## Draws the fences, walls, heating pipes, transformer stations and power lines of the towns and
## villages (TASK-274f, ADR 0042) as two ChunkLayers: "town_fences" (`Walls`, solid with near
## shadows, `Fences`, blended, and `Wires`) and "town_supply" (`Supply`: poles, pipes, stations),
## which is seen from further away, so that no fence is planned where only a pole can be seen. A
## chunk's plan (worker) is TownFences' stretches packed as RoadFurnitureTexture and the mesh of its
## wires. The instances have no data: the shaders place every panel, post and pole from its index
## (town_line.gdshaderinc; TownFenceItems is the GDScript twin).

const LAYER := &"town_fences"
const SUPPLY_LAYER := &"town_supply"
## The chunks of the road furniture layer, whose plans this one reads (TownFurniture.standing); so
## it is planned after that layer.
const CHUNK_UNITS := RoadFurnitureField.CHUNK_UNITS
const PRIORITY := -1
const WARM_UP_BOUNDS := 10000.0
const GROUP := TownFences.Group
const GROUPS: Array[int] = [GROUP.WALLS, GROUP.FENCES, GROUP.SUPPLY]
const NAMES: Array[String] = ["Walls", "Fences", "Supply", "Wires"]
const SUPPLY := 2
const WIRES := 3
const SHADERS: Array[Shader] = [
	preload("res://assets/shaders/town_wall.gdshader"),
	preload("res://assets/shaders/town_fence.gdshader"),
	preload("res://assets/shaders/town_supply.gdshader"),
	preload("res://assets/shaders/town_wires.gdshader"),
]
## Slots of the style uniforms (town_fence.gdshaderinc MAX_STYLES).
const MAX_STYLES := 16

## What stands; given before the first chunk is planned, null: nothing.
var fences: TownFences
## False on LOW: walls, concrete panels and poles only.
var small_things := true
var rules: TownFenceRules

var _mpu := 1.0
var _area := Rect2()
## Callable(Vector2 world units) -> the drawn ground, world units.
var _ground := Callable()
var _meshes: Array[ArrayMesh] = []
var _materials: Array[ShaderMaterial] = []
## The rules RoadFurnitureTexture reads (its vertex step).
var _texture_rules := RoadFurnitureRules.new()
## Per layer (0 fences, 1 supply): Vector2i chunk -> Array[GeometryInstance3D]; chunk -> items per
## group, and 1 with wires.
var _nodes: Array[Dictionary] = [{}, {}]
var _counts: Array[Dictionary] = [{}, {}]


## `ground` = Callable(x, z world units) -> float, thread-safe: the drawn ground. Main thread.
func setup(area: Rect2, ground: Callable, table: TownFenceRules, small: bool) -> void:
	rules = table
	small_things = small
	_mpu = MapScale.metres_per_unit
	_area = area
	_ground = func(p: Vector2) -> float: return ground.call(p.x, p.y)
	_texture_rules.vertex_step_m = rules.ground_step_m
	_meshes = [
		TownFenceMeshes.panel(true), TownFenceMeshes.panel(false), TownFenceMeshes.supply(rules)
	]
	for shader in SHADERS:
		var material := ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter(&"units_per_m", MapScale.to_units(1.0))
		_materials.append(material)
	_materials[0].set_shader_parameter(&"range_m", rules.wall_range_m)
	_materials[1].set_shader_parameter(&"range_m", rules.fence_range_m)
	_materials[2].set_shader_parameter(&"pole_range_m", rules.pole_range_m)
	_materials[2].set_shader_parameter(&"supply_range_m", rules.supply_range_m)
	_materials[WIRES].set_shader_parameter(&"range_m", rules.wire_range_m)
	for n in 2:
		_set_styles(_materials[n])
	_add_warm_ups()


func _set_styles(material: ShaderMaterial) -> void:
	var size := PackedVector4Array()
	var post := PackedVector4Array()
	var bars := PackedVector4Array()
	var colours: Array[PackedVector4Array] = [
		PackedVector4Array(), PackedVector4Array(), PackedVector4Array()
	]
	for n in MAX_STYLES:
		var style := rules.styles[n] if n < rules.styles.size() else TownFenceStyle.new()
		size.append(Vector4(style.height_m, style.bottom_m, style.thickness_m, style.cap_m))
		post.append(Vector4(style.post_m.x, style.post_m.y, style.pattern, 0.0))
		bars.append(Vector4(maxf(style.bar_m.x, 0.001), style.bar_m.y, 0.0, 0.0))
		var shown: Array[Color] = [style.colour, style.second_colour, style.post_colour]
		for k in 3:
			var linear := shown[k].srgb_to_linear()
			colours[k].append(Vector4(linear.r, linear.g, linear.b, 1.0))
	material.set_shader_parameter(&"style_size", size)
	material.set_shader_parameter(&"style_post", post)
	material.set_shader_parameter(&"style_bars", bars)
	material.set_shader_parameter(&"style_colour", colours[0])
	material.set_shader_parameter(&"style_second", colours[1])
	material.set_shader_parameter(&"style_post_colour", colours[2])


## One collapsed instance per group and one wire of no size, in view while the battle loads, so
## that no pipeline compiles in play.
func _add_warm_ups() -> void:
	for n in NAMES.size():
		var node: GeometryInstance3D
		if n == WIRES:
			var span := TownSupply.Span.new()
			span.b = Vector2.RIGHT
			var single := MeshInstance3D.new()
			single.mesh = TownWireMesh.build([span], rules, Vector2.ZERO, _mpu, Callable())
			single.material_override = _materials[n]
			single.scale = Vector3.ONE * 0.0001
			node = single
		else:
			var multi := MultiMeshInstance3D.new()
			multi.multimesh = GpuVegetationLayer.identity_multimesh(_meshes[n], 1)
			var material: ShaderMaterial = _materials[n].duplicate()
			var image := Image.create(1, 1, false, Image.FORMAT_RGBAF)
			material.set_shader_parameter(&"data", ImageTexture.create_from_image(image))
			multi.material_override = material
			node = multi
		node.name = "WarmUp_%s" % NAMES[n]
		node.custom_aabb = AABB(Vector3.ONE * -WARM_UP_BOUNDS, Vector3.ONE * 2.0 * WARM_UP_BOUNDS)
		node.cast_shadow = _shadow_of(n)
		add_child(node)


static func _shadow_of(n: int) -> GeometryInstance3D.ShadowCastingSetting:
	if n == 0:
		return GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## How far a group is drawn, metres.
func range_of(n: int) -> float:
	var ranges := [rules.wall_range_m, rules.fence_range_m, rules.pole_range_m, rules.wire_range_m]
	return ranges[n]


func chunk_layers() -> Array[ChunkLayer]:
	var near := ChunkLayer.new(LAYER, CHUNK_UNITS, _area, build_chunk, free_chunk, plan_chunk)
	near.reach_m = maxf(maxf(rules.wall_range_m, rules.fence_range_m), rules.wire_range_m)
	var far := ChunkLayer.new(
		SUPPLY_LAYER, CHUNK_UNITS, _area, build_supply, free_supply, plan_supply
	)
	far.reach_m = rules.supply_ring_m
	var out: Array[ChunkLayer] = [near, far]
	for n in out.size():
		out[n].priority = PRIORITY
		out[n].extra_stats = stats.bind(n)
	return out


## Of the chunks of layer `layer` that are built now.
func stats(layer: int) -> Dictionary:
	var out := {"draws": 0}
	for n in NAMES.size():
		if (n == SUPPLY) == (layer == 1):
			out[NAMES[n].to_lower()] = 0
	for chunk: Vector2i in _counts[layer]:
		out["draws"] += (_nodes[layer][chunk] as Array).size()
		for n in NAMES.size():
			if (n == SUPPLY) == (layer == 1):
				out[NAMES[n].to_lower()] += int(_counts[layer][chunk][n])
	return out


## Whether a stretch is drawn at this quality.
func drawn(slice: Dictionary) -> bool:
	if small_things:
		return true
	if slice["kind"] == GROUP.SUPPLY:
		return slice["param"] in [TownFences.Supply.POLE_CONCRETE, TownFences.Supply.POLE_WOOD]
	return not rules.styles[slice["param"]].small


func _rect_of(chunk: Vector2i) -> Rect2:
	var side := CHUNK_UNITS * _mpu
	return Rect2(Vector2(chunk) * side, Vector2.ONE * side)


func _packed(slices: Array[Dictionary], n: int) -> Dictionary:
	return TownFenceItems.with_table(
		RoadFurnitureTexture.pack(slices, GROUPS[n], _texture_rules, _mpu, _ground)
	)


## The fences, walls and wires. Worker thread; {} when the chunk holds nothing.
func plan_chunk(chunk: Vector2i) -> Variant:
	var made := fences
	if made == null:
		return {}
	var rect := _rect_of(chunk)
	var slices := made.line_stretches(rect).filter(drawn)
	var spans := made.spans_in(rect) if small_things else []
	if slices.is_empty() and spans.is_empty():
		return {}
	var origin := Vector2(chunk) * CHUNK_UNITS
	return {
		"packs": {0: _packed(slices, 0), 1: _packed(slices, 1)},
		"wires": TownWireMesh.build(spans, rules, origin, _mpu, _ground),
	}


## The poles, pipes and stations. Worker thread; {} when the chunk holds nothing.
func plan_supply(chunk: Vector2i) -> Variant:
	var made := fences
	if made == null:
		return {}
	var slices := made.supply_stretches(_rect_of(chunk)).filter(drawn)
	return {} if slices.is_empty() else {"packs": {SUPPLY: _packed(slices, SUPPLY)}, "wires": null}


func build_chunk(chunk: Vector2i, plan: Variant) -> void:
	_build(0, chunk, plan)


func build_supply(chunk: Vector2i, plan: Variant) -> void:
	_build(1, chunk, plan)


func _build(layer: int, chunk: Vector2i, plan: Variant) -> void:
	_free(layer, chunk)
	var data: Dictionary = plan if plan is Dictionary else {}
	if data.is_empty():
		return
	_nodes[layer][chunk] = [] as Array[GeometryInstance3D]
	var counts := PackedInt32Array([0, 0, 0, 0])
	for n: int in data["packs"]:
		var packed: Dictionary = data["packs"][n]
		counts[n] = packed["instances"]
		if counts[n] == 0:
			continue
		var node := MultiMeshInstance3D.new()
		node.multimesh = GpuVegetationLayer.identity_multimesh(_meshes[n], counts[n])
		var material: ShaderMaterial = _materials[n].duplicate()
		material.set_shader_parameter(
			&"data", ImageTexture.create_from_image(RoadFurnitureTexture.image_of(packed))
		)
		material.set_shader_parameter(&"slice_count", packed["slices"])
		material.set_shader_parameter(&"table_at", packed["table"])
		node.material_override = material
		node.custom_aabb = packed["bounds"]
		_add(node, n, chunk)
	if data["wires"] != null:
		var node := MeshInstance3D.new()
		node.mesh = data["wires"]
		node.material_override = _materials[WIRES]
		node.position = Vector3(chunk.x, 0.0, chunk.y) * CHUNK_UNITS
		counts[WIRES] = 1
		_add(node, WIRES, chunk)
	_counts[layer][chunk] = counts


func _add(node: GeometryInstance3D, n: int, chunk: Vector2i) -> void:
	node.name = "%s_%d_%d" % [NAMES[n], chunk.x, chunk.y]
	node.cast_shadow = _shadow_of(n)
	# Measured to the middle of the chunk: its far corner is still seen at the range itself.
	node.visibility_range_end = MapScale.to_units(range_of(n)) + CHUNK_UNITS * 0.71
	add_child(node)
	(_nodes[1 if n == SUPPLY else 0][chunk] as Array).append(node)


func free_chunk(chunk: Vector2i) -> void:
	_free(0, chunk)


func free_supply(chunk: Vector2i) -> void:
	_free(1, chunk)


func _free(layer: int, chunk: Vector2i) -> void:
	for node: GeometryInstance3D in _nodes[layer].get(chunk, []):
		remove_child(node)
		node.queue_free()
	_nodes[layer].erase(chunk)
	_counts[layer].erase(chunk)
