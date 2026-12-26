class_name TreeField
extends Node3D
## The trees of a MapView (TASK-060): the planned trees (ScatterPlanner) are grouped into
## CHUNK_SIZE x CHUNK_SIZE world-unit chunks (built and freed around the camera by the
## ChunkManager, TASK-072b, through FoliageChunks); each chunk gets one MultiMeshInstance3D per
## species x variant that has instances, with its origin at the chunk centre (visibility ranges
## measure from the node origin, so whole chunks switch), and one impostor node.
## The ranges are metres scaled by each species' real height (TASK-135, ADR 0026,
## VegetationRanges): LOD0 (TreeMeshes.lod0: bark + leaf cards; `true_bands`, handed over per tree
## in the vertex shader) up to the full range, then the chunk's impostor node (TreeImpostors, all
## species) up to the impostor range – where the canopy shell takes over on forest tiles – or, off
## the forest, until the impostor is under a couple of pixels. The nodes' visibility ranges only
## cull whole chunks: RANGE_SLACK wider than the bands. Trees stand on the drawn near surface
## (`ground`), sunk by a few decimetres.
## Species, variant and per-instance colour / wind phase come from TreeSpecies.pick.

enum Lod { NEAR, IMPOSTOR }

const CHUNK_SIZE := 8.0
## A node's visibility range (measured from the chunk centre at y = 0) reaches this much past the
## switch band of its trees (measured per tree): no tree is farther from its chunk's centre.
const RANGE_SLACK := 8.0
const LEAF_TEXTURE_SIZE := 128
## Low ground cover: no shadow casting.
const NO_SHADOW_SPECIES := [&"undergrowth"]
## Height of the dead leaves under a crown over the ground (SceneTreeMeshes).
const LITTER_OVER_M := 0.05
## The scrub species (sunk by scrub_sink_m, no LOD2-like impostor range on the canopy).
const SCRUB_SPECIES: Array[StringName] = [&"shrub", &"undergrowth"]
const CLUSTER_SEED := 11
const NEEDLE_SEED := 23
const BARK_TEXTURE_PATH := "res://assets/textures/bark/bark_oak_ambientcg_Bark012.jpg"
const BARK_TEXTURE_PATHS := {
	&"pine": "res://assets/textures/bark/bark_conifer_ambientcg_Bark014.jpg",
	&"spruce": "res://assets/textures/bark/bark_conifer_ambientcg_Bark014.jpg",
	&"birch": "res://assets/textures/bark/bark_birch_ambientcg_Bark009.jpg",
}
const BARK_TEXTURE_SIZE := 512
const SHADER := preload("res://assets/shaders/foliage.gdshader")
## Species leaf colours (sRGB) and bark colours; the instance variation shifts them.
const LEAF_COLORS := {
	&"pine": Color("#41623f"),
	&"spruce": Color("#30503a"),
	&"birch": Color("#8fa94e"),
	&"oak": Color("#628538"),
	&"alder": Color("#557c36"),
	&"shrub": Color("#6a8c3a"),
	&"undergrowth": Color("#86a043"),
}
const BARK_COLORS := {
	&"pine": Color("#6e4c34"),
	&"spruce": Color("#4c3c2e"),
	&"birch": Color("#d6d2c4"),
	&"oak": Color("#4c3e2e"),
	&"alder": Color("#57493a"),
	&"shrub": Color("#5a4632"),
	&"undergrowth": Color("#4a4a30"),
}
## Shader defaults of lod_band_in / lod_band_out: always in, never out.
const NO_LOD_IN := Vector2(-2.0, -1.0)
const NO_LOD_OUT := Vector2(1.0e8, 1.0e9)
## MultiMesh buffer floats per tree: TRANSFORM_3D (12) and the custom data (4).
const BUFFER_STRIDE := 16

static var _textures: Dictionary = {}
static var _bark_textures: Dictionary = {}
static var _bark_means: Dictionary = {}
## "species:variant" -> LOD0 model size (scale 1), filled by prime_sizes().
static var _model_sizes: Dictionary = {}

