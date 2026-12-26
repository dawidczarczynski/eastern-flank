class_name SceneTreeMeshes
extends RefCounted
## The trees of the ULTRA level (TASK-317c): fuller, ragged crowns that start low, built branch by
## branch from cards of photographed leafy branches (assets/third_party/textures/leaf_cards). Same
## layout, vertex colours and model size as TreeMeshes, which calls `build` while its `rich` is on.
##
## A tree is a trunk with branches at the golden angle. How far a branch reaches comes from the
## outline of its species at that height, times its own random length, so the silhouette has
## bays and arms instead of a ball. Its cards lie along it, stem towards the trunk; their normals
## bulge round the branch as well as round the crown, so the light models single masses of leaves.
## Pure and deterministic from (species, variant).

## Trunks are as thick as real ones of that height (24 m pine: 0.7 m at the foot).
## Per species: h total height, trunk [radius, top radius, lean], base = lowest branch (share of
## the height), n branches, reach = widest half width, outline = reach over the crown's height
## (0 .. 1, five knots), rise = elevation of the lowest and highest branches (radians), cards = leaf
## cards, size = their width (min, max), droop = how much the outer cards hang, wild = spread of the
## branch lengths, flat = how much the cards lie flat.
const SHAPES := {
	&"oak":
	{
		"h": 0.3,
		"trunk": [0.0058, 0.0018, 0.012],
		"base": 0.2,
		"n": 26,
		"reach": 0.112,
		"outline": [0.62, 0.95, 1.0, 0.8, 0.3],
		"rise": [0.05, 1.1],
		"cards": 250,
		"size": [0.044, 0.062],
		"droop": 0.1,
		"wild": 0.42,
		"flat": 0.35,
	},
	&"birch":
	{
		"h": 0.31,
		"trunk": [0.0036, 0.0011, 0.014],
		"base": 0.22,
		"n": 30,
		"reach": 0.07,
		"outline": [0.55, 0.95, 0.95, 0.65, 0.2],
		"rise": [0.55, 1.15],
		"cards": 210,
		"size": [0.036, 0.052],
		"droop": 0.75,
		"wild": 0.45,
		"flat": 0.0,
	},
	&"alder":
	{
		"h": 0.3,
		"trunk": [0.0042, 0.0013, 0.008],
		"base": 0.16,
		"n": 30,
		"reach": 0.082,
		"outline": [0.7, 1.0, 0.86, 0.58, 0.18],
		"rise": [0.15, 0.95],
		"cards": 230,
		"size": [0.04, 0.056],
		"droop": 0.25,
		"wild": 0.38,
		"flat": 0.2,
	},
	&"pine":
	{
		"h": 0.31,
		"trunk": [0.0045, 0.0018, 0.012],
		"base": 0.4,
		"n": 26,
		"reach": 0.085,
		"outline": [0.55, 0.85, 1.0, 0.88, 0.5],
		"rise": [-0.05, 0.75],
		"cards": 210,
		"size": [0.042, 0.058],
		"droop": 0.0,
		"wild": 0.5,
		"flat": 0.7,
	},
	&"spruce":
	{
		"h": 0.32,
		"trunk": [0.0046, 0.0008, 0.003],
		"base": 0.05,
		"n": 58,
		"reach": 0.07,
		"outline": [1.0, 0.82, 0.58, 0.33, 0.05],
		"rise": [-0.38, 0.2],
		"cards": 230,
		"size": [0.036, 0.054],
		"droop": 0.45,
		"wild": 0.3,
		"flat": 0.8,
	},
	&"shrub":
	{
		"h": 0.1,
		"trunk": [0.003, 0.001, 0.01],
		"base": 0.04,
		"n": 16,
		"reach": 0.062,
		"outline": [0.8, 1.0, 0.95, 0.75, 0.4],
		"rise": [0.3, 1.2],
		"cards": 62,
		"size": [0.03, 0.044],
		"droop": 0.05,
		"wild": 0.45,
		"flat": 0.2,
	},
	&"undergrowth":
	{
		"h": 0.05,
		"trunk": [0.002, 0.001, 0.004],
		"base": 0.05,
		"n": 9,
		"reach": 0.055,
		"outline": [1.0, 1.0, 0.8, 0.6, 0.4],
		"rise": [0.2, 0.9],
		"cards": 22,
		"size": [0.028, 0.04],
		"droop": 0.2,
		"wild": 0.4,
		"flat": 0.4,
	},
}
## Variant 2 of the oak rows is the small-leaved lime of the parks, of the alder rows an aspen.
const VARIANT_SHAPES := {
	&"oak2":
	{
		"base": 0.13,
		"reach": 0.09,
		"outline": [0.8, 1.0, 0.95, 0.68, 0.22],
		"rise": [0.0, 1.2],
		"n": 32,
		"droop": 0.35,
		"wild": 0.28,
	},
	&"alder2":
	{
		"base": 0.3,
		"reach": 0.066,
		"outline": [0.5, 0.85, 1.0, 0.85, 0.35],
		"rise": [0.35, 1.2],
		"wild": 0.42,
	},
}
## Every how many branches one keeps its wood on the middle-distance mesh.
const LITE_WOOD_STRIDE := 3
const GOLDEN := 2.39996323
## Litter under a crown: flat cards up to LITTER_REACH x the crown's radius from the trunk, this
## high over one another (model units; the shader lifts them out of the ground, `litter_lift`),
## marked by their vertex colour's blue (1 = leaves of the crown; foliage_body.gdshaderinc paints
## them as dead leaves and leaves them out of the impostors).
const LITTER_CARDS := 60
const LITTER_REACH := 1.2
const LITTER_SIZE := Vector2(0.003, 0.008)
const LITTER_HEIGHT := Vector2(0.0, 0.0012)
const LITTER_MARK := 0.75
const LITTER_FREE: Array[StringName] = [&"shrub", &"undergrowth"]


