class_name RoadStructures
extends RefCounted
## The structures of the raised roads (TASK-255) from their height profile (RoadElevation), per
## rectangle (a road ribbon chunk, RoadRibbonField): two merged meshes, one concrete (decks with
## parapets, piers, abutments) and one embankment (the earth body under a raised road that is no
## deck: a flat top under the ribbon and the side slopes of RoadEarthworks, closed by a concrete
## wing wall where a deck begins). An interval between two samples belongs to the rectangle of its
## midpoint, a pier or an abutment to the
## rectangle of its point, so neighbouring chunks share nothing. Pure (the ground is a callable),
## deterministic, any thread. Look values, not balance data.

## Deck: carriageway plus this on each side, metres.
const DECK_SHOULDER_M := 1.5
## Concrete parapet on each deck edge, metres.
const PARAPET_WIDTH_M := 0.3
const PARAPET_HEIGHT_M := 0.9
## Longest span between two piers (or a pier and an abutment), metres.
const PIER_SPAN_M := 30.0
## Pier column side and how far it reaches below the ground, metres.
const PIER_SIDE_M := 0.9
const PIER_FOOT_M := 0.05
## Shortest pier worth drawing (deck underside over the ground), metres.
const PIER_MIN_M := 0.5
## Abutment wall thickness (along the road) and depth below the ground, metres.
const ABUTMENT_M := 1.5
const ABUTMENT_FOOT_M := 0.5
## Wing walls reach this far under the ground, and a lower embankment needs none, metres.
const WING_FOOT_M := 0.5
const WING_MIN_M := 0.3
## UV of an embankment vertex that does not fade into the terrain (rail_bank.gdshader: metres up the
## slope from its foot, length of the slope).
const FULL := Vector2(10.0, 10.0)
## A pier stays this far (metres) beyond a lower road's verge.
const PIER_ROAD_CLEAR_M := 1.5
## Half width kept free of piers over a railway (a double track's bed).
const RAIL_HALF_M := 5.1
## Texture tile of the embankment grass, metres.
const GRASS_TILE_M := 6.0
const CONCRETE_COLOR := Color("#8c8a83")
## The terrain's grass layer (Poly Haven, CC0, credited with the ground textures) and its index
## in TerrainTextures.LAYERS (its look tint is applied like the terrain's).
const GRASS_PATH := "res://assets/third_party/textures/ground/grass/albedo.jpg"
const GRASS_LAYER := 0
## Side of the embankment texture, pixels.
const GRASS_SIZE := 512

static var _bank_material: StandardMaterial3D
static var _concrete_material: StandardMaterial3D
static var _grass_mean := Color(0.25, 0.25, 0.15)
## The look values bank_colour reads (taken on the main thread with the material).
static var _grass_tint := Vector3.ONE
static var _satellite_gain := 1.0
static var _near_tint := 0.25


## The concrete (decks, parapets, piers, abutments) and embankment geometry of `rect` (metres,
## half-open): {"concrete": [vertices, normals], "bank": [vertices, normals, uvs, colours],
## "piers": int} with vertices in world units. `ground`: Callable(points: PackedVector2Array
## metres) -> PackedFloat32Array metres; `half` / `verge`: per run carriageway half width and
## verge (m); `colour`: Callable(x, z world units) -> sRGB Color of the satellite layer (invalid:
## none, see bank_colour); `earthworks`: the slopes of `elevation` (null: made here when needed).
static func build(
	elevation: RoadElevation,
	rect: Rect2,
	ground: Callable,
	half: PackedFloat32Array,
	verge: PackedFloat32Array,
	mpu: float,
	colour := Callable(),
	earthworks: RoadEarthworks = null
) -> Dictionary:
	var out := {
		"concrete": [PackedVector3Array(), PackedVector3Array()],
		"bank":
		[PackedVector3Array(), PackedVector3Array(), PackedVector2Array(), PackedColorArray()],
		"piers": 0,
	}
	if elevation == null:
		return out
	var earth := earthworks
	if earth == null:
		earth = RoadEarthworks.of(elevation, ground, half, verge)
	for run in elevation.raised_runs():
		var prof := elevation.profile(run)
		if not _box(prof.points).grow(1.0).intersects(rect.grow(PIER_SPAN_M), true):
			continue
		_append_run(out, elevation, prof, rect, ground, half, verge, mpu)
		var bank_of := earth.bank(run)
		if bank_of != null:
			_append_bank(out, elevation, bank_of, rect, mpu)
	var bank: Array = out["bank"]
	var vertices: PackedVector3Array = bank[0]
	var colours: PackedColorArray = bank[3]
	colours.resize(vertices.size())
	var none := bank_colour(Color(0, 0, 0, 0))
	for k in vertices.size():
		colours[k] = (
			bank_colour(colour.call(vertices[k].x, vertices[k].z)) if colour.is_valid() else none
		)
	bank[3] = colours
	return out


