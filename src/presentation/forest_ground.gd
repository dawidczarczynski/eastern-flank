class_name ForestGround
extends RefCounted
## The ground the GPU-placed forest stands on (ForestField, ADR 0027): the drawn heights as an RF
## image of `cells` + 1 vertices `TerrainLattice.STEP` apart from `origin` (the impostor shader's
## and the full-tree compute pass's `heights`) and the same ground as a Callable(x, z) -> float for
## the GDScript reference (ForestFill). Over the playable mesh it is the TerrainLattice; it
## extends (TASK-204) over the tree band of the backdrop ring with the ring's one
## height raster (BackdropMesh.mesh_height_at), so the ring trees stand on the drawn ring.

var origin := Vector2.ZERO
var cells := Vector2i.ZERO
var image: Image
var height_at: Callable


## The lattice alone (the forest of the playable mesh).
static func of_lattice(lattice: TerrainLattice) -> ForestGround:
	var result := ForestGround.new()
	result.origin = lattice.origin
	result.cells = lattice.cells
	result.image = ForestFill.height_image(lattice)
	result.height_at = lattice.mesh_height_at
	return result


## The lattice continued over `rect` (grown to whole lattice steps) by `ring_height`
## (Callable(x, z) -> float, the ring raster) outside the lattice's rectangle. With `threads` the
## ring texels are filled on the WorkerThreadPool (one row per task).
static func extended(
	lattice: TerrainLattice, ring_height: Callable, rect: Rect2, threads := false
) -> ForestGround:
	var step := TerrainLattice.STEP
	var inner := lattice.rect()
	var lead := Vector2i(((inner.position - rect.position) / step).ceil()).max(Vector2i.ZERO)
	var trail := Vector2i(((rect.end - inner.end) / step).ceil()).max(Vector2i.ZERO)
	var result := ForestGround.new()
	result.origin = lattice.origin - Vector2(lead) * step
	result.cells = lattice.cells + lead + trail
	var size := result.cells + Vector2i.ONE
	var rows: Array = []
	rows.resize(size.y)
	var origin := result.origin
	var lattice_cells := lattice.cells
	var fill_row := func(j: int) -> void:
		var out := PackedFloat32Array()
		out.resize(size.x)
		var inside_z := j >= lead.y and j <= lead.y + lattice_cells.y
		for i in size.x:
			if inside_z and i >= lead.x and i <= lead.x + lattice_cells.x:
				continue  # the lattice's own heights, blitted below
			out[i] = ring_height.call(origin.x + i * step, origin.y + j * step)
		rows[j] = out
	if threads:
		var id := WorkerThreadPool.add_group_task(
			LoadJobs.wrap_group(fill_row, size.y, "Forest ground"),
			size.y,
			-1,
			true,
			"Forest ground"
		)
		WorkerThreadPool.wait_for_group_task_completion(id)
	else:
		for j in size.y:
			fill_row.call(j)
	var bytes := PackedFloat32Array()
	for j in size.y:
		bytes.append_array(rows[j])
	result.image = Image.create_from_data(
		size.x, size.y, false, Image.FORMAT_RF, bytes.to_byte_array()
	)
	var own := ForestFill.height_image(lattice)
	result.image.blit_rect(own, Rect2i(Vector2i.ZERO, own.get_size()), lead)
	result.height_at = func(x: float, z: float) -> float:
		if inner.has_point(Vector2(x, z)):
			return lattice.mesh_height_at(x, z)
		return ring_height.call(x, z)
	return result


## Height of the image's vertex (i, j) (tests).
func vertex_height(i: int, j: int) -> float:
	return image.get_pixel(i, j).r
