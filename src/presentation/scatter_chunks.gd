class_name ScatterChunks
extends RefCounted
## Rocks of a MapView as chunked MultiMeshes (TASK-108 performance): one MultiMeshInstance3D per
## TreeField chunk under one parent node. A single node for the whole map had a map-sized AABB, so
## every rock was drawn every frame wherever the camera looked; chunks are frustum culled.


## The parent node `node_name` with the chunk nodes "<node_name>_<x>_<z>".
static func build(
	node_name: String,
	mesh: Mesh,
	material: Material,
	transforms: Array[Transform3D],
	colors: PackedColorArray
) -> Node3D:
	var parent := Node3D.new()
	parent.name = node_name
	var groups: Dictionary = {}  # chunk -> Array of instance indices
	for i in transforms.size():
		(groups.get_or_add(TreeField.chunk_of(transforms[i].origin), []) as Array).append(i)
	var chunks := groups.keys()
	chunks.sort()
	for chunk: Vector2i in chunks:
		var members: Array = groups[chunk]
		var chunk_transforms: Array[Transform3D] = []
		var chunk_colors := PackedColorArray()
		for index: int in members:
			chunk_transforms.append(transforms[index])
			if not colors.is_empty():
				chunk_colors.append(colors[index])
		for node in build_chunk(node_name, mesh, material, chunk_transforms, chunk_colors, chunk):
			parent.add_child(node)
	return parent


## The node of one chunk (TASK-072b: the chunked world builds them one chunk at a time):
## "<node_name>_<x>_<z>". `transforms` are world transforms of the chunk's instances.
static func build_chunk(
	node_name: String,
	mesh: Mesh,
	material: Material,
	transforms: Array[Transform3D],
	colors: PackedColorArray,
	chunk: Vector2i
) -> Array[MultiMeshInstance3D]:
	var result: Array[MultiMeshInstance3D] = []
	if transforms.is_empty():
		return result
	var members: Array = range(transforms.size())
	var origin := TreeField.chunk_center(chunk)
	var near := _chunk(mesh, material, transforms, colors, members, origin)
	near.name = "%s_%d_%d" % [node_name, chunk.x, chunk.y]
	result.append(near)
	return result


## One chunk: the `members` of `transforms` / `colors` relative to `origin`.
static func _chunk(
	mesh: Mesh,
	material: Material,
	transforms: Array[Transform3D],
	colors: PackedColorArray,
	members: Array,
	origin: Vector3
) -> MultiMeshInstance3D:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = not colors.is_empty()
	multi.mesh = mesh
	multi.instance_count = members.size()
	for k in members.size():
		var index: int = members[k]
		var t := transforms[index]
		multi.set_instance_transform(k, Transform3D(t.basis, t.origin - origin))
		if multi.use_colors:
			multi.set_instance_color(k, colors[index])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multi
	instance.material_override = material
	instance.position = origin
	# No shadows: small, and once drawn into every cascade they cost most of the frame.
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance
