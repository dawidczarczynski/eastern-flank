class_name FoliageChunks
extends RefCounted
## The planted scenery of a MapView as one chunk layer (TASK-072b; TASK-275k: one layer, one plan
## job per chunk): "trees" – the rocks (ScatterChunks nodes under "Rocks") and the TreeField chunks
## (hedge, riparian and OSM trees). A chunk's content is the ScatterPlanner plan of the map
## restricted to the chunk – the same items an eager plan of the whole map has there, whatever the
## build order. Every shrub and the forest ground cover are drawn by the GPU shrubs (TASK-217a,
## ShrubField), every tree row by the GPU tree lines (TASK-253b, TreeLineField), and the open-land,
## forest and young edge trees by the GPU area trees (TASK-275k, AreaTreeField), so none of them is
## planned here; without the area trees' compute pass (no RenderingDevice: `gpu_area_trees` false)
## the plan keeps those trees (ScatterPlanner's `trees` and `young_trees`, the fallback).
## Burnt ground (BurntGround) is remembered and applied to chunks built later.

const SCATTER_NODES: Array[String] = ["Rocks"]
## The ScatterPlanner kinds the plan asks for: with the GPU area trees only the rocks; without
## them also the trees they would draw.
const GPU_KINDS: Array[String] = ["rocks"]
const CPU_KINDS: Array[String] = ["rocks", "trees", "young_trees"]

## Real scale (TASK-135): Callable(x, z) -> the drawn near surface height the map trees stand on
## (unset: their planned height).
var ground := Callable()
## Real tree features (TASK-199b, TreeFeatureSet, BattleCover.tree_features_for_battle): the OSM
## trees of the map, or null; the rule fill of TreeFeatures needs none. Set before the first plan.
var tree_features: TreeFeatureSet
## Whether the GPU area trees (AreaTreeField) draw the open-land, forest and young edge trees (set
## before the first plan; false: ScatterPlanner plans them here).
var gpu_area_trees := false

var _grid: HexGrid
var _surface: TerrainSurface
var _parcels: ParcelMap
var _seed := 0
## Playable mesh rectangle and the playable tiles' bounds (TreeField).
var _inner := Rect2()
var _playable := Rect2()
var _trees: TreeField
## The land-cover look (TASK-108g), or null: the scatter follows the hex types.
var _look: CoverLook
var _parents: Dictionary = {}
var _rock_material: StandardMaterial3D
## Vector2i chunk -> Array[MultiMeshInstance3D] of the rocks.
var _scatter_nodes: Dictionary = {}
## Burnt circles: Vector3(x, radius, z).
var _burns: Array[Vector3] = []


func _init(
	grid: HexGrid,
	surface: TerrainSurface,
	parcels: ParcelMap,
	seed_value: int,
	inner: Rect2,
	playable: Rect2,
	trees: TreeField,
	look: CoverLook = null
) -> void:
	_grid = grid
	_look = look
	_surface = surface
	_parcels = parcels
	_seed = seed_value
	_inner = inner
	_playable = playable
	_trees = trees
	for node_name in SCATTER_NODES:
		var parent := Node3D.new()
		parent.name = node_name
		_parents[node_name] = parent
	# The rock mesh has no vertex colours (white); the instance colour tints it.
	_rock_material = _scatter_material(Color.WHITE, 0.95, true)


## The parent nodes (added to the map view by the caller).
func parents() -> Array[Node3D]:
	var result: Array[Node3D] = []
	for node_name in SCATTER_NODES:
		result.append(_parents[node_name])
	return result


## Where foliage can stand: the playable mesh.
func area() -> Rect2:
	return _inner


## The layer: one plan job per chunk (plan_trees) gives its rocks and trees.
func tree_layer() -> ChunkLayer:
	var result := ChunkLayer.new(
		&"trees", TreeField.CHUNK_SIZE, area(), build_trees, free_trees, plan_trees
	)
	result.prepare = prepare
	return result


## Main thread, before plans run on the worker threads: fills the lazy caches they read.
func prepare() -> void:
	_surface.prime()
	TreeField.prime_sizes()
	FeatureRibbonPlanner.is_clear(_grid, 0.0, 0.0)


## Remembers a burnt circle and burns the built chunks it touches (BurntGround).
func burn(center: Vector2, radius: float) -> void:
	_burns.append(Vector3(center.x, radius, center.y))
	var nodes: Array = []
	for list: Array in _scatter_nodes.values():
		nodes.append_array(list)
	nodes.append_array(_trees.get_children())
	BurntGround.burn_instances(nodes, center, radius)


