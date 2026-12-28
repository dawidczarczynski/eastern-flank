extends SceneTree
## TASK-272a measurement (throwaway, tools/spike/): what an import-time bake of one battle cut
## would cost and weigh, per layer. Builds the battle's MapView headless like BattleController
## (no units, no HUD), then for each bake candidate times the work on one core and on all cores and
## measures the payload (var_to_bytes of the arrays; zstd and deflate). Prints one JSON line
## `MEASURE {...}` that docs/adr/0044-map-bake-at-import.md's appendix is made from.
## Usage: tools/spike/bake_measure.sh <suwalki_battle|contact_battle> [--formats]

const MAP_SEED := 12345
## Larger layers are measured on an even sample of this many chunks ("sampled", "scale").
const SAMPLE_CHUNKS := 600
const BAKE_LAYERS: Array[StringName] = [
	&"terrain", &"terrain_near", &"buildings_near", &"buildings", &"buildings_far", &"grid"
]

var _out := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var scenario := args[0] if not args.is_empty() else "suwalki_battle"
	if scenario == "layer":
		_layer_stats()
		print("MEASURE " + JSON.stringify(_out))
		quit(0)
		return
	var started := Time.get_ticks_msec()
	var state := Scenario.build(scenario, MAP_SEED, FactionRegistry.DEFAULT_IDS)
	_out["scenario"] = scenario
	_out["state_ms"] = Time.get_ticks_msec() - started
	var view := MapView.new()
	view._ready()
	view.quality = GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	started = Time.get_ticks_msec()
	view.land_cover = BattleCover.for_battle(null, scenario, MAP_SEED, state.map.grid())
	RiverWidths.apply(state.map.grid(), view.land_cover)
	view.satellite = BattleCover.colour_for_battle(null, scenario, MAP_SEED)
	view.theatre = BattleCover.theatre_for_battle(null, scenario, MAP_SEED)
	view.real_parcels = BattleCover.parcels_for_battle(null, scenario, MAP_SEED)
	view.tree_features = BattleCover.tree_features_for_battle(null, scenario, MAP_SEED)
	_out["cover_ms"] = Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	view.build(state.map.grid())
	_out["map_build_ms"] = Time.get_ticks_msec() - started
	_out["ring_stats"] = view.ring_stats
	_out["ribbon_stats"] = FeatureRibbons.stats.duplicate()
	var rect := view.terrain().lattice.rect()
	var mpu := MapScale.metres_per_unit
	_out["area_km2"] = rect.size.x * rect.size.y * mpu * mpu / 1.0e6
	_out["hexes"] = state.map.grid().coords().size()
	_out["road_km"] = _road_km(state.map.grid())
	_out["load_meshes"] = _mesh_sizes(view)
	if args.has("--formats-only"):
		_measure_formats(view)
		print("MEASURE " + JSON.stringify(_out))
		view.free()
		quit(0)
		return
	_measure_ribbons(view, state.map.grid())
	_measure_coarse(view)
	_measure_buildings(view)
	_measure_layers(view)
	if args.has("--formats"):
		_measure_formats(view)
	print("MEASURE " + JSON.stringify(_out))
	view.free()
	quit(0)


## The whole theatre layer (every chunk of data/maps/suwalki_tactical): chunks, hexes, road km
## (each run once: way id + first vertex) per class, buildings (each id once), load + decode ms.
func _layer_stats() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	var keys: Array[Vector2i] = []
	for name in DirAccess.get_files_at("res://data/maps/suwalki_tactical"):
		if name.begins_with("chunk_") and name.ends_with(".res"):
			var parts := name.get_basename().split("_")
			keys.append(Vector2i(int(parts[1]), int(parts[2])))
	var seen_runs := {}
	var seen_buildings := {}
	var km_by_class := {}
	var started := Time.get_ticks_msec()
	for key in keys:
		var roads := layer.roads_chunk(key)
		if roads != null:
			for i in roads.run_count():
				var run := "%d/%d" % [roads.run_way_ids[i], roads.run_starts[i]]
				if seen_runs.has(run):
					continue
				seen_runs[run] = true
				var line := roads.run_polyline(i)
				var length := 0.0
				for k in range(1, line.size()):
					length += line[k].distance_to(line[k - 1])
				var cls := roads.run_classes[i]
				km_by_class[cls] = float(km_by_class.get(cls, 0.0)) + length / 1000.0
		var buildings := layer.buildings_chunk(key)
		if buildings != null:
			for id in buildings.ids:
				seen_buildings[id] = true
	var total_km := 0.0
	for cls: int in km_by_class:
		total_km += km_by_class[cls]
	_out["layer"] = {
		"chunks": keys.size(),
		"road_km": total_km,
		"road_km_by_class": km_by_class,
		"buildings": seen_buildings.size(),
		"read_ms": Time.get_ticks_msec() - started,
	}


