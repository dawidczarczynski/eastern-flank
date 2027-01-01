class_name ModelMerge
extends RefCounted
## A unit model in a few draws (TASK-232, ADR 0037): `merge(root)` folds the parts of a built model
## (one MeshInstance3D per primitive group and material) into one mesh per pivot, drawn with one
## material (assets/shaders/unit_paint.gdshader), called by ModelParts.cached on the prototype.
## - A pivot is every plain Node3D of the tree (Turret, Gun, Barrel, Launcher, Pod, Actuator<i>,
##   Stabiliser<i>, Soldier<i>, Rig, Kneel, ...): what the pose code may move or hide. Parts
##   (MeshInstance3D) are rigid below their pivot.
## - Spinning pivots (SPIN_SLOTS: wheels, legs) turn about their local Z only; their parts stay in
##   the owner's mesh and the shader turns them (instance uniform `spin`).
## - Every pivot's mesh holds its whole subtree; the root's mesh therefore draws the whole model in
##   its built pose. A pivot posed away from its built pose (or hidden) is "detached": its own mesh
##   shows and its parts collapse in the meshes above it (instance uniform `detached`, one bit per
##   pivot). `sync(model)` sets that after every pose change (UnitModels.pose_*); a model at rest
##   is one draw plus its shadow.
## - Each part keeps its look: its material becomes a paint slot of the model's material (camo and
##   weathered paint, plain PBR, skin), the camo's `part_origin` point and normal are baked into the
##   vertices, and its levels of detail (MeshLods) are combined into the merged mesh's levels.
## Parts this cannot fold (an unknown material, a hidden part, more than MAX_SLOTS paints) stay as
## they are.