## An ArrayMesh of `arrays` ([vertices, normals] or [vertices, normals, uvs]) with `material`;
## null without triangles.
static func mesh(arrays: Array, material: Material) -> ArrayMesh:
	var vertices: PackedVector3Array = arrays[0]
	if vertices.is_empty():
		return null
	var surface := []
	surface.resize(Mesh.ARRAY_MAX)
	surface[Mesh.ARRAY_VERTEX] = vertices
	surface[Mesh.ARRAY_NORMAL] = arrays[1]
	if arrays.size() > 2:
		surface[Mesh.ARRAY_TEX_UV] = arrays[2]
	if arrays.size() > 3:
		surface[Mesh.ARRAY_COLOR] = arrays[3]
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface)
	result.surface_set_material(0, material)
	return result


## The concrete material (shared).
static func concrete_material() -> StandardMaterial3D:
	if _concrete_material == null:
		_concrete_material = StandardMaterial3D.new()
		_concrete_material.albedo_color = CONCRETE_COLOR
		_concrete_material.roughness = 0.9
	return _concrete_material


## The embankment material: the terrain's grass texture times the vertex colours (`bank_colour`).
## Shared; made on the main thread (RoadRibbonField.setup).
static func bank_material() -> StandardMaterial3D:
	if _bank_material == null:
		_bank_material = StandardMaterial3D.new()
		_bank_material.vertex_color_use_as_albedo = true
		_grass_tint = LookPreset.layer_tints(TerrainGround.LAYER_TINTS)[GRASS_LAYER]
		var values := LookPreset.satellite()
		_satellite_gain = float(values["gain"])
		_near_tint = float(values["near_tint"])
		_bank_material.roughness = 1.0
		if FileAccess.file_exists(GRASS_PATH):
			var image := Image.new()
			if image.load_jpg_from_buffer(FileAccess.get_file_as_bytes(GRASS_PATH)) == OK:
				image.convert(Image.FORMAT_RGB8)
				if image.get_width() > GRASS_SIZE:
					image.resize(GRASS_SIZE, GRASS_SIZE, Image.INTERPOLATE_BILINEAR)
				var small := image.duplicate() as Image
				small.resize(1, 1, Image.INTERPOLATE_BILINEAR)
				_grass_mean = small.get_pixel(0, 0).srgb_to_linear()
				image.generate_mipmaps()
				_bank_material.albedo_texture = ImageTexture.create_from_image(image)
	return _bank_material


## The mean linear colour of bank_material's texture (after bank_material).
static func grass_mean() -> Color:
	return _grass_mean


## The linear vertex colour of an embankment vertex whose ground has the sRGB satellite colour
## `srgb` (alpha 0: none): the texture times it is the grass layer with its look tint, taken
## `near_tint` of the way to the satellite hue as the terrain near the camera takes it
## (SatelliteColour.ground at distance 0); `share` >= 0 takes it that far instead.
static func bank_colour(srgb: Color, share := -1.0) -> Color:
	var mean := _grass_mean
	var tint := _grass_tint
	var target := Color(mean.r * tint.x, mean.g * tint.y, mean.b * tint.z)
	if srgb.a > 0.0:
		var layer := srgb.srgb_to_linear() * _satellite_gain
		target = target.lerp(
			SatelliteColour.hue(target, layer), share if share >= 0.0 else _near_tint
		)
	return Color(
		target.r / maxf(mean.r, 1e-3), target.g / maxf(mean.g, 1e-3), target.b / maxf(mean.b, 1e-3)
	)


## One quad of earth (corners in order, world units; the embankment's texture coordinates) facing
## `outward`, appended to [vertices, normals, uvs]: the railway embankments (RailwayMesh).
static func append_earth(bank: Array, corners: Array, outward: Vector3, mpu: float) -> void:
	_quad_uv(bank[0], bank[1], bank[2], corners, outward, mpu)


