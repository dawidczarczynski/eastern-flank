extends SceneTree
## TASK-272a spike (throwaway, tools/spike/; not wired into the game, TASK-272b/c may delete it):
## bakes ONE tile of ONE chunk layer – `buildings` (LOD1 box + roof, 6 x 6-unit tiles, ADR 0044) –
## of a small Suwalki cut with the game's own GDScript builders, writes the tile mesh's GPU-ready
## surface (ArrayMesh `_surfaces`, var_to_bytes + zstd: the ADR's format) to user://bake_spike/,
## reads it back and compares it with a live build of the same tile byte for byte. The bake file
## carries the layer hash (SHA-256 of the generator sources and style data, ADR 0044 "Stale
## bakes"); `verify` recomputes it first and reports a mismatch when it differs.
##
## Modes (tools/spike/bake_spike.sh runs them in order):
##   bake     build the cut, plan the densest LOD1 tile, write user://bake_spike/<file>
##   verify   hash check, then build the cut, plan the same tile live, load the file, compare
## SPIKE_STALE=<res path> simulates an edit of that file (its bytes + one line in the hash only;
## nothing on disk changes), so `verify` must report the mismatch and skip the load.

const LAYER_ID := &"suwalki_tactical"
## A 6 x 6-hex cut at the edge of Suwalki town (test_building_field's cut, smaller).
const REGION := Rect2i(692, 682, 6, 6)
const LOD := 1
const LAYER := &"buildings"
const OUT_DIR := "user://bake_spike"
const MAGIC := "EFB1"
## The files that decide the LOD1 tile's arrays (ADR 0044, layer `buildings`): the generator code
## with its shared helpers, and the style data it reads. Sorted; hashed path + bytes.
const HASHED: Array[String] = [
	"res://data/buildings/building_defaults.tres",
	"res://data/buildings/building_styles.tres",
	"res://data/map/building_tags.tres",
	"res://data/visuals/building_palette.tres",
	"res://src/core/data/building_defaults.gd",
	"res://src/core/data/building_footprints.gd",
	"res://src/core/data/building_geometry.gd",
	"res://src/core/data/building_style_data.gd",
	"res://src/core/data/building_tags.gd",
	"res://src/presentation/buildings/building_extras.gd",
	"res://src/presentation/buildings/building_facade_layout.gd",
	"res://src/presentation/buildings/building_field.gd",
	"res://src/presentation/buildings/building_footprint.gd",
	"res://src/presentation/buildings/building_ground.gd",
	"res://src/presentation/buildings/building_lod.gd",
	"res://src/presentation/buildings/building_mass.gd",
	"res://src/presentation/buildings/building_meshes.gd",
	"res://src/presentation/buildings/building_palette.gd",
	"res://src/presentation/buildings/building_set.gd",
	"res://src/presentation/buildings/building_streets.gd",
	"res://src/presentation/buildings/building_style.gd",
	"res://src/presentation/terrain_lattice.gd",
]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := args[0] if not args.is_empty() else "verify"
	var code := 0
	match mode:
		"bake":
			code = _bake()
		"verify":
			code = _verify()
		_:
			push_error("bake_spike: unknown mode '%s'" % mode)
			code = 2
	quit(code)


## SHA-256 over every hashed file's path and bytes, in HASHED order.
static func layer_hash() -> PackedByteArray:
	var stale := OS.get_environment("SPIKE_STALE")
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	for path in HASHED:
		context.update(path.to_utf8_buffer())
		context.update(FileAccess.get_file_as_bytes(path))
		if path == stale or path == "res://" + stale:
			context.update("\n# simulated edit (SPIKE_STALE)\n".to_utf8_buffer())
	return context.finish()


## The cut's MapView (HIGH) and its timings.
static func _view() -> MapView:
	var layer := TacticalLayer.find(LAYER_ID)
	var grid := layer.region_grid(REGION)
	grid.set_buildings_source(
		func() -> BuildingGeometry:
			return RegionBuildings.cut(layer, REGION, Scenario.WATER_MARGIN_M)
	)
	grid.set_roads_source(
		func() -> RoadGeometry: return RegionRoads.cut(layer, REGION, Scenario.WATER_MARGIN_M)
	)
	grid.set_water_source(
		func() -> WaterGeometry: return RegionWater.cut(layer, REGION, Scenario.WATER_MARGIN_M)
	)
	var view := MapView.new()
	view._ready()
	view.quality = GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	var started := Time.get_ticks_msec()
	view.build(grid)
	print("Cut %s built in %d ms" % [REGION, Time.get_ticks_msec() - started])
	return view


## The LOD1 tile with the most buildings (ties: smallest x, then z).
static func _tile(field: BuildingField) -> Vector2i:
	var bset := field.buildings()
	var best := Vector2i(1 << 20, 1 << 20)
	var most := -1
	for tile: Vector2i in bset.index[LOD]:
		var n := bset.in_tile(tile, LOD).size()
		if n > most or (n == most and (tile.x < best.x or (tile.x == best.x and tile.y < best.y))):
			best = tile
			most = n
	return best