const PAINT_SHADER := preload("res://assets/shaders/unit_paint.gdshader")
const CAMO_SHADER := preload("res://assets/shaders/camo.gdshader")
const SKIN_SHADER := preload("res://assets/shaders/skin.gdshader")
## Paint slots of one model and vec4 rows per slot (unit_paint.gdshader's MAX_SLOTS and
## PAINT_TEXELS; the `paint` uniform array holds MAX_SLOTS * PAINT_TEXELS rows).
const MAX_SLOTS := 16
const PAINT_TEXELS := 11
const KIND_CAMO := 0.0
const KIND_PLAIN := 1.0
const KIND_SKIN := 2.0
## Pivots that may detach (the `detached` bits; float-exact in the shader).
const MAX_BITS := 24
## Pivots the pose code only turns about their local Z -> spin slot of the shader (1 = spin.x).
## Wheel<i> (UnitModels.pose_tank: all wheels one angle) by prefix, legs (pose_infantry) by name.
const WHEEL_PREFIX := "Wheel"
const SPIN_SLOTS := {"LegL": 2, "LegR": 3}
## Name of the merged mesh under each pivot.
const MESH_NAME := "Merged"
## Model metadata of a merged model: {"pivots": [[path, rest, bit, spin paths]], "meshes": [[path,
## owner bit (0 = always shown), spin paths]]}; paths relative to the model root.
const META := &"merged"
## Mesh-instance metadata: the paint material, applied by ModelParts.cached to each live copy.
const META_MATERIAL := &"paint_material"
## Model metadata of a live copy: META's paths resolved to its nodes and the instance parameters
## last set (`_live`), so `sync` looks nothing up by path and sets only what changed.
const META_LIVE := &"merged_live"
## Merged levels of detail: a level at least this much coarser (error) than the previous one, and
## at most this share of its triangles.
const LEVEL_STEP := 1.3
const MIN_GAIN := 0.9
const CUSTOM_FLAGS := (
	(Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
	| (Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT)
)
## Camo shader uniforms by paint row (see _paint_rows).
const CAMO_COLORS: Array[StringName] = [
	&"color_a", &"color_b", &"color_c", &"wear_color", &"dust_color", &"mud_color"
]
const CAMO_ROWS: Array = [
	[&"pattern_scale", &"base_roughness", &"metallic", &"pattern_mode"],
	[&"pattern_contrast", &"digital_cells", &"wear_amount", &"tint_amount"],
	[&"dust_amount", &"mud_height", &"mud_amount", &"ground_ao_height"],
	[&"streak_amount", &"fade", &"fabric", &"fabric_relief"],
]
## Properties of a StandardMaterial3D that do not change how it draws.
const IGNORED_PROPERTIES: Array[String] = [
	"resource_local_to_scene",
	"resource_path",
	"resource_name",
	"resource_scene_unique_id",
	"script",
	# The paint shader marks its pixels as solid too.
	"stencil_mode",
	"stencil_flags",
	"stencil_compare",
	"stencil_reference",
]

static var _meshes: Dictionary = {}  # geometry key -> ArrayMesh (shared by the factions)
static var _plain: Dictionary = {}  # StandardMaterial3D -> whether it is plain albedo / PBR
static var _shader_defaults: Dictionary = {}  # Shader -> `_defaults`
## Paint materials made so far (weak: a material dies with the last model using it), refreshed when
## their source materials change (`refresh`).
static var _paints: Array[WeakRef] = []


## Folds the parts of the built model `root` (at scale 1, not in a tree) into one mesh per pivot
## and records what `sync` needs; a model without foldable parts is left as it is.
static func merge(root: Node3D) -> void:
	var state := {"pivots": [], "parts": [], "paints": []}
	state["pivots"].append(_pivot(root, -1, NodePath("."), true))
	_walk(state, root, root, 0, Transform3D.IDENTITY, null, Vector3.ZERO, Basis.IDENTITY)
	var parts: Array = state["parts"]
	if parts.is_empty():
		return
	var pivots: Array = state["pivots"]
	_assign_bits(pivots)
	var material := _paint_material(state["paints"])
	var meshes: Array = []
	for index in pivots.size():
		var pivot: Dictionary = pivots[index]
		if index > 0 and pivot["bit"] == 0 and not pivot["always"]:
			continue
		var members := _members(pivots, parts, index)
		if members.is_empty():
			continue
		var instance := MeshInstance3D.new()
		instance.name = MESH_NAME
		instance.mesh = _mesh(parts, index, members)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		instance.visible = index == 0 or pivot["always"]
		instance.set_meta(META_MATERIAL, material)
		var node: Node3D = pivot["node"]
		node.add_child(instance)
		var owner_bit: int = 0 if index == 0 or pivot["always"] else pivot["bit"]
		meshes.append([root.get_path_to(instance), owner_bit, pivot["spins"]])
	for part: Dictionary in parts:
		var instance: MeshInstance3D = part["instance"]
		instance.get_parent().remove_child(instance)
		instance.free()
	var recorded: Array = []
	for index in range(1, pivots.size()):
		var pivot: Dictionary = pivots[index]
		var bits: int = pivot["bit"]
		if bits == 0 and pivot["has_parts"] and not pivot["always"]:
			bits = _nearest_bits(pivots, index)
		if bits != 0:
			recorded.append([pivot["path"], pivot["rest"], bits, pivot["spins"]])
	root.set_meta(META, {"pivots": recorded, "meshes": meshes})


## Shows and hides the merged meshes of `model` (a merged model's root, or the node above it) for
## its current pose: a pivot away from its built pose, hidden, or whose own spinning parts turn is
## drawn by its own mesh. Also passes the wheel and leg angles. No-op for a model without merging.
static func sync(model: Node3D) -> void:
	var root := model
	if not root.has_meta(META):
		root = model.get_node_or_null("Model") as Node3D
		if root == null or not root.has_meta(META):
			return
	var live := _live(root)
	var detached := 0
	for pivot: Array in live["pivots"]:
		var node: Variant = pivot[0]
		if (
			not is_instance_valid(node)
			or not (node as Node3D).visible
			or not (node as Node3D).transform.is_equal_approx(pivot[1])
			or _spin_of(pivot[3]) != Vector3.ZERO
		):
			detached |= pivot[2]
	for entry: Array in live["meshes"]:
		var instance: MeshInstance3D = entry[0]
		var bit: int = entry[1]
		var shown := bit == 0 or (detached & bit) != 0
		if instance.visible != shown:
			instance.visible = shown
		if not shown:
			continue
		if entry[3] != detached:
			entry[3] = detached
			instance.set_instance_shader_parameter(&"detached", float(detached))
		if entry[2].is_empty():
			continue
		var spin := _spin_of(entry[2])
		if entry[4] != spin:
			entry[4] = spin
			instance.set_instance_shader_parameter(&"spin", spin)


## The live nodes of the merged model `root` (built on its first `sync`, again if `root` is a
## duplicate of a synced model): {"root", "pivots": [[node, rest, bits, spin nodes]], "meshes":
## [[instance, owner bit, spin nodes (empty = none), detached set, spin set]]}.
static func _live(root: Node3D) -> Dictionary:
	if root.has_meta(META_LIVE):
		var cached: Dictionary = root.get_meta(META_LIVE)
		if cached["root"] == root:
			return cached
	var info: Dictionary = root.get_meta(META)
	var pivots: Array = []
	for pivot: Array in info["pivots"]:
		var node := root.get_node_or_null(pivot[0]) as Node3D
		pivots.append([node, pivot[1], pivot[2], _spin_nodes(root, pivot[3])])
	var meshes: Array = []
	for entry: Array in info["meshes"]:
		var instance := root.get_node_or_null(entry[0]) as MeshInstance3D
		if instance != null:
			meshes.append([instance, entry[1], _spin_nodes(root, entry[2]), -1, Vector3.INF])
	var live := {"root": root, "pivots": pivots, "meshes": meshes}
	root.set_meta(META_LIVE, live)
	return live


## The spinning pivots at `paths` (per spin slot, null = none); empty when there are none.
static func _spin_nodes(root: Node3D, paths: Array) -> Array:
	var nodes: Array = []
	var any := false
	for path: Variant in paths:
		var node: Node3D = root.get_node_or_null(path) as Node3D if path is NodePath else null
		nodes.append(node)
		any = any or node != null
	return nodes if any else []


## Makes the paint rows of every paint material again from its source materials (after one of them
## changed, e.g. ModelParts.set_fabric).
static func refresh() -> void:
	_prune_paints()
	for ref in _paints:
		var material := ref.get_ref() as ShaderMaterial
		material.set_shader_parameter(&"paint", _paint_rows(material.get_meta(&"sources")))


## Puts the paint shader of the look in use on `material` (battle look: its SCENE_LOOK variant with
## muddy hulls, TASK-317f); a model copied after the battle ended is drawn with the shipped one
## again.
static func use_look(material: Material) -> void:
	if is_paint(material):
		var shader := SceneGround.shader_of(PAINT_SHADER)
		if (material as ShaderMaterial).shader != shader:
			(material as ShaderMaterial).shader = shader


## Whether `material` is one ModelMerge draws merged parts with.
static func is_paint(material: Material) -> bool:
	var shaded := material as ShaderMaterial
	return shaded != null and SceneGround.is_variant(shaded.shader, PAINT_SHADER)


## Forgets the merged meshes (tests timing a cold build); live models keep theirs.
static func clear_cache() -> void:
	_meshes.clear()
	_prune_paints()


## Drops the paint materials no model uses any more.
static func _prune_paints() -> void:
	var alive: Array[WeakRef] = []
	for ref in _paints:
		if ref.get_ref() != null:
			alive.append(ref)
	_paints = alive


# --- Collecting -----------------------------------------------------------------------------------


static func _pivot(node: Node3D, parent: int, path: NodePath, shown: bool) -> Dictionary:
	return {
		"node": node,
		"parent": parent,
		"path": path,
		"rest": node.transform,
		"always": not shown,  # hidden when built: never folded into the meshes above
		"bit": 0,
		"spins": [null, null, null],  # paths of the spin pivots it owns, per spin slot
		"has_parts": false,
		"direct": false,  # parts of its own (not only below other pivots)
	}


## Collects the parts below `node`: `pivot` = index of the pivot they belong to, `to_pivot` =
## `node`'s transform in that pivot's space, `spin` = the spinning pivot they are under (or null)
## with its origin `spin_at` in the pivot's space, `to_root` = basis to the model (LOD scale).
static func _walk(
	state: Dictionary,
	root: Node3D,
	node: Node3D,
	pivot: int,
	to_pivot: Transform3D,
	spin: Node3D,
	spin_at: Vector3,
	to_root: Basis
) -> void:
	var pivots: Array = state["pivots"]
	for child in node.get_children():
		var spatial := child as Node3D
		if spatial == null:
			continue
		var t := to_pivot * spatial.transform
		var basis := to_root * spatial.basis
		var instance := spatial as MeshInstance3D
		if instance != null:
			var slots := _slots(state, instance)
			if instance.get_child_count() == 0 and not slots.is_empty():
				var spin_slot := _spin_slot(spin) if spin != null else 0
				(
					state["parts"]
					. append(
						{
							"instance": instance,
							"pivot": pivot,
							"transform": t,
							"slots": slots,
							"spin": spin_slot,
							"spin_at": spin_at,
							"scale": _max_scale(basis),
						}
					)
				)
				pivots[pivot]["direct"] = true
				_mark_parts(pivots, pivot)
				continue
			_walk(state, root, spatial, pivot, t, spin, spin_at, basis)
			continue
		var slot := _spin_slot(spatial)
		if spin == null and slot > 0 and spatial.visible and spatial.basis == Basis.IDENTITY:
			var spins: Array = pivots[pivot]["spins"]
			if spins[slot - 1] == null:
				spins[slot - 1] = root.get_path_to(spatial)
			_walk(state, root, spatial, pivot, t, spatial, t.origin, basis)
			continue
		var shown: bool = spatial.visible and not pivots[pivot]["always"]
		pivots.append(_pivot(spatial, pivot, root.get_path_to(spatial), shown))
		_walk(
			state, root, spatial, pivots.size() - 1, Transform3D.IDENTITY, null, Vector3.ZERO, basis
		)


static func _spin_slot(node: Node3D) -> int:
	var name := String(node.name)
	if name.begins_with(WHEEL_PREFIX) and name.substr(WHEEL_PREFIX.length()).is_valid_int():
		return 1
	return SPIN_SLOTS.get(name, 0)


static func _mark_parts(pivots: Array, index: int) -> void:
	while index >= 0 and not pivots[index]["has_parts"]:
		pivots[index]["has_parts"] = true
		index = pivots[index]["parent"]


## A bit for every pivot that can be folded into the meshes above it (shown when built, with parts
## of its own), in tree order; pivots beyond MAX_BITS keep their own mesh always shown. A pivot with
## parts only below other pivots (Soldier<i> above its Rig) gets no bit and no mesh: when it moves,
## the pivots below it detach instead (`_nearest_bits`).
static func _assign_bits(pivots: Array) -> void:
	var next := 0
	for index in range(1, pivots.size()):
		var pivot: Dictionary = pivots[index]
		if not pivot["direct"] or pivot["always"]:
			continue
		if next < MAX_BITS:
			pivot["bit"] = 1 << next
			next += 1
		else:
			pivot["always"] = true


## Bits of the pivots with a bit nearest below pivot `index` (none between).
static func _nearest_bits(pivots: Array, index: int) -> int:
	var bits := 0
	for other in range(index + 1, pivots.size()):
		var at: int = pivots[other]["parent"]
		var clear := true
		while at != index and at > 0:
			if pivots[at]["bit"] != 0:
				clear = false
				break
			at = pivots[at]["parent"]
		if at == index and clear:
			bits |= pivots[other]["bit"]
	return bits


## The parts drawn by pivot `index`'s mesh: [part index, bits of the pivots between, transform to
## the pivot] for each part below it that no unfoldable pivot separates from it.
static func _members(pivots: Array, parts: Array, index: int) -> Array:
	var result: Array = []
	for p in parts.size():
		var part: Dictionary = parts[p]
		var bits := 0
		var t: Transform3D = part["transform"]
		var at: int = part["pivot"]
		var ok := true
		while at != index:
			if at <= 0:
				ok = false
				break
			var pivot: Dictionary = pivots[at]
			if pivot["always"]:
				ok = false
				break
			bits |= pivot["bit"]
			t = (pivot["rest"] as Transform3D) * t
			at = pivot["parent"]
		if ok:
			result.append([p, bits, t])
	return result


## Paint slots of `instance`'s surfaces (empty when it cannot be folded).
static func _slots(state: Dictionary, instance: MeshInstance3D) -> Array[int]:
	var slots: Array[int] = []
	var mesh := instance.mesh as ArrayMesh
	if (
		mesh == null
		or not instance.visible
		or instance.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		or instance.material_overlay != null
		or instance.transparency != 0.0
		or mesh.get_blend_shape_count() > 0
	):
		return slots
	var paints: Array = state["paints"]
	for surface in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			return [] as Array[int]
		var material: Material = instance.get_meta(&"camo_material", instance.material_override)
		if material == null:
			material = mesh.surface_get_material(surface)
		if not _foldable(material):
			return [] as Array[int]
		var slot := paints.find(material)
		if slot < 0:
			if paints.size() >= MAX_SLOTS:
				return [] as Array[int]
			paints.append(material)
			slot = paints.size() - 1
		slots.append(slot)
	return slots


## Whether parts with `material` can be drawn by the paint shader without a visible change.
static func _foldable(material: Material) -> bool:
	if material == null or material.next_pass != null or material.render_priority != 0:
		return false
	var shaded := material as ShaderMaterial
	if shaded != null:
		return shaded.shader == CAMO_SHADER or shaded.shader == SKIN_SHADER
	var standard := material as StandardMaterial3D
	return standard != null and _is_plain(standard)


## Whether `material` only sets albedo colour, roughness and metallic (everything else default).
static func _is_plain(material: StandardMaterial3D) -> bool:
	if _plain.has(material):
		return _plain[material]
	var reference := StandardMaterial3D.new()
	reference.albedo_color = material.albedo_color
	reference.roughness = material.roughness
	reference.metallic = material.metallic
	var plain := true
	for property in material.get_property_list():
		var name: String = property["name"]
		if not (property["usage"] & PROPERTY_USAGE_STORAGE) or name in IGNORED_PROPERTIES:
			continue
		if material.get(name) != reference.get(name):
			plain = false
			break
	_plain[material] = plain
	return plain


static func _max_scale(basis: Basis) -> float:
	var scale := basis.get_scale().abs()
	return maxf(scale.x, maxf(scale.y, scale.z))


# --- Paint ----------------------------------------------------------------------------------------


static func _paint_material(paints: Array) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = PAINT_SHADER
	material.set_meta(&"sources", paints)
	material.set_shader_parameter(&"paint", _paint_rows(paints))
	_paints.append(weakref(material))
	return material


## The `paint` uniform of unit_paint.gdshader: PAINT_TEXELS rows per slot (colours linear).
static func _paint_rows(paints: Array) -> PackedVector4Array:
	var rows := PackedVector4Array()
	rows.resize(MAX_SLOTS * PAINT_TEXELS)
	for slot in paints.size():
		var base := slot * PAINT_TEXELS
		var material: Material = paints[slot]
		var shaded := material as ShaderMaterial
		if shaded != null and shaded.shader == CAMO_SHADER:
			for i in CAMO_COLORS.size():
				rows[base + i] = _linear(_param(shaded, CAMO_COLORS[i]))
			for i in CAMO_ROWS.size():
				var names: Array = CAMO_ROWS[i]
				rows[base + 6 + i] = Vector4(
					float(_param(shaded, names[0])),
					float(_param(shaded, names[1])),
					float(_param(shaded, names[2])),
					float(_param(shaded, names[3]))
				)
			rows[base + 10] = Vector4(float(_param(shaded, &"mask_ao")), KIND_CAMO, 0.0, 0.0)
		elif shaded != null:
			rows[base] = _linear(_param(shaded, &"albedo"))
			rows[base + 6] = Vector4(0.0, float(_param(shaded, &"roughness")), 0.0, 0.0)
			rows[base + 10] = Vector4(0.0, KIND_SKIN, 0.0, 0.0)
		else:
			var standard := material as StandardMaterial3D
			rows[base] = _linear(standard.albedo_color)
			rows[base + 6] = Vector4(0.0, standard.roughness, standard.metallic, 0.0)
			rows[base + 10] = Vector4(0.0, KIND_PLAIN, 0.0, 0.0)
	return rows


## A shader material's parameter, or the shader's default when the material does not set it
## (numbers as float, vectors as Color).
static func _param(material: ShaderMaterial, name: StringName) -> Variant:
	var value: Variant = material.get_shader_parameter(name)
	if value == null:
		value = _defaults(material.shader).get(name, 0.0)
	if value is int or value is bool:
		return float(value)
	return value


## The default values written in `shader`'s code ({name: float or Color}); the renderer's own
## (RenderingServer.shader_get_parameter_default) is empty without a GPU (headless tests).
static func _defaults(shader: Shader) -> Dictionary:
	if _shader_defaults.has(shader):
		return _shader_defaults[shader]
	var found := {}
	var uniform := RegEx.create_from_string(
		"uniform\\s+\\w+\\s+(\\w+)\\s*(?::[^=;]*)?=\\s*([^;]+);"
	)
	for match in uniform.search_all(shader.code):
		var text := match.get_string(2).strip_edges()
		var inside := text.substr(text.find("(") + 1) if text.begins_with("vec") else text
		var numbers := RegEx.create_from_string("-?[0-9]*\\.?[0-9]+").search_all(inside)
		if text.begins_with("vec") and numbers.size() >= 3:
			var alpha := float(numbers[3].get_string()) if numbers.size() > 3 else 1.0
			found[StringName(match.get_string(1))] = Color(
				float(numbers[0].get_string()),
				float(numbers[1].get_string()),
				float(numbers[2].get_string()),
				alpha
			)
		elif text.is_valid_float() or text.is_valid_int():
			found[StringName(match.get_string(1))] = float(text)
	_shader_defaults[shader] = found
	return found


## An sRGB colour (`source_color` uniform / albedo) as the linear vec4 the shader gets.
static func _linear(value: Variant) -> Vector4:
	var color: Color
	if value is Color:
		color = value
	elif value is Vector4:
		var v: Vector4 = value
		color = Color(v.x, v.y, v.z, v.w)
	elif value is Plane:
		var p: Plane = value
		color = Color(p.x, p.y, p.z, p.d)
	else:
		color = Color.WHITE
	var linear := color.srgb_to_linear()
	return Vector4(linear.r, linear.g, linear.b, linear.a)


# --- Meshes ---------------------------------------------------------------------------------------


## The merged mesh of pivot `index` (shared between models with the same parts and paint slots).
static func _mesh(parts: Array, index: int, members: Array) -> ArrayMesh:
	var key_parts: Array = []
	for member: Array in members:
		var part: Dictionary = parts[member[0]]
		var instance: MeshInstance3D = part["instance"]
		(
			key_parts
			. append(
				[
					instance.mesh.get_instance_id(),
					member[1],
					member[2],
					part["slots"],
					_own_spin(part, index),
					part["spin_at"],
					instance.get_meta(&"part_origin", Vector3.ZERO),
					snappedf(part["scale"], 1e-4),
				]
			)
		)
	var key := str(key_parts).sha256_text()
	if not _meshes.has(key):
		_meshes[key] = _build_mesh(parts, index, members)
	return _meshes[key]


## Spin slot of `part` inside pivot `index`'s mesh: its own when the spinning pivot belongs to
## that pivot, else 0 (a folded pivot's wheels or legs are only folded while they stand still).
static func _own_spin(part: Dictionary, index: int) -> int:
	return part["spin"] if part["pivot"] == index else 0


static func _build_mesh(parts: Array, index: int, members: Array) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var custom0 := PackedFloat32Array()
	var custom1 := PackedFloat32Array()
	var custom2 := PackedFloat32Array()
	var custom3 := PackedFloat32Array()
	var full := PackedInt32Array()
	# Per surface of every part: [full indices, {error in merged units: indices}], both already
	# offset to the part's vertices in the merged arrays.
	var pieces: Array = []
	for member: Array in members:
		var part: Dictionary = parts[member[0]]
		var instance: MeshInstance3D = part["instance"]
		var t: Transform3D = member[2]
		var scale := _max_scale(t.basis)
		var normal_basis := t.basis.inverse().transposed()
		var up := (t.basis * Vector3.UP).normalized()
		var origin: Vector3 = instance.get_meta(&"part_origin", Vector3.ZERO)
		var spin := _own_spin(part, index)
		var spin_at: Vector3 = part["spin_at"] if spin > 0 else Vector3.ZERO
		var surfaces := MeshLods.surfaces(instance.mesh as ArrayMesh, part["scale"])
		var slots: Array[int] = part["slots"]
		for surface in surfaces.size():
			var arrays: Array = surfaces[surface][0]
			var lods: Dictionary = surfaces[surface][1]
			var local := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
			var count := local.size()
			var offset := vertices.size()
			vertices.append_array(t * local)
			if arrays[Mesh.ARRAY_NORMAL] != null:
				normals.append_array(
					_turned_normals(normal_basis, arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array)
				)
			else:
				normals.append_array(_filled_vectors(up, count))
			if arrays[Mesh.ARRAY_COLOR] != null:
				colors.append_array(arrays[Mesh.ARRAY_COLOR])
			else:
				colors.append_array(_filled_colors(Color.WHITE, count))
			var painted := Transform3D(Basis.IDENTITY, origin) * local
			custom0.append_array(painted.to_byte_array().to_float32_array())
			var code := slots[surface] + MAX_SLOTS * spin
			custom1.append_array(_repeated([up.x, up.y, up.z, float(code)], count))
			custom2.append_array(
				_repeated([spin_at.x, spin_at.y, spin_at.z, float(member[1])], count)
			)
			var material: Material = instance.get_meta(&"camo_material", instance.material_override)
			var skin := origin if material is ShaderMaterial else Vector3.ZERO
			custom3.append_array(_repeated([skin.x, skin.y, skin.z], count))
			var indices := arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
			if indices == null or indices.is_empty():
				indices = PackedInt32Array(range(count))
			var mirrored := t.basis.determinant() < 0.0
			if mirrored:
				indices = _flipped(indices)
			var levels := {}
			for error: float in lods:
				var level: PackedInt32Array = _flipped(lods[error]) if mirrored else lods[error]
				levels[error * scale] = _offset(level, offset)
			var shifted := _offset(indices, offset)
			pieces.append([shifted, levels])
			full.append_array(shifted)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_CUSTOM0] = custom0
	arrays[Mesh.ARRAY_CUSTOM1] = custom1
	arrays[Mesh.ARRAY_CUSTOM2] = custom2
	arrays[Mesh.ARRAY_CUSTOM3] = custom3
	arrays[Mesh.ARRAY_INDEX] = full
	var merged_lods := _merged_levels(pieces, full.size())
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], merged_lods, CUSTOM_FLAGS)
	var errors := merged_lods.keys()
	errors.sort()
	var listed := PackedFloat32Array()
	for error: float in errors:
		listed.append(error)
		listed.append((merged_lods[error] as PackedInt32Array).size() / 3)
	mesh.set_meta(MeshLods.META_LOD_COUNT, errors.size())
	mesh.set_meta(MeshLods.META_LOD_LEVELS, listed)
	return mesh