## One quad of concrete facing `outward`, appended to [vertices, normals].
static func append_concrete(concrete: Array, corners: Array, outward: Vector3) -> void:
	_quad(concrete[0], concrete[1], corners, outward)


static func _append_run(
	out: Dictionary,
	elevation: RoadElevation,
	prof: RoadElevation.Profile,
	rect: Rect2,
	ground: Callable,
	half: PackedFloat32Array,
	verge: PackedFloat32Array,
	mpu: float
) -> void:
	var n := prof.points.size()
	var run := prof.run
	var h_c := half[run]
	# The ribbon's verge must not overhang the deck (seen from below as a seam).
	var deck_w := h_c + maxf(DECK_SHOULDER_M, verge[run] + PARAPET_WIDTH_M)
	var normals := RoadEarthworks.normals_of(prof.points)
	var top := RoadEarthworks.tops_of(prof)
	var concrete: Array = out["concrete"]
	for k in range(1, n):
		if prof.deck[k - 1] == 0 or prof.deck[k] == 0:
			continue
		var mid := (prof.points[k - 1] + prof.points[k]) * 0.5
		if (prof.raised(k - 1) or prof.raised(k)) and rect.has_point(mid):
			_deck_interval(concrete, prof, normals, top, k, deck_w, mpu)
	_abutments(concrete, prof, normals, top, rect, deck_w, mpu)
	out["piers"] = (
		int(out["piers"]) + _piers(concrete, elevation, prof, rect, ground, half, verge, mpu)
	)


## The embankment of a run in `rect`: per interval the top and both slopes, and wing walls at the
## samples where a deck begins.
static func _append_bank(
	out: Dictionary, elevation: RoadElevation, earth: RoadEarthworks.Bank, rect: Rect2, mpu: float
) -> void:
	var points := earth.profile.points
	var n := points.size()
	for k in range(1, n):
		if not earth.is_bank(k):
			continue
		if rect.has_point((points[k - 1] + points[k]) * 0.5):
			_bank_interval(out["bank"], earth, k, mpu)
		for end: int in [k - 1, k]:
			var next := end + 1 if end == k else end - 1
			var to_deck := (
				elevation.deck_at(points[end], earth.profile.run)
				if next < 0 or next >= n
				else not earth.is_bank(maxi(end, next)) and earth.profile.raised(end)
			)
			if to_deck and rect.has_point(points[end]):
				_wings(out["concrete"], earth, end, 1.0 if end == k else -1.0, mpu)


static func _bank_interval(bank: Array, earth: RoadEarthworks.Bank, k: int, mpu: float) -> void:
	var sides: Array[Vector3] = []  # left edge and foot, right edge and foot of both samples
	for i: int in [k - 1, k]:
		for side in 2:
			sides.append(_edge(earth, i, side, RoadEarthworks.TOP_SINK_M) / mpu)
			sides.append(earth.feet[2 * i + side] / mpu)
	_slope_quad(
		bank, [sides[0], sides[2], sides[6], sides[4]], Vector3.UP, [FULL, FULL, FULL, FULL]
	)
	var across := earth.normals[k - 1] + earth.normals[k]
	for side in 2:
		var uvs := [FULL, FULL, FULL, FULL]
		var corners := [
			sides[2 * side], sides[4 + 2 * side], sides[5 + 2 * side], sides[1 + 2 * side]
		]
		for i in 2:
			if earth.shared[2 * (k - 1 + i) + side] == 1:
				continue
			# Fades out at its foot on the terrain.
			var length := sides[4 * i + 2 * side].distance_to(sides[4 * i + 2 * side + 1]) * mpu
			uvs[i] = Vector2(length, length)
			uvs[3 - i] = Vector2(0.0, length)
		var outward := Vector3(across.x, 0.0, across.y).normalized() * (-1.0 if side == 0 else 1.0)
		_slope_quad(bank, corners, (outward + Vector3.UP).normalized(), uvs)


## The edge of the embankment's top at sample `k` (metres), `sink` under the road.
static func _edge(earth: RoadEarthworks.Bank, k: int, side: int, sink := 0.0) -> Vector3:
	var p := earth.profile.points[k] + earth.normals[k] * earth.half * (-1.0 if side == 0 else 1.0)
	return Vector3(p.x, earth.top[k] - sink, p.y)


