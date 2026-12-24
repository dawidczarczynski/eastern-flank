extends SceneTree
## Times NavGrid.reachable_area on the Suwalki battle map, native against GDScript, on the same
## queries (TASK-298): tools/bench_nav.sh. Also checks that both return the same.

const REPEATS := 5
const STARTS: Array[Vector2i] = [
	Vector2i(4, 12), Vector2i(12, 8), Vector2i(20, 14), Vector2i(28, 20), Vector2i(36, 6)
]


func _initialize() -> void:
	var map := TacticalMap.from_imported(ImportedMap.find(Scenario.SUWALKI_MAP_ID))
	var nav := NavGrid.build(map)
	print("BENCH %s, %d x %d cells" % [OS.get_name(), nav.width, nav.height])
	if not NavGrid.has_native():
		print("BENCH no native library: GDScript only")
	for metres: float in [1250.0, 4500.0]:
		var budget := NavGrid.cost_of(metres, 1)
		var native_ms := PackedFloat64Array()
		var script_ms := PackedFloat64Array()
		var cells := PackedInt32Array()
		for hex in STARTS:
			var start := nav.cell_of(map.hex_centre(MapTiles.offset_to_axial(hex.x, hex.y)))
			if not nav.is_open(start):
				continue
			var found := {}
			if NavGrid.has_native():
				for k in REPEATS:
					var at := Time.get_ticks_usec()
					found = nav._native.call(&"search_area", start, budget, PackedVector3Array())
					native_ms.append((Time.get_ticks_usec() - at) / 1000.0)
			var from := Time.get_ticks_usec()
			var script := nav._search_area(start, budget, PackedVector3Array())
			script_ms.append((Time.get_ticks_usec() - from) / 1000.0)
			cells.append((script["cells"] as PackedInt32Array).size())
			if not found.is_empty():
				for key: String in ["cells", "costs", "rect", "dist", "parent"]:
					if found[key] != script[key]:
						print("BENCH DIFFERENT %s at %s" % [key, hex])
				if Array(found["boundary"]) != Array(script["boundary"]):
					print("BENCH DIFFERENT boundary at %s" % hex)
			var goal: int = (script["cells"] as PackedInt32Array)[-1]
			for native: bool in [true, false]:
				if native and not NavGrid.has_native():
					continue
				NavGrid.use_native = native
				var fresh := NavGrid.build(map)
				var a := nav.cell_centre(start)
				var b := nav.cell_centre(goal)
				from = Time.get_ticks_usec()
				var path := fresh.find_path(a, b, budget)
				var first := (Time.get_ticks_usec() - from) / 1000.0
				from = Time.get_ticks_usec()
				# The area is cached now, the path to a neighbour is not.
				fresh.find_path(a, b + Vector2(0.5, 0.5), budget)
				var second := (Time.get_ticks_usec() - from) / 1000.0
				print(
					(
						"BENCH   path %s native %s: %d points, cold %.1f ms, in the area %.1f ms"
						% [hex, native, (path["path"] as PackedVector2Array).size(), first, second]
					)
				)
		print("BENCH %d m: cells %s" % [metres, cells])
		print("BENCH   native   %s" % _line(native_ms))
		print("BENCH   GDScript %s" % _line(script_ms))
	quit()


func _line(times: PackedFloat64Array) -> String:
	if times.is_empty():
		return "-"
	times.sort()
	@warning_ignore("integer_division")
	return "median %.1f ms, max %.1f ms" % [times[times.size() / 2], times[-1]]