## Levels of the merged mesh: for each error some part has a level at (thinned to LEVEL_STEP),
## every part at its coarsest level within that error – what it drew on its own at that distance.
static func _merged_levels(pieces: Array, full_size: int) -> Dictionary:
	var all := {}
	for piece: Array in pieces:
		for error: float in piece[1]:
			all[error] = true
	var errors := all.keys()
	errors.sort()
	var result := {}
	var last_error := 0.0
	var last_size := full_size
	for error: float in errors:
		if last_error > 0.0 and error < last_error * LEVEL_STEP:
			continue
		var indices := PackedInt32Array()
		for piece: Array in pieces:
			var chosen: PackedInt32Array = piece[0]
			var chosen_error := 0.0
			var levels: Dictionary = piece[1]
			for level_error: float in levels:
				if level_error <= error * 1.0001 and level_error > chosen_error:
					chosen_error = level_error
					chosen = levels[level_error]
			indices.append_array(chosen)
		if indices.size() <= last_size * MIN_GAIN and not indices.is_empty():
			result[error] = indices
			last_error = error
			last_size = indices.size()
	return result


## `indices` + `offset`.
static func _offset(indices: PackedInt32Array, offset: int) -> PackedInt32Array:
	if offset == 0:
		return indices
	var result := PackedInt32Array()
	result.resize(indices.size())
	for i in indices.size():
		result[i] = indices[i] + offset
	return result