## Concrete wing walls closing the open end of an embankment at sample `k`, from the edge of its
## top to the foot on both sides; `towards`: 1 when the deck lies ahead, -1 behind.
static func _wings(
	concrete: Array, earth: RoadEarthworks.Bank, k: int, towards: float, mpu: float
) -> void:
	if earth.top[k] - earth.profile.ground[k] < WING_MIN_M:
		return
	var facing := Vector3(earth.normals[k].y, 0.0, -earth.normals[k].x) * towards
	for side in 2:
		var edge := _edge(earth, k, side)
		var foot := earth.feet[2 * k + side]
		var base := minf(earth.profile.ground[k] - WING_FOOT_M, foot.y)
		var corners := [
			edge / mpu,
			foot / mpu,
			Vector3(foot.x, base, foot.z) / mpu,
			Vector3(edge.x, base, edge.z) / mpu
		]
		_quad(concrete[0], concrete[1], corners, facing)


static func _v(p: Vector2, y: float, mpu: float) -> Vector3:
	return Vector3(p.x / mpu, y / mpu, p.y / mpu)


static func _deck_interval(
	concrete: Array,
	prof: RoadElevation.Profile,
	normals: PackedVector2Array,
	top: PackedFloat32Array,
	k: int,
	deck_w: float,
	mpu: float
) -> void:
	var vs: PackedVector3Array = concrete[0]
	var ns: PackedVector3Array = concrete[1]
	var p0 := prof.points[k - 1]
	var p1 := prof.points[k]
	var n0 := normals[k - 1]
	var n1 := normals[k]
	var t0 := top[k - 1]
	var t1 := top[k]
	var d0 := t0 - RoadElevation.DECK_M
	var d1 := t1 - RoadElevation.DECK_M
	var side := Vector3(n0.x + n1.x, 0.0, n0.y + n1.y).normalized()
	# Slab: top (under the ribbon), underside, the two outer faces.
	_quad(
		vs,
		ns,
		[
			_v(p0 - n0 * deck_w, t0, mpu),
			_v(p0 + n0 * deck_w, t0, mpu),
			_v(p1 + n1 * deck_w, t1, mpu),
			_v(p1 - n1 * deck_w, t1, mpu)
		],
		Vector3.UP
	)
	_quad(
		vs,
		ns,
		[
			_v(p0 - n0 * deck_w, d0, mpu),
			_v(p1 - n1 * deck_w, d1, mpu),
			_v(p1 + n1 * deck_w, d1, mpu),
			_v(p0 + n0 * deck_w, d0, mpu)
		],
		Vector3.DOWN
	)
	for sign: float in [-1.0, 1.0]:
		var outer0 := p0 + n0 * deck_w * sign
		var outer1 := p1 + n1 * deck_w * sign
		var inner0 := p0 + n0 * (deck_w - PARAPET_WIDTH_M) * sign
		var inner1 := p1 + n1 * (deck_w - PARAPET_WIDTH_M) * sign
		var up0 := t0 + PARAPET_HEIGHT_M
		var up1 := t1 + PARAPET_HEIGHT_M
		# Outer face from the underside to the parapet top, the parapet top and inner face.
		_quad(
			vs,
			ns,
			[_v(outer0, d0, mpu), _v(outer1, d1, mpu), _v(outer1, up1, mpu), _v(outer0, up0, mpu)],
			side * sign
		)
		_quad(
			vs,
			ns,
			[
				_v(outer0, up0, mpu),
				_v(outer1, up1, mpu),
				_v(inner1, up1, mpu),
				_v(inner0, up0, mpu)
			],
			Vector3.UP
		)
		_quad(
			vs,
			ns,
			[_v(inner0, t0, mpu), _v(inner0, up0, mpu), _v(inner1, up1, mpu), _v(inner1, t1, mpu)],
			-side * sign
		)


