extends TestCase
## TASK-240: every combat effect's warm_up() is a no-op outside the tree (no error, no node added,
## nothing shown, no leaked node) – the headless runner has no tree with a viewport; what the
## warm-up compiles is measured by the frame suite (`first_fight` must show 0 compiles).

const AT := Vector3(3.0, 1.0, -2.0)
const QUALITY := {"particles": true, "fx_lights": true}

var _free: Array[Node] = []


func after_each() -> void:
	for node in _free:
		if is_instance_valid(node):
			node.free()
	_free.clear()


func _keep(node: Node) -> Node:
	_free.append(node)
	return node


## Every node below `root` with its visibility, as text (for before / after comparisons).
func _shown(root: Node) -> String:
	var lines := PackedStringArray()
	for node in root.find_children("*", "Node3D", true, false):
		lines.append("%s %s" % [root.get_path_to(node), (node as Node3D).visible])
	return "\n".join(lines)


func _owners() -> Array[Node]:
	var pool := _keep(SalvoFxPool.new()) as SalvoFxPool
	pool.with_lights = true
	var smoke := _keep(WreckSmokePool.new()) as WreckSmokePool
	smoke.setup(2, 30.0, 90.0, 4)
	var owners: Array[Node] = [
		_keep(MuzzleFlash.new().setup(true)),
		pool,
		_keep(InfantryFire.create(_keep(Node.new()), QUALITY, pool)),
		smoke,
	]
	return owners


func _warm(owner: Node) -> void:
	owner.call("warm_up", AT)


func test_warm_up_outside_the_tree_changes_nothing() -> void:
	for owner in _owners():
		var before := _shown(owner)
		var children := owner.get_child_count()
		_warm(owner)
		assert_eq(owner.get_child_count(), children, "%s added a node" % owner.name)
		assert_eq(_shown(owner), before, "%s showed something" % owner.name)
		owner.call("end_warm_up")
		assert_eq(_shown(owner), before, "%s end_warm_up" % owner.name)


func test_warm_up_outside_the_tree_leaks_no_node() -> void:
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for owner in _owners():
		_warm(owner)
		owner.call("end_warm_up")
	after_each()
	assert_eq(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), orphans)


func test_rocket_volley_warm_up_needs_a_parent_in_the_tree() -> void:
	var parent := _keep(Node3D.new())
	assert_eq(RocketVolley.warm_up(parent, AT), null)
	assert_eq(parent.get_child_count(), 0)
	assert_eq(RocketVolley.warm_up(null, AT), null)