## `normals` turned by `normal_basis` (the inverse transpose of the part's basis), unit length.
static func _turned_normals(normal_basis: Basis, normals: PackedVector3Array) -> PackedVector3Array:
	var turned := Transform3D(normal_basis, Vector3.ZERO) * normals
	if normal_basis.get_scale().is_equal_approx(Vector3.ONE):
		return turned
	for i in turned.size():
		turned[i] = turned[i].normalized()
	return turned


## Triangles `indices` wound the other way (a mirrored part: its winding flips with it).
static func _flipped(indices: PackedInt32Array) -> PackedInt32Array:
	var result := indices.duplicate()
	for i in range(0, result.size() - 2, 3):
		result[i + 1] = indices[i + 2]
		result[i + 2] = indices[i + 1]
	return result


## `values` repeated `count` times.
static func _repeated(values: Array, count: int) -> PackedFloat32Array:
	var result := PackedFloat32Array(values)
	var size := values.size() * count
	if count <= 0:
		return PackedFloat32Array()
	while result.size() < size:
		result.append_array(result)
	result.resize(size)
	return result


static func _filled_vectors(value: Vector3, count: int) -> PackedVector3Array:
	var result := PackedVector3Array()
	result.resize(count)
	result.fill(value)
	return result


static func _filled_colors(value: Color, count: int) -> PackedColorArray:
	var result := PackedColorArray()
	result.resize(count)
	result.fill(value)
	return result


## Angles (rad, about Z) of the spinning pivots `nodes` (per spin slot, null = none).
static func _spin_of(nodes: Array) -> Vector3:
	var result := Vector3.ZERO
	for slot in nodes.size():
		var node: Variant = nodes[slot]
		if is_instance_valid(node):
			result[slot] = (node as Node3D).rotation.z
	return result