var _planned := 0
var _materials: Dictionary = {}
var _impostor_material: ShaderMaterial
var _nodes: Dictionary = {Lod.NEAR: [], Lod.IMPOSTOR: []}
## Node -> its MultiMesh buffer (the headless dummy renderer keeps no MultiMesh instance data, so
## tests and statistics read the transforms here).
var _local_transforms: Dictionary = {}
## Vector2i chunk -> Array[MultiMeshInstance3D] of the built chunks, and their tree counts.
var _chunk_nodes: Dictionary = {}
var _chunk_counts: Dictionary = {}


## Builds the chunk nodes for all the trees at once (ScatterPlanner tree dictionaries). The
## chunked world (TASK-072b, FoliageChunks) uses plan_chunk / build_chunk / free_chunk instead.
func setup(trees: Array) -> void:
	clear()
	var by_chunk: Dictionary = {}  # chunk -> trees
	for tree: Dictionary in trees:
		(by_chunk.get_or_add(chunk_of(tree["position"]), []) as Array).append(tree)
	var chunks := by_chunk.keys()
	chunks.sort()
	for chunk: Vector2i in chunks:
		build_chunk(chunk, plan_chunk(chunk, by_chunk[chunk]))


## Frees every chunk.
func clear() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	_nodes = {Lod.NEAR: [], Lod.IMPOSTOR: []}
	_local_transforms.clear()
	_chunk_nodes.clear()
	_chunk_counts.clear()
	_planned = 0


## The MultiMesh groups of one chunk's trees: {"count": trees, "groups": [{key, species,
## variant, lod, count, buffer (PackedFloat32Array: MultiMesh TRANSFORM_3D relative to the chunk
## centre + custom data, BUFFER_STRIDE floats per tree)}]}, sorted by key; the impostors of the
## chunk are one extra group ({lod: IMPOSTOR, buffer: TreeImpostors.buffer}).
## Pure (TreeSpecies.pick and VisualScale only; prime_sizes() first when it runs on a worker
## thread). `ground` (Callable(x, z) -> float, thread-safe) re-seats the trees on the drawn near
## surface, `canopy` (Callable(position) -> bool) tells the trees on forest tiles (their
## impostors end where the canopy shell starts).
static func plan_chunk(
	chunk: Vector2i, trees: Array, ground := Callable(), canopy := Callable()
) -> Dictionary:
	var groups: Dictionary = {}
	var origin := chunk_center(chunk)
	var vegetation := LookPreset.vegetation()
	var impostors: Array = []
	for tree: Dictionary in trees:
		var pick := TreeSpecies.pick(tree)
		var transform := tree_transform(tree, pick["species"], pick["variant"])
		var p: Vector3 = tree["position"]
		var custom: Color = pick["custom"]
		if ground.is_valid():
			transform.origin.y = ground.call(p.x, p.z) - sink(pick["species"], vegetation)
		impostors.append(
			_impostor_entry(tree, pick, transform, canopy.is_valid() and canopy.call(p), vegetation)
		)
		var local := Transform3D(transform.basis, transform.origin - origin)
		var key := "%d_%d_%s_%d" % [chunk.x, chunk.y, pick["species"], pick["variant"]]
		if not groups.has(key):
			groups[key] = {
				"key": key,
				"species": pick["species"],
				"variant": pick["variant"],
				"lod": Lod.NEAR,
				"local": [] as Array[Transform3D],
				"customs": [],
			}
		var group: Dictionary = groups[key]
		(group["local"] as Array[Transform3D]).append(local)
		(group["customs"] as Array).append(custom)
	var keys := groups.keys()
	keys.sort()
	var sorted: Array = []
	for key: String in keys:
		var group: Dictionary = groups[key]
		group["buffer"] = instance_buffer(group["local"], group["customs"])
		group["count"] = (group["local"] as Array).size()
		group.erase("customs")
		group.erase("local")
		sorted.append(group)
	if not impostors.is_empty():
		(
			sorted
			. append(
				{
					"key": "%d_%d_impostor" % [chunk.x, chunk.y],
					"species": &"impostor",
					"variant": 0,
					"lod": Lod.IMPOSTOR,
					"buffer": TreeImpostors.buffer(impostors, origin),
					"count": impostors.size(),
				}
			)
		)
	return {"count": trees.size(), "groups": sorted}


## How far (world units) a planted item of `species` sinks into the drawn ground at real scale.
static func sink(species: StringName, vegetation: Dictionary) -> float:
	var metres: float = (
		vegetation["scrub_sink_m"] if species in SCRUB_SPECIES else vegetation["tree_sink_m"]
	)
	return MapScale.to_units(metres)