## Fills `bark` and `leaves` and returns the values TreeMeshes.shape documents.
static func build(
	species: StringName,
	variant: int,
	rng: RandomNumberGenerator,
	bark: TreeMeshes.Surface,
	leaves: TreeMeshes.Surface,
	lite: bool
) -> Dictionary:
	var p: Dictionary = SHAPES[species].duplicate()
	p.merge(VARIANT_SHAPES.get(StringName("%s%d" % [species, variant]), {}), true)
	var trunk: Array = p["trunk"]
	var height: float = float(p["h"]) * (0.96 + 0.08 * rng.randf())
	var conifer := TreeSpecies.is_conifer(species)
	var top := height * (0.95 if species == &"spruce" else 0.8)
	var way := rng.randf() * TAU
	var lean := Vector3(cos(way), 0.0, sin(way)) * float(trunk[2]) * (0.4 + 0.6 * rng.randf())
	var sides := TreeMeshes.LITE_TRUNK_SIDES if lite else TreeMeshes.TRUNK_SIDES
	TreeMeshes.add_trunk(bark, top, trunk[0], trunk[1], lean, sides, 2 if lite else 4, true)
	var base: float = p["base"]
	var reach: float = p["reach"]
	var count: int = p["n"]
	var branches: Array[Dictionary] = []
	var total := 0.0
	var spin := rng.randf() * TAU
	var low := height * base
	for i in count:
		var t := (i + rng.randf() * 0.8) / count
		var y := lerpf(low, top * 0.97, t)
		var length := reach * outline(p["outline"], t) * lerpf(1.0 - p["wild"], 1.0, rng.randf())
		var rise := lerpf(p["rise"][0], p["rise"][1], t) + rng.randf_range(-0.15, 0.15)
		var heading := spin + GOLDEN * i + rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(heading) * cos(rise), sin(rise), sin(heading) * cos(rise))
		var from := TreeMeshes.lean_at(lean, y, top) + Vector3(0, y, 0)
		branches.append({"from": from, "out": out, "length": length, "t": t})
		total += length + 0.012
		if (not lite or i % LITE_WOOD_STRIDE == 0) and not (conifer and lite):
			var thick := float(trunk[0]) * lerpf(0.42, 0.16, t)
			TreeMeshes.add_branch(bark, from, from + out * length * 0.85, thick, 0.5)
	var centre := Vector3(0, lerpf(low, height, 0.42), 0) + lean * 0.4
	var half := (height - low) * 0.55
	var shade := func(v: Vector3) -> float:
		var d := v - centre
		var deep := Vector2(Vector2(d.x, d.z).length() / reach, d.y / half).length()
		var up := clampf((v.y - low) / (height - low), 0.0, 1.0)
		return clampf(
			lerpf(0.42, 1.0, smoothstep(0.2, 0.95, deep)) * lerpf(0.68, 1.0, up), 0.0, 1.0
		)
	var cards: int = p["cards"]
	var owed := 0.0
	for branch in branches:
		owed += cards * (float(branch["length"]) + 0.012) / total
		var here := int(owed)
		owed -= here
		_leaf_branch(leaves, rng, p, branch, here, centre, shade)
	_leader(leaves, rng, p, lean, height, top, centre, shade)
	var bounds := TreeMeshes.bounds_of(leaves.vertices)
	if not lite and species not in LITTER_FREE:
		_litter(leaves, rng, reach)
	return {
		"crown_center": centre,
		"trunk_top": TreeMeshes.lean_at(lean, top, top) + Vector3(0, top, 0),
		"trunk_radius": float(trunk[0]),
		"skirt_radius": reach,
		"crown_min": bounds[0],
		"crown_max": bounds[1],
	}


