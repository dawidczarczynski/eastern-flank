class_name CropStripMesh
extends RefCounted
## The mesh of one standing-crop row segment (TASK-217d, CropPlantField; variant B of
## docs/design/crop_plants.html): three quads in a unit frame – x along the row (-0.5..0.5 of the
## segment length), y up (0..1 of the plant height). Card 0 is the vertical strip, card 1 the same
## strip the shader leans across the row (70 degrees), card 2 the thin canopy at ear height
## (z across the row, -0.5..0.5 of the canopy width; the shader sets its height). UV2.x carries the
## card number; UV is the card's own 0..1 (the shader picks the atlas cell).

const CARDS := 3
const VERTICES := 4 * CARDS


static func build() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	for card in CARDS:
		var base := vertices.size()
		for corner in [
			Vector2(-0.5, 0.0), Vector2(0.5, 0.0), Vector2(0.5, 1.0), Vector2(-0.5, 1.0)
		]:
			var c: Vector2 = corner
			if card == 2:
				# Canopy: lies in x / z; v runs across the row.
				vertices.append(Vector3(c.x, 0.0, c.y - 0.5))
				uvs.append(Vector2(c.x + 0.5, c.y))
			else:
				vertices.append(Vector3(c.x, c.y, 0.0))
				uvs.append(Vector2(c.x + 0.5, 1.0 - c.y))
			uv2s.append(Vector2(card, 0.0))
		indices.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