## The tile's mesh arrays as the game hands them to add_surface_from_arrays (the part plans
## merged by BuildingField, the planner's caches dropped first: a cold build).
static func _plan(view: MapView, tile: Vector2i) -> Array:
	var field := view.buildings()
	field._meshes.clear_caches()
	var layer: ChunkLayer = view.chunks().layer(LAYER)
	var count := layer.part_count(tile)
	var parts := []
	for part in count:
		var plan: Dictionary = layer.plan_part.call(tile, part, count)
		if plan.get("arrays") != null:
			parts.append(plan["arrays"])
	return BuildingField._concat(parts)


## The tile's ArrayMesh as BuildingField.assemble makes it (CUSTOM0 / CUSTOM1 as RGBA float).
static func _mesh(arrays: Array) -> ArrayMesh:
	var format := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	if arrays[Mesh.ARRAY_CUSTOM1] != null:
		format |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	return mesh


static func _file_name(tile: Vector2i) -> String:
	return "%s/%s_%d_%d.efb" % [OUT_DIR, LAYER, tile.x, tile.y]


func _bake() -> int:
	var view := _view()
	var tile := _tile(view.buildings())
	var started := Time.get_ticks_usec()
	var arrays := _plan(view, tile)
	var plan_ms := (Time.get_ticks_usec() - started) / 1000.0
	started = Time.get_ticks_usec()
	var raw := var_to_bytes(_mesh(arrays).get("_surfaces"))
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var file := FileAccess.open(_file_name(tile), FileAccess.WRITE)
	file.store_buffer(MAGIC.to_ascii_buffer())
	file.store_buffer(layer_hash())
	file.store_32(tile.x)
	file.store_32(tile.y)
	file.store_32(raw.size())
	file.store_buffer(packed)
	file.close()
	var write_ms := (Time.get_ticks_usec() - started) / 1000.0
	var bytes := FileAccess.get_file_as_bytes(_file_name(tile)).size()
	print(
		(
			(
				"Bake: layer %s tile %s, %d buildings, %d vertices; bake %.1f ms (plan %.1f + write %.1f),"
				+ " %d bytes (raw %d) -> %s"
			)
			% [
				LAYER,
				tile,
				view.buildings().buildings().in_tile(tile, LOD).size(),
				(arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(),
				plan_ms + write_ms,
				plan_ms,
				write_ms,
				bytes,
				raw.size(),
				ProjectSettings.globalize_path(_file_name(tile))
			]
		)
	)
	print("Layer hash: %s" % layer_hash().hex_encode())
	view.free()
	return 0


func _verify() -> int:
	var files := DirAccess.get_files_at(OUT_DIR)
	if files.is_empty():
		push_error("bake_spike: nothing baked in %s – run the bake first" % OUT_DIR)
		return 2
	var path := "%s/%s" % [OUT_DIR, files[0]]
	var file := FileAccess.open(path, FileAccess.READ)
	if file.get_buffer(4).get_string_from_ascii() != MAGIC:
		push_error("bake_spike: %s is not a spike bake" % path)
		return 2
	var stored := file.get_buffer(32)
	var tile := Vector2i(file.get_32(), file.get_32())
	var current := layer_hash()
	if stored != current:
		print(
			(
				(
					"Stale bake: layer %s chunk %s – hash %s in the bake, %s now"
					+ " (dev: built live with this warning; release: refuses to start the battle)"
				)
				% [LAYER, tile, stored.hex_encode().left(12), current.hex_encode().left(12)]
			)
		)
		return 3
	print("Layer hash matches (%s)" % current.hex_encode().left(12))
	var view := _view()
	var started := Time.get_ticks_usec()
	var live := _plan(view, tile)
	var live_ms := (Time.get_ticks_usec() - started) / 1000.0
	started = Time.get_ticks_usec()
	file = FileAccess.open(path, FileAccess.READ)
	file.seek(4 + 32 + 8)
	var raw_size := file.get_32()
	var surfaces: Array = bytes_to_var(
		file.get_buffer(file.get_length() - file.get_position()).decompress(
			raw_size, FileAccess.COMPRESSION_ZSTD
		)
	)
	var baked := ArrayMesh.new()
	baked.set("_surfaces", surfaces)
	var load_ms := (Time.get_ticks_usec() - started) / 1000.0
	var live_mesh := _mesh(live)
	var same_surface := var_to_bytes(live_mesh.get("_surfaces")) == var_to_bytes(surfaces)
	var result := _compare(live_mesh.surface_get_arrays(0), baked.surface_get_arrays(0))
	var decoded: Array = baked.surface_get_arrays(0)
	var line := (
		"Verify: tile %s, live build %.1f ms, load %.2f ms (file -> ArrayMesh), %d bytes;"
		% [tile, live_ms, load_ms, FileAccess.get_file_as_bytes(path).size()]
	)
	line += (
		" %d vertices live / %d baked; GPU surface buffers %s;"
		% [
			(live[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(),
			(decoded[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(),
			"byte-identical" if same_surface else "DIFFERENT"
		]
	)
	line += " %d decoded arrays, max diff %s" % [result["arrays"], result["max_diff"]]
	print(line)
	result["identical"] = result["identical"] and same_surface
	_border_report(view, tile, live)
	view.free()
	if result["identical"]:
		print("identical to live build")
		return 0
	print("DIFFERENT from live build: %s" % result["first"])
	return 1


## Byte-for-byte comparison of two ArrayMesh array lists, plus the largest float difference.
static func _compare(a: Array, b: Array) -> Dictionary:
	var identical := a.size() == b.size()
	var first := ""
	var max_diff := 0.0
	var count := 0
	for k in mini(a.size(), b.size()):
		if a[k] == null and b[k] == null:
			continue
		count += 1
		if var_to_bytes(a[k]) != var_to_bytes(b[k]):
			identical = false
			if first == "":
				first = "array %d" % k
		max_diff = maxf(max_diff, _max_diff(a[k], b[k]))
	return {"identical": identical, "first": first, "max_diff": max_diff, "arrays": count}


static func _max_diff(a: Variant, b: Variant) -> float:
	if typeof(a) != typeof(b):
		return INF
	var fa := PackedFloat32Array()
	var fb := PackedFloat32Array()
	match typeof(a):
		TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_COLOR_ARRAY:
			fa = var_to_bytes(a).slice(8).to_float32_array()
			fb = var_to_bytes(b).slice(8).to_float32_array()
		TYPE_PACKED_FLOAT32_ARRAY:
			fa = a
			fb = b
		TYPE_PACKED_INT32_ARRAY:
			return 0.0 if a == b else INF
		_:
			return 0.0 if var_to_bytes(a) == var_to_bytes(b) else INF
	if fa.size() != fb.size():
		return INF
	var worst := 0.0
	for i in fa.size():
		worst = maxf(worst, absf(fa[i] - fb[i]))
	return worst


## ADR 0044 "Chunk borders", shown on the spike's cut: how far the tile's buildings reach past
## the tile (owned by centroid, overhang allowed) and how the cut's road ribbon triangles split
## over the 8-unit terrain chunks by centroid (each triangle in exactly one chunk file; the
## vertices of a border-straddling triangle are written in that file, so both files hold the same
## bytes for the shared points – no stitch).
static func _border_report(view: MapView, tile: Vector2i, arrays: Array) -> void:
	var bset := view.buildings().buildings()
	var size := BuildingLod.tile_units(LOD)
	var overhang := 0.0
	for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		overhang = maxf(overhang, maxf(maxf(-v.x, v.x - size), maxf(-v.z, v.z - size)))
	print(
		(
			(
				"Border (buildings): tile %s owns %d buildings by centroid; its mesh reaches %.1f m past"
				+ " the tile edge (overlap allowed, no clipping)"
			)
			% [tile, bset.in_tile(tile, LOD).size(), overhang * MapScale.metres_per_unit]
		)
	)
	var roads: MeshInstance3D = null
	for node in view.find_children("Roads", "MeshInstance3D", true, false):
		roads = node as MeshInstance3D
	if roads == null:
		print("Border (roads): no road ribbon in the cut")
		return
	var surface := roads.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = surface[Mesh.ARRAY_INDEX]
	var lattice := view.terrain().lattice
	var chunk_size := TerrainLattice.CHUNK_SIZE
	var straddle := 0
	var example := ""
	var owners := {}
	for t in range(0, indices.size(), 3):
		var cells := {}
		var centre := Vector3.ZERO
		for k in 3:
			var v := verts[indices[t + k]]
			centre += v / 3.0
			cells[_chunk_of(lattice.origin, chunk_size, v)] = true
		var owner := _chunk_of(lattice.origin, chunk_size, centre)
		owners[owner] = int(owners.get(owner, 0)) + 1
		if cells.size() > 1:
			straddle += 1
			if example == "":
				var a := verts[indices[t]]
				example = (
					"triangle %d at (%.3f, %.3f, %.3f) spans chunks %s, owned by %s"
					% [t / 3, a.x, a.y, a.z, cells.keys(), owner]
				)
	print(
		(
			(
				"Border (roads): %d ribbon triangles in %d terrain chunks, %d (%.2f %%) straddle a chunk"
				+ " border; e.g. %s"
			)
			% [
				indices.size() / 3,
				owners.size(),
				straddle,
				100.0 * straddle / maxf(1.0, indices.size() / 3.0),
				example
			]
		)
	)


static func _chunk_of(origin: Vector2, size: float, v: Vector3) -> Vector2i:
	return Vector2i(floori((v.x - origin.x) / size), floori((v.z - origin.y) / size))
