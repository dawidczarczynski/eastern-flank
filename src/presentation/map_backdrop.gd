class_name MapBackdrop
extends RefCounted
## The non-playable scenery ring around MapView's playable mesh (TASK-052): the ground mesh
## (BackdropMesh, BackdropTypes), and how forest stands on it.
##
## - `balanced` and the other presets: heights from BackdropHeights, the muted backdrop look,
##   CPU-planned ring scatter (the virtual tiles of `scatter_tiles`) and BackdropCanopy beyond it.
## - `true` (TASK-204, `continuous`): one ring height raster from the drawn surface continued past
##   the map (`ring_height`: RingSurface's real DEM, else the border tiles plus true_noise), the
##   map's own look, the ground split into eight sector meshes for culling; the ring trees are the
##   GPU forest over the tree band (`forest_band`, ForestGround) and its canopy is ForestShell over
##   the ring sectors (`build_shell`). No CPU ring scatter.

var mesh: BackdropMesh
var types: BackdropTypes
var continuous := false

var _grid: HexGrid
var _hex_size := 1.0
var _surface: TerrainSurface
var _inner := Rect2()
var _threads := true


## The ring of `grid` around the lattice (the playable mesh, `lattice`), its ground looking as
## `look`; `surface` the drawn surface (the `true` ring heights).
func _init(
	grid: HexGrid,
	hex_size: float,
	lattice: TerrainLattice,
	surface: TerrainSurface,
	look: CoverLook,
	is_continuous: bool,
	threads: bool
) -> void:
	_grid = grid
	_hex_size = hex_size
	_surface = surface
	_inner = lattice.rect()
	_threads = threads
	continuous = is_continuous
	var step := Vector2.ONE * TerrainLattice.STEP
	types = BackdropTypes.new(grid, hex_size, lattice.origin, step, look)
	types.continuous = continuous
	mesh = BackdropMesh.new(
		_inner,
		lattice.cells,
		lattice.height,
		MapView.BACKDROP_WIDTH,
		MapView.DETAIL_TILE,
		ring_height if continuous else Callable(),
		threads
	)
	# The vertex callbacks run on the worker threads: fill the shares they read first.
	for key in mesh.border_keys():
		types.border_shares(key.x, key.y)


## The ring's ground with `material` (the terrain's): one mesh "Backdrop", or under the `true`
## preset a "Backdrop" node with the eight sector meshes.
func build_ground(material: ShaderMaterial) -> Node3D:
	if not continuous:
		var whole := mesh.build_mesh(types.backdrop_vertex, TerrainGround.add_surface, _threads)
		return _ground_instance(whole, "Backdrop", material)
	var root := Node3D.new()
	root.name = "Backdrop"
	var meshes := mesh.build_sector_meshes(
		types.backdrop_vertex, TerrainGround.add_surface, _threads
	)
	for k in meshes.size():
		root.add_child(_ground_instance(meshes[k], "Backdrop%d" % k, material))
	return root


static func _ground_instance(
	ground: ArrayMesh, node_name: String, material: ShaderMaterial
) -> MeshInstance3D:
	ground.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.set_layer_mask_value(MapView.TERRAIN_VISUAL_LAYER, true)
	instance.mesh = ground
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


## The one ring height function (TASK-204; BackdropMesh evaluates it once per ring vertex, on the
## worker threads): the drawn surface continued past the map (RingSurface: the real DEM, else the
## border tiles; a generated map: its field), plus BackdropHeights.true_noise where it is not a real
## DEM. `distance` from the playable mesh.
func ring_height(x: float, z: float, distance: float) -> float:
	var h := _surface.height_at(x, z)
	if _surface is RingSurface and not (_surface as RingSurface).is_real(x, z):
		h += BackdropHeights.true_noise(distance, x, z)
	return h


## The tree band (TASK-204): the rectangle the GPU forest covers under the `true` preset. The
## camera target is clamped CameraRig.CLAMP_MARGIN *inside* the map's hexes (CameraMath.
## clamp_target), and the playable mesh `inner` reaches MapView.EXTENT beyond them, so the band is
## `inner` grown by reach - CLAMP_MARGIN - EXTENT (whole RING_STEPs, clipped to the ring): no tree
## beyond it is ever within its range of a clamped target. The reach is the largest impostor band
## end on a level with the backdrop scatter (HIGH), the full-tree band end on the others
## (design rule 9; LOW builds no forest today). Empty outside `true`.
static func forest_band(inner: Rect2, quality: Dictionary) -> Rect2:
	if not VisualScale.is_true_size():
		return Rect2()
	return inner.grow(band_grow(quality))


## How far the tree band reaches past the playable mesh (world units, see forest_band).
static func band_grow(quality: Dictionary) -> float:
	var values := LookPreset.vegetation()
	var reach := ForestField.impostor_reach(values)
	if not quality.get("backdrop_scatter", true):
		var full := MapScale.to_units(float(values["full_tree_range_m"]))
		reach = full * (1.0 + float(values["band_share"]))
	var step := ForestShell.RING_STEP
	var grow := ceilf((reach - CameraRig.CLAMP_MARGIN - MapView.EXTENT) / step) * step
	return clampf(grow, 0.0, MapView.BACKDROP_WIDTH)