## An abutment wall at each end of a deck stretch whose deck stands off the ground: from the
## deck's underside down below the ground, ABUTMENT_M thick away from the span.
static func _abutments(
	concrete: Array,
	prof: RoadElevation.Profile,
	normals: PackedVector2Array,
	top: PackedFloat32Array,
	rect: Rect2,
	deck_w: float,
	mpu: float
) -> void:
	var n := prof.points.size()
	for k in n:
		if prof.deck[k] == 0 or not prof.raised(k) or not rect.has_point(prof.points[k]):
			continue
		var starts := k == 0 or prof.deck[k - 1] == 0
		var ends := k == n - 1 or prof.deck[k + 1] == 0
		if not (starts or ends) or (starts and ends):
			continue
		var p := prof.points[k]
		var span_dir := (prof.points[mini(k + 1, n - 1)] - prof.points[maxi(k - 1, 0)]).normalized()
		var away := -span_dir if starts else span_dir
		var nrm := normals[k]
		# The deck's end face (underside to the road) and the parapets' end faces.
		var vs: PackedVector3Array = concrete[0]
		var ns: PackedVector3Array = concrete[1]
		var facing := Vector3(away.x, 0.0, away.y)
		var under := top[k] - RoadElevation.DECK_M
		var over := top[k] + PARAPET_HEIGHT_M
		_quad(
			vs,
			ns,
			[
				_v(p - nrm * deck_w, under, mpu),
				_v(p + nrm * deck_w, under, mpu),
				_v(p + nrm * deck_w, top[k], mpu),
				_v(p - nrm * deck_w, top[k], mpu)
			],
			facing
		)
		for sign: float in [-1.0, 1.0]:
			var outer := p + nrm * deck_w * sign
			var inner := p + nrm * (deck_w - PARAPET_WIDTH_M) * sign
			_quad(
				vs,
				ns,
				[
					_v(inner, top[k], mpu),
					_v(outer, top[k], mpu),
					_v(outer, over, mpu),
					_v(inner, over, mpu)
				],
				facing
			)
		var hi := top[k] - RoadElevation.DECK_M
		var lo := prof.ground[k] - ABUTMENT_FOOT_M
		if hi <= lo:
			continue
		_box_y(
			concrete,
			p + away * (ABUTMENT_M * 0.5),
			away,
			nrm,
			ABUTMENT_M,
			deck_w * 2.0,
			lo,
			hi,
			mpu
		)


## The piers of each deck stretch whose point lies in `rect`: n spans of at most PIER_SPAN_M
## between the stretch ends, a pair of columns at each inner division, none within a lower
## road's verge (PIER_ROAD_CLEAR_M). Returns the pairs drawn.
static func _piers(
	concrete: Array,
	elevation: RoadElevation,
	prof: RoadElevation.Profile,
	rect: Rect2,
	ground: Callable,
	half: PackedFloat32Array,
	verge: PackedFloat32Array,
	mpu: float
) -> int:
	var spots := pier_spots(elevation, prof, half, verge)
	var offset := maxf(half[prof.run] * 0.6, 1.2)
	var drawn := 0
	for spot: Array in spots:
		var at: Vector2 = spot[0]
		if not rect.has_point(at):
			continue
		var dir: Vector2 = spot[1]
		var deck_top: float = spot[2]
		var nrm := Vector2(-dir.y, dir.x)
		var feet := PackedVector2Array([at - nrm * offset, at + nrm * offset])
		# Each column's foot: its lowest corner's ground (a slope never shows a floating corner).
		var corners := PackedVector2Array()
		var half_side := PIER_SIDE_M * 0.5
		for foot in feet:
			for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				corners.append(foot + (dir * c.x + nrm * c.y) * half_side)
		var grounds: PackedFloat32Array = ground.call(corners)
		var hi := deck_top - RoadElevation.DECK_M
		var made := false
		for i in 2:
			var low := minf(
				minf(grounds[4 * i], grounds[4 * i + 1]),
				minf(grounds[4 * i + 2], grounds[4 * i + 3])
			)
			var lo := low - PIER_FOOT_M
			if hi - low < PIER_MIN_M:
				continue
			_box_y(concrete, feet[i], dir, nrm, PIER_SIDE_M, PIER_SIDE_M, lo, hi, mpu)
			made = true
		if made:
			drawn += 1
	return drawn