## Kilometres of real road in the grid (RoadGeometry runs).
static func _road_km(grid: HexGrid) -> float:
	var roads := grid.roads()
	if roads == null:
		return 0.0
	var total := 0.0
	for i in roads.run_count():
		var line := roads.run_polyline(i)
		for k in range(1, line.size()):
			total += line[k].distance_to(line[k - 1])
	return total / 1000.0


## Bytes of the arrays of the meshes MapView.build made, grouped by node name without the chunk
## suffix (TerrainFar_3_4 -> TerrainFar).
func _mesh_sizes(view: MapView) -> Dictionary:
	var result := {}
	for node in view.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh == null or not instance.mesh is ArrayMesh:
			continue
		var key := _group_name(instance.name)
		var entry: Dictionary = result.get_or_add(key, {"count": 0, "raw": 0, "zstd": 0})
		var sizes := _sizes(_payload(instance.mesh))
		entry["count"] += 1
		entry["raw"] += sizes.x
		entry["zstd"] += sizes.y
	return result


static func _group_name(node_name: String) -> String:
	var parts := node_name.split("_")
	while parts.size() > 1 and parts[-1].is_valid_int():
		parts.remove_at(parts.size() - 1)
	return "_".join(parts)


## The ribbons (roads, water surfaces, bridges) rebuilt on one core and on all cores.
func _measure_ribbons(view: MapView, grid: HexGrid) -> void:
	var result := {}
	for threads in [false, true]:
		var root := Node3D.new()
		view.threads = threads
		var started := Time.get_ticks_usec()
		FeatureRibbons.add_to(
			root,
			grid,
			view._ribbon_drape,
			view._terrain_material(),
			view.quality,
			false,
			view.surface().water,
			view._road_drape,
			threads
		)
		var ms := (Time.get_ticks_usec() - started) / 1000.0
		var key := "all" if threads else "one"
		result[key + "_ms"] = ms
		result[key + "_steps"] = FeatureRibbons.stats.duplicate()
		if threads:
			var sizes := {}
			for node in root.find_children("*", "MeshInstance3D", true, false):
				var mesh := (node as MeshInstance3D).mesh
				var s := _sizes(_payload(mesh))
				sizes[String(node.name)] = {"raw": s.x, "zstd": s.y, "deflate": s.z}
			result["sizes"] = sizes
		root.free()
	view.threads = true
	_out["ribbons"] = result


## The coarse terrain (every chunk, stride 4) on one core and on all cores.
func _measure_coarse(view: MapView) -> void:
	var terrain := view.terrain()
	var chunks := terrain.all_chunks()
	var plans: Array = []
	plans.resize(chunks.size())
	var started := Time.get_ticks_usec()
	for k in chunks.size():
		plans[k] = terrain.plan(chunks[k], TerrainChunks.COARSE_STRIDE)
	var one := (Time.get_ticks_usec() - started) / 1000.0
	var raw := 0
	var zstd := 0
	for plan: Variant in plans:
		var s := _sizes(plan)
		raw += s.x
		zstd += s.y
	started = Time.get_ticks_usec()
	var task := func(k: int) -> void:
		plans[k] = terrain.plan(chunks[k], TerrainChunks.COARSE_STRIDE)
	var id := WorkerThreadPool.add_group_task(task, chunks.size(), -1, true, "coarse")
	WorkerThreadPool.wait_for_group_task_completion(id)
	var all := (Time.get_ticks_usec() - started) / 1000.0
	_out["terrain_coarse"] = {
		"chunks": chunks.size(), "one_ms": one, "all_ms": all, "raw": raw, "zstd": zstd
	}