## The dead leaves on the ground round the trunk.
static func _litter(leaves: TreeMeshes.Surface, rng: RandomNumberGenerator, reach: float) -> void:
	for k in LITTER_CARDS:
		var a := GOLDEN * k + rng.randf()
		var size := lerpf(LITTER_SIZE.x, LITTER_SIZE.y, rng.randf())
		var far := (reach * LITTER_REACH - size * 0.7) * sqrt((k + 0.6) / LITTER_CARDS)
		var y := lerpf(LITTER_HEIGHT.x, LITTER_HEIGHT.y, rng.randf())
		var at := Vector3(cos(a) * far, y, sin(a) * far)
		var turn := rng.randf() * TAU
		var first := leaves.vertices.size()
		var up := Vector3(cos(turn), 0.0, sin(turn))
		var bare := func(_v: Vector3) -> float: return 1.0
		TreeMeshes.add_card(leaves, at, Vector3.UP, up, size, Vector3.ZERO, 1.0, bare, 0.0)
		for n in range(first, leaves.vertices.size()):
			leaves.normals[n] = Vector3.UP
			leaves.colors[n].b = LITTER_MARK


## The half width at share `t` of the crown's height, by the knots of an outline.
static func outline(knots: Array, t: float) -> float:
	var at := clampf(t, 0.0, 1.0) * (knots.size() - 1)
	var k := mini(int(at), knots.size() - 2)
	return lerpf(knots[k], knots[k + 1], at - k)


## `count` cards along the outer part of a branch.
static func _leaf_branch(
	leaves: TreeMeshes.Surface,
	rng: RandomNumberGenerator,
	p: Dictionary,
	branch: Dictionary,
	count: int,
	centre: Vector3,
	shade: Callable
) -> void:
	var out: Vector3 = branch["out"]
	var length: float = branch["length"]
	var side := out.cross(Vector3.UP).normalized()
	var over := side.cross(out).normalized()
	var droop: float = p["droop"]
	var middle: Vector3 = branch["from"] + out * length * 0.6 - Vector3(0, length * 0.25, 0)
	for k in count:
		var u := (k + rng.randf()) / maxf(count, 1.0)
		var along := lerpf(0.3, 0.98, sqrt(u))
		var size := lerpf(p["size"][0], p["size"][1], rng.randf()) * lerpf(1.0, 0.85, along)
		var swing := rng.randf_range(-1.0, 1.0)
		var dir := (out + side * swing * 0.75 + over * rng.randf_range(-0.35, 0.5)).normalized()
		dir = (dir + Vector3.DOWN * droop * along * rng.randf_range(0.4, 1.2)).normalized()
		var spread := length * 0.22
		var at: Vector3 = branch["from"] + out * length * along
		at += side * swing * spread + over * rng.randf_range(-0.6, 0.6) * spread
		var lying := over.lerp(Vector3.UP, 0.5)
		var turned := side * rng.randf_range(-1.0, 1.0) + over * rng.randf_range(-1.0, 1.0)
		var face := turned.normalized().lerp(lying, p["flat"]).normalized()
		if absf(face.dot(dir)) > 0.95:
			face = side
		_card(leaves, at, face, dir, size, centre, middle, shade, rng.randf())


## The tip: a few upright cards over the trunk's end.
static func _leader(
	leaves: TreeMeshes.Surface,
	rng: RandomNumberGenerator,
	p: Dictionary,
	lean: Vector3,
	height: float,
	top: float,
	centre: Vector3,
	shade: Callable
) -> void:
	var size: float = p["size"][0]
	var from := TreeMeshes.lean_at(lean, top, top) + Vector3(0, top, 0)
	var spin := rng.randf() * TAU
	for k in 3:
		var a := spin + k * PI / 3.0
		var face := Vector3(cos(a), 0.0, sin(a))
		var at := Vector3(from.x, height - size * 0.5, from.z)
		_card(leaves, at, face, Vector3.UP, size, centre, centre, shade, rng.randf())


static func _card(
	leaves: TreeMeshes.Surface,
	at: Vector3,
	face: Vector3,
	up: Vector3,
	size: float,
	centre: Vector3,
	middle: Vector3,
	shade: Callable,
	phase: float
) -> void:
	var first := leaves.vertices.size()
	TreeMeshes.add_card(leaves, at, face, up, size, centre, 0.8, shade, phase)
	for k in range(first, leaves.vertices.size()):
		var round_branch := (leaves.vertices[k] - middle).normalized()
		leaves.normals[k] = (leaves.normals[k] * 0.6 + round_branch * 0.55).normalized()
