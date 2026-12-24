class_name TownLookSettings
extends Resource
## How the ground of the towns and villages is drawn (TASK-274e, ADR 0048): one row per
## TownGroundRules.Ground class (entry 0 is unused: no town ground keeps the terrain's own look).
## data/map/town_look.tres. Look data, read by the presentation layer (TownGroundMap).

const PATH := "res://data/map/town_look.tres"
## Classes 1 .. HARD_LAST (setts, slabs, asphalt, gravel) are hard ground: no plant grows there.
const HARD_LAST := TownGroundRules.Ground.GRAVEL
const TRODDEN := TownGroundRules.Ground.TRODDEN

static var _shipped: TownLookSettings

## Ground texture folder of a class (TerrainTextures.FOLDERS) and the real size of one repeat.
@export var layers: PackedStringArray
@export var repeat_m: PackedFloat32Array
## The mean colour (sRGB) the class shows: the texture is tinted to it.
@export var colours: PackedColorArray
## The second texture of a class ("" = none), its repeat and mean colour; it covers about
## `mix_share` of the ground, in patches of about `mix_cell_m` metres.
@export var mix_layers: PackedStringArray
@export var mix_repeat_m: PackedFloat32Array
@export var mix_colours: PackedColorArray
@export var mix_share: PackedFloat32Array
@export var mix_cell_m: PackedFloat32Array
## Brightness swing (+-) of the large soft patches on a class.
@export var mottle: PackedFloat32Array
## How much of the terrain's procedural detail (bumps, dry patches) a class shows.
@export var detail: PackedFloat32Array
## How much of the far grass tone a class takes (0 = paved, 1 = grass).
@export var grass: PackedFloat32Array
## Width in metres of the soft border between two classes, and between two soft (green) classes.
@export var edge_m := 1.0
@export var soft_edge_m := 4.0
## Trodden ground is a line one cell wide: its border to a green class, and how much more than its
## share it counts, so that the line stays whole where the cells step sideways.
@export var trodden_edge_m := 1.6
@export var trodden_weight := 1.08
## The borders wander by at most this far, over waves of about `warp_wave_m` metres.
@export var warp_m := 1.1
@export var warp_wave_m := 6.0


static func shipped() -> TownLookSettings:
	if _shipped == null:
		_shipped = load(PATH) as TownLookSettings
	return _shipped


## Whether nothing grows on ground `ground`.
static func is_hard(ground: int) -> bool:
	return ground >= TownGroundRules.Ground.SETTS and ground <= HARD_LAST


## The width of the border between the classes `a` and `b`, metres.
func border_m(a: int, b: int) -> float:
	if a > HARD_LAST and b > HARD_LAST and TRODDEN in [a, b]:
		return trodden_edge_m
	return soft_edge_m if a > HARD_LAST and b > HARD_LAST else edge_m


## "" when every class of TownGroundRules.Ground has its row, else what is wrong.
func problem() -> String:
	var count := TownGroundRules.Ground.size()
	for column: StringName in [
		&"layers",
		&"repeat_m",
		&"colours",
		&"mix_layers",
		&"mix_repeat_m",
		&"mix_colours",
		&"mix_share",
		&"mix_cell_m",
		&"mottle",
		&"detail",
		&"grass"
	]:
		if len(get(column)) != count:
			return "%s: %d rows for %d classes" % [column, len(get(column)), count]
	for i in range(1, count):
		if layers[i] == "" or repeat_m[i] <= 0.0:
			return "class %d has no texture or repeat" % i
		if mix_layers[i] != "" and (mix_repeat_m[i] <= 0.0 or mix_cell_m[i] <= 0.0):
			return "class %d: its second texture has no size" % i
	# The centre of a 4 m cell always shows its own class, and a point whose four nearest cells are
	# free of town ground never does (the shader leaves early there).
	var half := TownData.CELL_M * 0.5
	if warp_m + edge_m * 0.5 > half:
		return "the borders wander into the cell centres"
	var reach := warp_m * sqrt(0.5) / TownData.CELL_M
	if 1.0 - (1.0 - reach) * (1.0 - reach) > 0.5 - edge_m / (2.0 * TownData.CELL_M):
		return "the borders wander past the early exit of the shader"
	return ""