## The impostor of a planned tree (TreeImpostors.entry): from its full range on to its impostor
## range on forest tiles (the canopy shell beyond) or its vanish range elsewhere.
static func _impostor_entry(
	tree: Dictionary,
	pick: Dictionary,
	transform: Transform3D,
	on_canopy: bool,
	vegetation: Dictionary
) -> Array:
	var species: StringName = pick["species"]
	var size := model_size(species, pick["variant"])
	var height_m := VegetationRanges.species_height_m(species)
	var full := VegetationRanges.full_range(height_m, vegetation)
	var out := (
		VegetationRanges.impostor_range(height_m, vegetation)
		if on_canopy and species not in SCRUB_SPECIES
		else VegetationRanges.vanish_range(height_m, vegetation)
	)
	var s: float = tree["scale"] * VisualScale.tree_size(species, pick["variant"])
	var h: float = tree["height_scale"] * VisualScale.tree_size(species, pick["variant"])
	return TreeImpostors.entry(
		species,
		pick["variant"],
		transform.origin,
		maxf(size.x, size.z) * s,
		size.y * h,
		pick["custom"],
		full,
		out
	)


## MultiMesh buffer of TRANSFORM_3D instances with custom data (BUFFER_STRIDE floats each).
static func instance_buffer(local: Array[Transform3D], customs: Array) -> PackedFloat32Array:
	var buffer := PackedFloat32Array()
	buffer.resize(local.size() * BUFFER_STRIDE)
	for i in local.size():
		var b := local[i].basis
		var o := local[i].origin
		var custom: Color = customs[i]
		var k := i * BUFFER_STRIDE
		buffer[k] = b.x.x
		buffer[k + 1] = b.y.x
		buffer[k + 2] = b.z.x
		buffer[k + 3] = o.x
		buffer[k + 4] = b.x.y
		buffer[k + 5] = b.y.y
		buffer[k + 6] = b.z.y
		buffer[k + 7] = o.y
		buffer[k + 8] = b.x.z
		buffer[k + 9] = b.y.z
		buffer[k + 10] = b.z.z
		buffer[k + 11] = o.z
		buffer[k + 12] = custom.r
		buffer[k + 13] = custom.g
		buffer[k + 14] = custom.b
		buffer[k + 15] = custom.a
	return buffer


## Fills the lazy caches plan_chunk reads (the model heights), so worker threads only read them.
static func prime_sizes() -> void:
	for species: StringName in SCRUB_SPECIES + TreeSpecies.all():
		for variant in TreeMeshes.VARIANTS:
			VisualScale.tree_size(species, variant)
			model_size(species, variant)
	TreeImpostors.prime()


## Drops the cached model sizes (SceneTrees.use).
static func reset_models() -> void:
	_model_sizes.clear()


## Size of a species' LOD0 model (scale 1), cached (prime_sizes() fills it on the main thread).
static func model_size(species: StringName, variant: int) -> Vector3:
	var key := "%s:%d" % [species, variant]
	if not _model_sizes.has(key):
		_model_sizes[key] = TreeMeshes.lod0(species, variant).get_aabb().size
	return _model_sizes[key]


## Adds the nodes of a planned chunk (main thread).
func build_chunk(chunk: Vector2i, plan: Dictionary) -> void:
	free_chunk(chunk)
	var nodes: Array[MultiMeshInstance3D] = []
	for group: Dictionary in plan["groups"]:
		nodes.append(_add_group(chunk, group))
	_chunk_nodes[chunk] = nodes
	_chunk_counts[chunk] = plan["count"]
	_planned += plan["count"]


## Drops the nodes of `chunk`.
func free_chunk(chunk: Vector2i) -> void:
	if not _chunk_nodes.has(chunk):
		return
	for node: MultiMeshInstance3D in _chunk_nodes[chunk]:
		for lod: Lod in _nodes:
			(_nodes[lod] as Array).erase(node)
		_local_transforms.erase(node)
		remove_child(node)
		node.queue_free()
	_planned -= _chunk_counts[chunk]
	_chunk_nodes.erase(chunk)
	_chunk_counts.erase(chunk)