## The pier positions of a raised profile: [point (m), unit direction along the road, deck top
## (m)] per pier pair, in course order (tests read them).
static func pier_spots(
	elevation: RoadElevation,
	prof: RoadElevation.Profile,
	half: PackedFloat32Array,
	verge: PackedFloat32Array
) -> Array:
	var spots := []
	var n := prof.points.size()
	var crossings := elevation.crossings_of(prof.run)
	var k := 0
	while k < n:
		if prof.deck[k] == 0:
			k += 1
			continue
		var first := k
		while k + 1 < n and prof.deck[k + 1] == 1:
			k += 1
		var last := k
		k += 1
		var s0 := prof.along[first]
		var length := prof.along[last] - s0
		var spans := ceili(length / PIER_SPAN_M)
		for i in range(1, spans):
			var s := s0 + length * i / spans
			var clear := true
			for c: Dictionary in crossings:
				var lower: int = c["lower"]
				var below := (
					RAIL_HALF_M if lower == RoadElevation.RAIL else half[lower] + verge[lower]
				)
				var reach := below + PIER_ROAD_CLEAR_M + PIER_SIDE_M
				if absf(s - float(c["upper_along"])) * maxf(float(c["sin"]), 0.3) < reach:
					clear = false
			if not clear:
				continue
			var j := clampi(prof.along.bsearch(s), 1, n - 1)
			var t := inverse_lerp(prof.along[j - 1], prof.along[j], s)
			var at := prof.points[j - 1].lerp(prof.points[j], t)
			var dir := (prof.points[j] - prof.points[j - 1]).normalized()
			spots.append([at, dir, prof.height_at(s)])
	return spots


## A vertical box centred on `at` (metres): `length` along `dir`, `width` along `nrm`, from `lo`
## to `hi` (metres): four sides (no top or bottom: hidden under the deck and in the ground).
static func _box_y(
	concrete: Array,
	at: Vector2,
	dir: Vector2,
	nrm: Vector2,
	length: float,
	width: float,
	lo: float,
	hi: float,
	mpu: float
) -> void:
	var vs: PackedVector3Array = concrete[0]
	var ns: PackedVector3Array = concrete[1]
	var a := dir * length * 0.5
	var b := nrm * width * 0.5
	var corners: Array[Vector2] = [at - a - b, at + a - b, at + a + b, at - a + b]
	for i in 4:
		var c0 := corners[i]
		var c1 := corners[(i + 1) % 4]
		var mid := (c0 + c1) * 0.5 - at
		_quad(
			vs,
			ns,
			[_v(c0, lo, mpu), _v(c1, lo, mpu), _v(c1, hi, mpu), _v(c0, hi, mpu)],
			Vector3(mid.x, 0.0, mid.y).normalized()
		)


static func _box(points: PackedVector2Array) -> Rect2:
	var lo := Vector2.INF
	var hi := -Vector2.INF
	for p in points:
		lo = lo.min(p)
		hi = hi.max(p)
	return Rect2(lo, hi - lo)


## The quad with corners `c` (in order around it) as two triangles facing `outward` (flat
## normal, wound clockwise seen from outside like Godot's front faces; as Bridges._quad).
static func _quad(
	vertices: PackedVector3Array, normals: PackedVector3Array, c: Array, outward: Vector3
) -> void:
	var normal: Vector3 = (c[1] - c[0]).cross(c[3] - c[0]).normalized()
	if normal == Vector3.ZERO:
		normal = outward
	if normal.dot(outward) < 0.0:
		normal = -normal
	for tri: Array in [[c[0], c[1], c[2]], [c[0], c[2], c[3]]]:
		if (tri[1] - tri[0]).cross(tri[2] - tri[0]).dot(normal) > 0.0:
			tri = [tri[0], tri[2], tri[1]]
		for v: Vector3 in tri:
			vertices.append(v)
			normals.append(normal)


## `_quad` with a UV per corner, appended to [vertices, normals, uvs].
static func _slope_quad(bank: Array, corners: Array, outward: Vector3, corner_uvs: Array) -> void:
	var vertices: PackedVector3Array = bank[0]
	var uvs: PackedVector2Array = bank[2]
	var start := vertices.size()
	_quad(vertices, bank[1], corners, outward)
	for k in range(start, vertices.size()):
		uvs.append(corner_uvs[corners.find(vertices[k])])


## `_quad` with planar UVs (world metres / GRASS_TILE_M).
static func _quad_uv(
	vertices: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	c: Array,
	outward: Vector3,
	mpu: float
) -> void:
	var start := vertices.size()
	_quad(vertices, normals, c, outward)
	for k in range(start, vertices.size()):
		var v := vertices[k]
		uvs.append(Vector2(v.x, v.z) * (mpu / GRASS_TILE_M))
