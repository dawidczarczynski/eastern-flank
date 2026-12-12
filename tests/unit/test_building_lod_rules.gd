extends TestCase
## TASK-195a rules of the building layer that need no map: the bounded per-id mesh cache (least
## recently used dropped) and the `true`-preset-only switch.


func after_each() -> void:
	VisualScale.reset()


func test_the_mesh_cache_drops_the_least_recently_used() -> void:
	var cache := BuildingMeshes.MeshCache.new(3)
	for id in [1, 2, 3]:
		cache.put(id, {"id": id})
	assert_eq(cache.take(1), {"id": 1}, "a hit")
	cache.put(4, {"id": 4})
	assert_eq(cache.size(), 3, "bounded")
	assert_eq(cache.take(2), null, "the least recently used went")
	assert_true(cache.take(1) != null and cache.take(3) != null and cache.take(4) != null)
	assert_eq(BuildingMeshes.CACHE_ENTRIES, 20000)


func test_buildings_are_drawn_in_the_true_preset_only() -> void:
	var grid := HexGrid.new()
	grid.set_buildings_source(func() -> BuildingGeometry: return BuildingGeometry.new())
	for preset: StringName in [&"balanced", &"current"]:
		VisualScale.apply(preset)
		assert_false(BuildingField.active(grid), "no layer in %s" % preset)
	VisualScale.apply(VisualScale.TRUE_PRESET)
	assert_true(BuildingField.active(grid), "a map with buildings in `true`")
	assert_false(BuildingField.active(HexGrid.new()), "a generated map draws none")
	assert_false(BuildingField.active(null))