## The land beyond the map (TASK-204), made on a worker: {"cover", "colour"} continued by the
## theatre layer (`theatre`, null: the given ones) and "surface", the RingSurface of an authored
## `grid` over the off-map tiles within `outer` (null on a generated map).
static func land_beyond_job(
	theatre: TheatreMargin,
	inner_cover: LandCover,
	inner_colour: SatelliteColour,
	grid: HexGrid,
	outer: Rect2,
	threads: bool
) -> WorkerJob:
	var authored := grid.field == null
	return WorkerJob.start(
		func() -> Dictionary:
			var made := (
				theatre.extend(inner_cover, inner_colour)
				if theatre != null
				else {"cover": inner_cover, "colour": inner_colour}
			)
			made["surface"] = RingSurface.of_map(grid, outer, theatre) if authored else null
			return made,
		threads,
		"Land beyond the map"
	)


## The canopy shell of the ring's forest (TASK-204): ForestShell over the eight ring sectors at
## ForestShell.RING_STEP on the ring height raster, its cover the land cover (the border tiles'
## forest beyond the raster), sharing the map shell's material (`map_shell`; its own when the map
## has no forest), so the hand-over to the impostors is the same `near_fade` and coverage. Built on
## worker threads; no shadow (ring meshes cast none). Null without forest in the ring.
func build_shell(
	map_shell: MeshInstance3D, satellite: SatelliteColour, forest: ForestField
) -> Node3D:
	var lift := ForestShell.lift_units()
	var inner := _inner
	var ring_types := types
	var cover := func(x: float, z: float) -> float: return ring_types.forest_at_point(x, z, inner)
	var height := mesh.mesh_height_at
	var grid := _grid
	var jobs: Array[WorkerJob] = []
	for sector in mesh.sector_rects():
		var build := func() -> Array:
			return ForestShell.build_arrays(
				grid, sector, height, lift, null, ForestShell.RING_STEP, cover
			)
		jobs.append(WorkerJob.start(build, _threads, "Ring shell"))
	var material: ShaderMaterial
	if map_shell != null:
		material = map_shell.mesh.surface_get_material(0) as ShaderMaterial
	var root := Node3D.new()
	root.name = ForestShell.RING_NODE
	for k in jobs.size():
		var arrays: Variant = jobs[k].result()
		var shell := ForestShell.mesh_of(arrays if arrays is Array else [])
		if shell == null:
			continue
		if material == null:
			material = ForestShell.material()
			SatelliteColour.apply(material, satellite)
			forest.bind_shell(material)
		shell.surface_set_material(0, material)
		var instance := MeshInstance3D.new()
		instance.name = "%s%d" % [ForestShell.RING_NODE, k]
		instance.mesh = shell
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(instance)
	if root.get_child_count() == 0:
		root.free()
		return null
	return root


## Distant forest shell over the backdrop lattice (not under `true`): the forest share of the
## nearest border tiles (the same samples as the backdrop ground) faded in with the distance from
## the playable mesh, drawn by canopy.gdshader as crowns.
func build_canopy(satellite: SatelliteColour) -> MeshInstance3D:
	var lift := VisualScale.tree_scale() * BackdropCanopy.HEIGHT
	var canopy_mesh := mesh.build_mesh(
		types.canopy_vertex, BackdropCanopy.add_surface.bind(lift), _threads
	)
	var canopy := BackdropCanopy.material()
	SatelliteColour.apply(canopy, satellite)
	canopy_mesh.surface_set_material(0, canopy)
	var instance := MeshInstance3D.new()
	instance.name = "BackdropCanopy"
	instance.mesh = canopy_mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


## The virtual tiles of the backdrop scatter (FoliageChunks, not under `true`): a tile ring around
## the map that copies the nearest map tile's terrain, as far as the backdrop scatter reaches (plus
## a margin for the edge plants, which look at the neighbours).
func scatter_tiles() -> HexGrid:
	var ring := HexGrid.new()
	var outer := mesh.outer_rect().intersection(
		_inner.grow(MapView.BACKDROP_SCATTER_REACH + ScatterPlanner.TILE_REACH + 2.0 * _hex_size)
	)
	for c in ScatterPlanner.coords_near(_all_tiles_grid(outer), outer):
		var w := Hex.to_world(c, _hex_size)
		var p := Vector2(w.x, w.z)
		if _grid.has_tile(c) or _inner.has_point(p):
			continue
		var border := BackdropHeights.nearest_border_point(_inner, p.x, p.y)
		ring.set_terrain(c, types.ring_type(p, border) as Terrain.Type)
	return ring


## A grid with a tile on every hex centre of `rect` (to enumerate the hexes there).
func _all_tiles_grid(rect: Rect2) -> HexGrid:
	var all := HexGrid.new()
	var r0 := floori(rect.position.y / (1.5 * _hex_size))
	var r1 := ceili(rect.end.y / (1.5 * _hex_size))
	for r in range(r0, r1 + 1):
		var q0 := floori(rect.position.x / (Hex.SQRT3 * _hex_size) - r / 2.0)
		var q1 := ceili(rect.end.x / (Hex.SQRT3 * _hex_size) - r / 2.0)
		for q in range(q0, q1 + 1):
			all.set_terrain(Vector2i(q, r), Terrain.Type.PLAINS)
	return all
