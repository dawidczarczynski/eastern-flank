class_name RoadPatchMesh
extends RefCounted
## The mesh of the junction patches of the real roads (RoadJunctions; split from RoadRibbons,
## TASK-275i): appended to RoadRibbons.MeshArrays as the strips are, with the vertices and
## triangles written without a call per vertex or triangle (the arrays of one _patch_vertex /
## RoadRibbons._triangle call each, before).

## A junction patch vertex's CUSTOM0 (no direction, no grass, no end fade).
const _PATCH_CUSTOM0: PackedFloat32Array = [0.0, 0.0, 0.0, 1.0]
## Fan vertices whose CUSTOM0 one slice of _patch_custom0s covers.
const _PATCH_FAN_MAX := 1024

## _PATCH_CUSTOM0 _PATCH_FAN_MAX times (made at load: read only on the workers).
static var _patch_custom0s := _repeated(_PATCH_CUSTOM0, _PATCH_FAN_MAX)


static func _repeated(block: PackedFloat32Array, times: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in times:
		out.append_array(block)
	return out


## One junction patch: a fan of triangles from its centre over its boundary, then a verge band
## along each outer chain. CUSTOM1.w = 1 marks junction surface (no wheel paths in the shader).
## The fan shares its vertices (TASK-266): the centre once, each boundary point once, plus a
## second vertex where an edge meets an arm's cut (`trim`: across -half .. +half on that edge).
## TASK-275i: the vertices and triangles are written here (no call per vertex or triangle); the
## same arrays as before.
static func append(out: RoadRibbons.MeshArrays, patch: Dictionary, mpu: float) -> void:
	var surface: int = patch["surface"]
	var rank_value: int = patch["rank"]
	var code := float(
		(
			surface
			+ RoadRibbons.RANK_BIT * rank_value
			+ TownPavingLook.EXT_UNIT * int(patch.get("ext", 0))
		)
	)
	var lift := RoadRibbons.lift_m(rank_value) / mpu
	var centre: Vector2 = patch["centre"]
	var pts: PackedVector2Array = patch["points"]
	var across: PackedFloat32Array = patch["across"]
	var halves: PackedFloat32Array = patch["half"]
	var trim: PackedByteArray = patch["trim"]
	var count := pts.size()
	var centre_half := halves[0] if count > 0 else 1.0
	var chains: Array = patch["chains"]
	var verge := 1.0
	if not chains.is_empty():
		verge = (chains[0]["verge"] as PackedFloat32Array)[0]
	var verts := out.points
	var uv := out.uv
	var dirs := out.dirs
	var custom0 := out.custom0
	var custom1 := out.custom1
	var lifts := out.lift
	var indices := out.indices
	if count > 0:
		# The fan's vertices: (0, 0, 0, 1) custom0, (half, verge, code, 1) custom1, no direction.
		var base := verts.size()
		verts.append(centre / mpu)
		uv.append(Vector2(0.0, 0.0))
		custom1.append(centre_half)
		custom1.append(verge)
		custom1.append(code)
		custom1.append(1.0)
		for k in count:
			verts.append(pts[k] / mpu)
			uv.append(Vector2(0.0, across[k]))
			custom1.append(halves[k])
			custom1.append(verge)
			custom1.append(code)
			custom1.append(1.0)
		for k in count:
			var a := base + 1 + k
			if trim[k] == 1:
				a = verts.size()
				verts.append(pts[k] / mpu)
				uv.append(Vector2(0.0, -across[k]))
				custom1.append(halves[k])
				custom1.append(verge)
				custom1.append(code)
				custom1.append(1.0)
			# _triangle(base, a, c).
			var c := base + 1 + (k + 1) % count
			indices.append(base)
			if (verts[a] - verts[base]).cross(verts[c] - verts[base]) < 0.0:
				indices.append(c)
				indices.append(a)
			else:
				indices.append(a)
				indices.append(c)
		var added := verts.size() - base
		var no_dirs := PackedVector2Array()
		no_dirs.resize(added)
		no_dirs.fill(Vector2.ZERO)
		dirs.append_array(no_dirs)
		var same_lift := PackedFloat32Array()
		same_lift.resize(added)
		same_lift.fill(lift)
		lifts.append_array(same_lift)
		if 4 * added <= _patch_custom0s.size():
			custom0.append_array(_patch_custom0s.slice(0, 4 * added))
		else:
			for k in added:
				custom0.append_array(_PATCH_CUSTOM0)
	for chain: Dictionary in chains:
		if chain.has("walk"):
			TownPavingMesh.append_band(out, chain, code, lift, mpu)
		else:
			_append_band(out, chain, code, lift, mpu)


## The verge band of a patch's outer chain: inner edge on the chain (across = half), outer edge a
## verge further out (to the right of the chain's direction, away from the patch).
static func _append_band(
	out: RoadRibbons.MeshArrays, chain: Dictionary, code: float, lift: float, mpu: float
) -> void:
	var pts: PackedVector2Array = chain["points"]
	var halves: PackedFloat32Array = chain["half"]
	var verges: PackedFloat32Array = chain["verge"]
	var count := pts.size()
	if count < 2:
		return
	var verts := out.points
	var uv := out.uv
	var dirs := out.dirs
	var custom0 := out.custom0
	var custom1 := out.custom1
	var lifts := out.lift
	var indices := out.indices
	var base := verts.size()
	for k in count:
		# _tangent(pts, k), written here: its incoming direction is the mitre's too.
		var n_in := (pts[k] - pts[k - 1]).normalized() if k > 0 else Vector2.ZERO
		var n_out := (pts[k + 1] - pts[k]).normalized() if k < count - 1 else Vector2.ZERO
		var t := n_in + n_out
		if t.length_squared() > 1e-6:
			t = t.normalized()
		else:
			t = (
				n_out
				if n_out != Vector2.ZERO
				else (n_in if n_in != Vector2.ZERO else Vector2.RIGHT)
			)
		var outward := Vector2(t.y, -t.x)
		var miter := 1.0
		if k > 0 and k < count - 1:
			miter = 1.0 / maxf(t.dot(n_in), 1.0 / RoadRibbons.MITRE_MAX)
		var h := halves[k]
		var v := verges[k]
		for side in 2:
			verts.append((pts[k] + outward * v * miter * side) / mpu)
			uv.append(Vector2(0.0, h + v * side))
			dirs.append(outward)
			custom0.append(outward.x)
			custom0.append(outward.y)
			custom0.append(0.0)
			custom0.append(1.0)
			custom1.append(h)
			custom1.append(v)
			custom1.append(code)
			custom1.append(1.0)
			lifts.append(lift)
	for s in count - 1:
		var a := base + 2 * s
		# _triangle(a, a + 1, a + 2), then _triangle(a + 1, a + 3, a + 2).
		var b := a + 1
		var c := a + 2
		var d := a + 3
		indices.append(a)
		if (verts[b] - verts[a]).cross(verts[c] - verts[a]) < 0.0:
			indices.append(c)
			indices.append(b)
		else:
			indices.append(b)
			indices.append(c)
		indices.append(b)
		if (verts[d] - verts[b]).cross(verts[c] - verts[b]) < 0.0:
			indices.append(c)
			indices.append(d)
		else:
			indices.append(d)
			indices.append(c)