## The nodes of a built chunk (none when it is not built).
func chunk_nodes(chunk: Vector2i) -> Array[MultiMeshInstance3D]:
	return _chunk_nodes.get(chunk, [] as Array[MultiMeshInstance3D])


## World transform of a planned tree: base at the planted position, scaled by the planned scale
## and VisualScale.tree_size (the species' real height) about the base (positions stay the
## same).
static func tree_transform(tree: Dictionary, species := &"", variant := 0) -> Transform3D:
	var size := VisualScale.tree_size(species, variant)
	var s: float = tree["scale"] * size
	var h: float = tree["height_scale"] * size
	var basis := Basis(Vector3.UP, tree["yaw"]) * Basis.from_scale(Vector3(s, h, s))
	return Transform3D(basis, tree["position"])


static func chunk_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CHUNK_SIZE), floori(p.z / CHUNK_SIZE))


static func chunk_center(chunk: Vector2i) -> Vector3:
	return Vector3((chunk.x + 0.5) * CHUNK_SIZE, 0.0, (chunk.y + 0.5) * CHUNK_SIZE)


## Trees planned.
func planned_count() -> int:
	return _planned


## LOD0 (cards) nodes.
func lod0_nodes() -> Array[MultiMeshInstance3D]:
	return _typed(_nodes[Lod.NEAR])


## Impostor nodes (one per chunk).
func impostor_nodes() -> Array[MultiMeshInstance3D]:
	return _typed(_nodes[Lod.IMPOSTOR])


## Instance transforms of one of this field's nodes, relative to the node (decoded from the kept
## MultiMesh buffer: the headless dummy renderer keeps no instance data).
func instance_transforms(node: MultiMeshInstance3D) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	var buffer: PackedFloat32Array = _local_transforms.get(node, PackedFloat32Array())
	var stride := TreeImpostors.STRIDE if node.multimesh.use_colors else BUFFER_STRIDE
	for k in range(0, buffer.size(), stride):
		result.append(
			Transform3D(
				Vector3(buffer[k], buffer[k + 4], buffer[k + 8]),
				Vector3(buffer[k + 1], buffer[k + 5], buffer[k + 9]),
				Vector3(buffer[k + 2], buffer[k + 6], buffer[k + 10]),
				Vector3(buffer[k + 3], buffer[k + 7], buffer[k + 11])
			)
		)
	return result


static func instance_total(nodes: Array[MultiMeshInstance3D]) -> int:
	var total := 0
	for node in nodes:
		total += node.multimesh.instance_count
	return total


func _typed(nodes: Array) -> Array[MultiMeshInstance3D]:
	var result: Array[MultiMeshInstance3D] = []
	for node: MultiMeshInstance3D in nodes:
		result.append(node)
	return result


func _add_group(chunk: Vector2i, group: Dictionary) -> MultiMeshInstance3D:
	var species: StringName = group["species"]
	var lod: Lod = group["lod"]
	var count: int = group["count"]
	if lod == Lod.IMPOSTOR:
		return _add_impostors(chunk, group)
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_custom_data = true
	multi.mesh = TreeMeshes.lod0(species, group["variant"])
	multi.instance_count = count
	multi.buffer = group["buffer"]
	var instance := MultiMeshInstance3D.new()
	instance.name = "Trees_" + String(group["key"])
	instance.multimesh = multi
	instance.material_override = _material(species)
	instance.position = chunk_center(chunk)
	instance.set_meta(&"species", species)
	instance.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if species in NO_SHADOW_SPECIES
		else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	)
	var bands := true_bands(species)
	var band_in: Vector2 = bands["in"]
	var band_out: Vector2 = bands["out"]
	if band_in != NO_LOD_IN:
		instance.visibility_range_begin = maxf(band_in.x - RANGE_SLACK, 0.0)
	if band_out != NO_LOD_OUT:
		instance.visibility_range_end = band_out.y + RANGE_SLACK
	instance.layers |= WaterMirror.seen_layers()
	add_child(instance)
	(_nodes[lod] as Array).append(instance)
	_local_transforms[instance] = group["buffer"]
	return instance