## Buildings: the set (BuildingSet.make), the ground fit of every building and the footprint
## mask tiles, each on one core (the fit and the mask are per building / tile: all cores divide).
func _measure_buildings(view: MapView) -> void:
	var field := view.buildings()
	if field == null:
		return
	var bset := field.buildings()
	var result := {"count": bset.count()}
	var started := Time.get_ticks_usec()
	var again := BuildingSet.make(bset.geometry, bset.origin, false, view._grid.roads())
	result["set_one_ms"] = (Time.get_ticks_usec() - started) / 1000.0
	started = Time.get_ticks_usec()
	again = BuildingSet.make(bset.geometry, bset.origin, true, view._grid.roads())
	result["set_all_ms"] = (Time.get_ticks_usec() - started) / 1000.0
	result["set_ok"] = again.count() == bset.count()
	var ground := field.ground()
	started = Time.get_ticks_usec()
	for i in bset.count():
		if bset.drawable[i] != 0:
			ground.fit(i)
	result["fit_one_ms"] = (Time.get_ticks_usec() - started) / 1000.0
	var mask := field.mask()
	for level in 2:
		var tiles := {}
		for i in bset.count():
			if bset.drawable[i] == 0:
				continue
			for p in bset.box_corners(i):
				tiles[BuildingMask.tile_of(p)] = true
		started = Time.get_ticks_usec()
		var raw := 0
		var zstd := 0
		for tile: Vector2i in tiles:
			var bits := mask.raster(level, tile)
			raw += bits.size()
			zstd += bits.compress(FileAccess.COMPRESSION_ZSTD).size()
		result["mask%d" % level] = {
			"tiles": tiles.size(),
			"one_ms": (Time.get_ticks_usec() - started) / 1000.0,
			"raw": raw,
			"zstd": zstd
		}
	_out["buildings"] = result


## Every chunk of each bake candidate layer planned on one core, then on all cores.
func _measure_layers(view: MapView) -> void:
	var result := {}
	var field := view.buildings()
	for layer in view.chunks().layers():
		if layer.id not in BAKE_LAYERS:
			continue
		var chunks := _chunks_of(layer, view)
		var total := chunks.size()
		if total > SAMPLE_CHUNKS:
			var sample: Array[Vector2i] = []
			for k in SAMPLE_CHUNKS:
				sample.append(chunks[floori(float(k) * total / SAMPLE_CHUNKS)])
			chunks = sample
		var raw := 0
		var zstd := 0
		var deflate := 0
		var vertices := 0
		var one := 0.0
		var plans: Array = []
		for chunk in chunks:
			var started := Time.get_ticks_usec()
			var plan: Variant = _plan_unmasked(layer, chunk, field)
			one += (Time.get_ticks_usec() - started) / 1000.0
			var payload: Variant = _payload(plan)
			var s := _sizes(payload)
			raw += s.x
			zstd += s.y
			deflate += s.z
			vertices += _vertex_count(payload)
		plans.clear()
		if field != null:
			field._meshes.clear_caches()
		plans.resize(chunks.size())
		var started := Time.get_ticks_usec()
		var task := func(k: int) -> void: plans[k] = _plan_unmasked(layer, chunks[k], field)
		var id := WorkerThreadPool.add_group_task(task, chunks.size(), -1, true, "bake")
		WorkerThreadPool.wait_for_group_task_completion(id)
		var all := (Time.get_ticks_usec() - started) / 1000.0
		var scale := float(total) / chunks.size()
		result[String(layer.id)] = {
			"chunk_size": layer.chunk_size,
			"chunks": total,
			"sampled": chunks.size(),
			"scale": scale,
			"one_ms": one,
			"all_ms": all,
			"raw": raw,
			"zstd": zstd,
			"deflate": deflate,
			"vertices": vertices,
		}
	_out["layers"] = result


