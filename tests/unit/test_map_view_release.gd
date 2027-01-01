extends TestCase
## TASK-329: a MapView that goes away takes its ground with it. Its parts hold each other through
## callables and back references; whatever keeps one of them keeps the whole map in memory.

const Fixtures := preload("res://tests/fixtures.gd")


func test_a_freed_view_leaves_nothing_of_its_map() -> void:
	var held := _parts_of_a_freed_view()
	assert_true(held.size() >= 6, "the parts were there")
	for name: String in held.keys():
		var part: WeakRef = held[name]
		assert_true(part.get_ref() == null, "%s is gone" % name)


## Part name -> weak reference. In a function of its own: no temporary of the test holds a part.
func _parts_of_a_freed_view() -> Dictionary:
	var view: MapView = Fixtures.map_view(Fixtures.plains_grid(4), {"terrain_lod": true})
	var held := {}
	for name: String in [
		"_chunks", "_terrain", "_lattice", "_near", "_surface", "_ground_material"
	]:
		var part: Variant = view.get(name)
		if part != null:
			held[name] = weakref(part)
	view.free()
	return held


func test_the_cycle_paths_do_not_hold_their_paving() -> void:
	var paving := TownPaving.new()
	var paths := TownCyclePaths.new(paving, PackedInt32Array())
	var held: WeakRef = weakref(paving)
	paving = null
	assert_true(held.get_ref() == null)
	assert_true(paths != null)