## The impostor node of a chunk: every species in one MultiMesh; it casts a shadow, so single trees
## keep theirs past the full-tree range.
func _add_impostors(chunk: Vector2i, group: Dictionary) -> MultiMeshInstance3D:
	if _impostor_material == null:
		_impostor_material = TreeImpostors.material(LookPreset.vegetation()["band_share"])
	var instance := MultiMeshInstance3D.new()
	instance.name = "Trees_" + String(group["key"])
	instance.multimesh = TreeImpostors.multimesh(group["buffer"])
	instance.material_override = _impostor_material
	instance.position = chunk_center(chunk)
	instance.set_meta(&"species", group["species"])
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	instance.layers |= WaterMirror.seen_layers()
	add_child(instance)
	(_nodes[Lod.IMPOSTOR] as Array).append(instance)
	_local_transforms[instance] = group["buffer"]
	return instance


## LOD0 bands of a species: always in, out across its full range
## (VegetationRanges, metres scaled by the species' real height).
static func true_bands(species: StringName) -> Dictionary:
	var height_m := VegetationRanges.species_height_m(species)
	return {
		"in": NO_LOD_IN,
		"out": VegetationRanges.band(VegetationRanges.full_range(height_m)),
	}


func _material(species: StringName) -> ShaderMaterial:
	if not _materials.has(species):
		_materials[species] = new_material(species)
	return _materials[species]


## A new LOD0 material of a species (its true_bands).
static func new_material(species: StringName) -> ShaderMaterial:
	var conifer := TreeSpecies.is_conifer(species)
	var texture := SceneTrees.card(species) if TreeMeshes.rich else leaf_texture(conifer)
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"leaf_texture", texture)
	material.set_shader_parameter(
		&"leaf_color", LookPreset.leaf_color(species, LEAF_COLORS[species])
	)
	material.set_shader_parameter(&"bark_color", BARK_COLORS[species])
	material.set_shader_parameter(&"birch_bark", species == &"birch")
	material.set_shader_parameter(&"bark_texture", bark_texture(species))
	material.set_shader_parameter(&"bark_texture_mean", bark_texture_mean(species))
	material.set_shader_parameter(&"tree_height", TreeMeshes.TREE_HEIGHT)
	var lift := sink(species, LookPreset.vegetation()) + MapScale.to_units(LITTER_OVER_M)
	material.set_shader_parameter(&"litter_lift", lift)
	var bands := true_bands(species)
	material.set_shader_parameter(&"lod_in", bands["in"])
	material.set_shader_parameter(&"lod_out", bands["out"])
	return material


## The cached bark map of a species (assets/textures/bark, CC0): luminance only, BARK_TEXTURE_SIZE
## square, with mipmaps (the imported texture has none, and a runtime image works in an export
## too). Maps are shared by species of one kind.
static func bark_texture(species: StringName = &"oak") -> ImageTexture:
	var path: String = BARK_TEXTURE_PATHS.get(species, BARK_TEXTURE_PATH)
	if not _bark_textures.has(path):
		var source := load(path) as Texture2D
		var image := source.get_image()
		if image.is_compressed():
			image.decompress()
		image.convert(Image.FORMAT_L8)
		image.resize(BARK_TEXTURE_SIZE, BARK_TEXTURE_SIZE, Image.INTERPOLATE_LANCZOS)
		var one := image.duplicate() as Image
		one.resize(1, 1, Image.INTERPOLATE_BILINEAR)
		_bark_means[path] = maxf(one.get_pixel(0, 0).r, 0.05)
		image.generate_mipmaps()
		_bark_textures[path] = ImageTexture.create_from_image(image)
	return _bark_textures[path]


## The mean value of a species' bark map, so the bark keeps its species colour on average.
static func bark_texture_mean(species: StringName = &"oak") -> float:
	bark_texture(species)
	return _bark_means[BARK_TEXTURE_PATHS.get(species, BARK_TEXTURE_PATH)]


## The cached card texture: many small twigs / needles for conifers, small leaves otherwise (a card
## is metres wide).
static func leaf_texture(conifer: bool) -> ImageTexture:
	var key := "small_needles" if conifer else "small_leaves"
	if not _textures.has(key):
		var image: Image
		if conifer:
			image = LeafTexture.small_needles(LEAF_TEXTURE_SIZE, NEEDLE_SEED)
		else:
			image = LeafTexture.small_leaves(LEAF_TEXTURE_SIZE, CLUSTER_SEED)
		_textures[key] = ImageTexture.create_from_image(image)
	return _textures[key]