## The ScatterPlanner plan of `chunk` (its rocks, and its trees without the GPU area trees) with
## the hedge, riparian and OSM trees; "stats": ScatterPlanner's counts (generated, filtered).
func _plan_source(chunk: Vector2i) -> Dictionary:
	var rect := Rect2(Vector2(chunk) * TreeField.CHUNK_SIZE, Vector2.ONE * TreeField.CHUNK_SIZE)
	var stats := {}
	var kinds := GPU_KINDS if gpu_area_trees else CPU_KINDS
	var map := ScatterPlanner.plan_rect(_grid, _surface, _seed, rect, _parcels, _look, kinds, stats)
	map["stats"] = stats
	var hedges := ScatterPlanner.plan_hedges(_grid, _surface, _parcels, rect, false)
	(map["trees"] as Array).append_array(hedges["trees"])
	# Riparian belt of alders along rivers (empty on maps without rivers; its shrubs are GPU ones).
	var riparian := RiparianPlanner.plan(_grid, _surface, _parcels, rect, _look)
	(map["trees"] as Array).append_array(riparian["trees"])
	# Real tree features (TASK-199b) without the rows (the GPU tree lines draw them).
	(map["trees"] as Array).append_array(
		TreeFeatures.plan(_grid, _surface, _seed, rect, _parcels, _look, tree_features, false)
	)
	if TownGreenMap.active != null:
		# No tree on the sidewalks, paths and bays of a town (TASK-274b).
		map["trees"] = (map["trees"] as Array).filter(
			func(tree: Dictionary) -> bool:
				var at: Vector3 = tree["position"]
				return not TownGreenMap.paved(at.x, at.z)
		)
	return map


## Rock instances of a chunk's plan per node name: {name: [Array[Transform3D], colours]}.
static func rock_instances(plan: Dictionary) -> Dictionary:
	var rock_transforms: Array[Transform3D] = []
	var rock_colors := PackedColorArray()
	for r: Dictionary in plan["rocks"]:
		var s: float = r["scale"] * VisualScale.rock_scale()
		var basis := (
			Basis.from_euler(r["rotation"], EULER_ORDER_XYZ)
			* Basis.from_scale(Vector3(s, 0.7 * s, s))
		)
		rock_transforms.append(Transform3D(basis, r["position"]))
		rock_colors.append(
			MapView.ROCK_COLOR_A.lerp(
				MapView.ROCK_COLOR_B, fposmod(s * MapView.ROCK_SHADE_FREQ, 1.0)
			)
		)
	return {"Rocks": [rock_transforms, rock_colors]}


func _build_rocks(chunk: Vector2i, plan: Dictionary) -> void:
	_free_rocks(chunk)
	var nodes: Array[MultiMeshInstance3D] = []
	for node_name: String in plan:
		if not _parents.has(node_name):
			continue
		var entry: Array = plan[node_name]
		var built := ScatterChunks.build_chunk(
			node_name, FoliageMeshes.rock(), _rock_material, entry[0], entry[1], chunk
		)
		for node in built:
			(_parents[node_name] as Node3D).add_child(node)
		nodes.append_array(built)
	_scatter_nodes[chunk] = nodes
	_apply_burns(nodes)


func _free_rocks(chunk: Vector2i) -> void:
	for node: MultiMeshInstance3D in _scatter_nodes.get(chunk, []):
		node.get_parent().remove_child(node)
		node.queue_free()
	_scatter_nodes.erase(chunk)


## The plan of `chunk` (worker thread, one job per chunk): {"rocks": rock_instances, "trees": the
## TreeField plan (hedge, riparian and OSM trees; without the GPU area trees also the open-land,
## forest and young trees), "stats": ScatterPlanner's counts}.
func plan_trees(chunk: Vector2i) -> Dictionary:
	var plan := _plan_source(chunk)
	var trees: Array = []
	for key: String in ["trees", "young_trees"]:
		trees.append_array(plan[key])
	return {
		"rocks": rock_instances(plan),
		"trees": TreeField.plan_chunk(chunk, trees, ground, is_forest),
		"stats": plan["stats"],
	}


## Whether `position` lies on a forest tile of the map, or on the forest cover with a land-cover
## raster (its trees' impostors end at the canopy shell, TASK-135). Pure.
func is_forest(position: Vector3) -> bool:
	if _look != null:
		return _look.is_forest(position.x, position.z)
	var coord := Hex.from_world(position, Hex.SIZE)
	return _grid.has_tile(coord) and _grid.get_terrain(coord) == Terrain.Type.FOREST


func build_trees(chunk: Vector2i, plan: Dictionary) -> void:
	_build_rocks(chunk, plan["rocks"])
	_trees.build_chunk(chunk, plan["trees"])
	_apply_burns(_trees.chunk_nodes(chunk))


func free_trees(chunk: Vector2i) -> void:
	_free_rocks(chunk)
	_trees.free_chunk(chunk)


## Scatter nodes of the built chunks (statistics, tests).
func scatter_nodes() -> Array[MultiMeshInstance3D]:
	var result: Array[MultiMeshInstance3D] = []
	for list: Array in _scatter_nodes.values():
		result.append_array(list)
	return result


func _apply_burns(nodes: Array) -> void:
	for burn_circle in _burns:
		BurntGround.burn_instances(nodes, Vector2(burn_circle.x, burn_circle.z), burn_circle.y)


static func _scatter_material(
	color: Color, roughness: float, use_vertex_color: bool
) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = 0.0
	material.vertex_color_use_as_albedo = use_vertex_color
	return material