## A layer's plan of `chunk` without the building mask rasterising (measured on its own).
static func _plan_unmasked(layer: ChunkLayer, chunk: Vector2i, field: BuildingField) -> Variant:
	if not layer.plan_part.is_valid() or field == null:
		return layer.plan(chunk)
	var count := layer.part_count(chunk)
	var parts := []
	for part in count:
		parts.append(layer.plan_part.call(chunk, part, count))
	var lod := BuildingField.LAYERS.find(layer.id)
	return field.assemble(lod, parts)


## The chunks of `layer` with content: every chunk of the area; for the building tiles only the
## tiles that hold buildings.
static func _chunks_of(layer: ChunkLayer, view: MapView) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var lod := BuildingField.LAYERS.find(layer.id)
	if lod >= 0:
		for tile: Vector2i in view.buildings().buildings().index[lod]:
			result.append(tile)
		return result
	var first := layer.chunk_at(layer.area.position.x, layer.area.position.y)
	var last := layer.chunk_at(layer.area.end.x - 0.001, layer.area.end.y - 0.001)
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			result.append(Vector2i(x, z))
	return result


## The plan with every ArrayMesh replaced by its surface arrays and other objects dropped.
static func _payload(value: Variant) -> Variant:
	match typeof(value):
		TYPE_OBJECT:
			var mesh := value as ArrayMesh
			if mesh == null:
				return null
			var surfaces := []
			for s in mesh.get_surface_count():
				surfaces.append(mesh.surface_get_arrays(s))
			return surfaces
		TYPE_DICTIONARY:
			var out := {}
			for key: Variant in value:
				out[key] = _payload(value[key])
			return out
		TYPE_ARRAY:
			var out := []
			for item: Variant in value:
				out.append(_payload(item))
			return out
	return value


## Vertices in a payload (every PackedVector3Array counted once under its first array key).
static func _vertex_count(value: Variant) -> int:
	match typeof(value):
		TYPE_PACKED_VECTOR3_ARRAY:
			return (value as PackedVector3Array).size()
		TYPE_DICTIONARY:
			var total := 0
			for key: Variant in value:
				if key == "normals":
					continue
				total += _vertex_count(value[key])
			return total
		TYPE_ARRAY:
			var arr := value as Array
			if arr.size() == Mesh.ARRAY_MAX and typeof(arr[0]) == TYPE_PACKED_VECTOR3_ARRAY:
				return (arr[0] as PackedVector3Array).size()
			var total := 0
			for item: Variant in arr:
				total += _vertex_count(item)
			return total
	return 0


## (raw, zstd, deflate) bytes of var_to_bytes(value).
static func _sizes(value: Variant) -> Vector3i:
	if value == null:
		return Vector3i.ZERO
	var bytes := var_to_bytes(value)
	return Vector3i(
		bytes.size(),
		bytes.compress(FileAccess.COMPRESSION_ZSTD).size(),
		bytes.compress(FileAccess.COMPRESSION_DEFLATE).size()
	)


## File format candidates on the LOD1 building tiles and the near terrain chunks of the cut:
## size on disk and read time (file -> ArrayMesh ready to add) per candidate.
func _measure_formats(view: MapView) -> void:
	var dir := "user://bake_spike/formats"
	DirAccess.make_dir_recursive_absolute(dir)
	var result := {}
	var field := view.buildings()
	for layer in view.chunks().layers():
		if layer.id != &"buildings" and layer.id != &"terrain_near":
			continue
		var meshes: Array[ArrayMesh] = []
		for chunk in _chunks_of(layer, view):
			var arrays := _arrays_of(layer, chunk, field)
			if arrays.is_empty():
				continue
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, _format(arrays))
			meshes.append(mesh)
			if meshes.size() >= 200:
				break
		result[String(layer.id)] = _formats_of(meshes, dir + "/" + String(layer.id))
	_out["formats"] = result


## One mesh's arrays of a layer plan (the near terrain's "arrays", a building tile's mesh).
static func _arrays_of(layer: ChunkLayer, chunk: Vector2i, field: BuildingField) -> Array:
	var plan: Variant = _plan_unmasked(layer, chunk, field)
	if plan is Dictionary and (plan as Dictionary).get("mesh") is ArrayMesh:
		return ((plan as Dictionary)["mesh"] as ArrayMesh).surface_get_arrays(0)
	if plan is Dictionary and (plan as Dictionary).get("arrays") is Array:
		return (plan as Dictionary)["arrays"]
	return []


static func _format(arrays: Array) -> int:
	var format := 0
	if arrays[Mesh.ARRAY_CUSTOM0] != null:
		format |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	if arrays[Mesh.ARRAY_CUSTOM1] != null:
		format |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
	return format


## Writes `meshes` as (a) .res ArrayMesh, (b) .res with FLAG_COMPRESS, (c) var_to_bytes of the
## arrays + zstd, (d) the same + deflate, (e) one zstd blob of the raw surface vertex buffers
## (RenderingServer surface data); reads each back to a mesh and times it.
static func _formats_of(meshes: Array[ArrayMesh], prefix: String) -> Dictionary:
	var result := {"meshes": meshes.size()}
	for kind in ["res", "res_compress", "arrays_zstd", "arrays_deflate", "surface_zstd"]:
		var bytes := 0
		var write_ms := 0.0
		var read_ms := 0.0
		for k in meshes.size():
			var path := "%s_%d_%s" % [prefix, k, kind]
			var started := Time.get_ticks_usec()
			if kind.begins_with("res"):
				path += ".res"
				var flags := ResourceSaver.FLAG_COMPRESS if kind == "res_compress" else 0
				ResourceSaver.save(meshes[k], path, flags)
			elif kind == "surface_zstd":
				var raw := var_to_bytes(meshes[k].get("_surfaces"))
				var file := FileAccess.open(path, FileAccess.WRITE)
				file.store_32(raw.size())
				file.store_buffer(raw.compress(FileAccess.COMPRESSION_ZSTD))
				file.close()
			else:
				var mode := (
					FileAccess.COMPRESSION_ZSTD
					if kind == "arrays_zstd"
					else FileAccess.COMPRESSION_DEFLATE
				)
				var raw := var_to_bytes(meshes[k].surface_get_arrays(0))
				var file := FileAccess.open(path, FileAccess.WRITE)
				file.store_32(raw.size())
				file.store_buffer(raw.compress(mode))
				file.close()
			write_ms += (Time.get_ticks_usec() - started) / 1000.0
			bytes += FileAccess.get_file_as_bytes(path).size()
			started = Time.get_ticks_usec()
			var loaded: ArrayMesh
			if kind.begins_with("res"):
				loaded = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
			elif kind == "surface_zstd":
				var file := FileAccess.open(path, FileAccess.READ)
				var size := file.get_32()
				var packed := file.get_buffer(file.get_length() - 4)
				loaded = ArrayMesh.new()
				loaded.set(
					"_surfaces", bytes_to_var(packed.decompress(size, FileAccess.COMPRESSION_ZSTD))
				)
				if (
					var_to_bytes(loaded.get("_surfaces"))
					!= var_to_bytes(meshes[k].get("_surfaces"))
				):
					push_error("format surface_zstd: %s differs after reading" % path)
			else:
				var mode := (
					FileAccess.COMPRESSION_ZSTD
					if kind == "arrays_zstd"
					else FileAccess.COMPRESSION_DEFLATE
				)
				var file := FileAccess.open(path, FileAccess.READ)
				var size := file.get_32()
				var packed := file.get_buffer(file.get_length() - 4)
				var arrays: Array = bytes_to_var(packed.decompress(size, mode))
				loaded = ArrayMesh.new()
				loaded.add_surface_from_arrays(
					Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, _format(arrays)
				)
			read_ms += (Time.get_ticks_usec() - started) / 1000.0
			if loaded == null or loaded.get_surface_count() != 1:
				push_error("format %s: %s did not read back" % [kind, path])
		result[kind] = {"bytes": bytes, "write_ms": write_ms, "read_ms": read_ms}
	return result
