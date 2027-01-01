class_name UnitGround
extends RefCounted
## The ground units stand on with the battle look (TASK-317f): the drawn ground (MapView.
## drawn_ground_height) sunk into its craters, never below the water (as the rules' surface that
## LOW uses), and on a river bridge its deck. World units, main thread.

## Side of the squares the bridges are remembered in.
const CELL := 0.25

var _drawn: Callable
var _depth: Callable
var _water: WaterTerrain
var _bridges: BridgeSiteLookup
var _drape: Callable
## Vector2i square -> the Bridges.profile of the decks that may reach it.
var _decks := {}


## `drawn` and `depth`: Callable(x, z) -> height of the ground, depth of the crater there; `water`:
## null without real water; `drape` as Bridges.profile.
func _init(
	drawn: Callable,
	depth: Callable,
	water: WaterTerrain = null,
	bridges: BridgeSiteLookup = null,
	drape := Callable()
) -> void:
	_drawn = drawn
	_depth = depth
	_water = water
	_bridges = bridges
	_drape = drape


func height(x: float, z: float) -> float:
	var ground := maxf(
		float(_drawn.call(x, z)) - float(_depth.call(x, z)), TerrainSurface.WATER_SURFACE
	)
	var level := _water.water_level_at(x, z) if _water != null else NAN
	if not is_nan(level):
		ground = maxf(ground, level)
	for deck: Dictionary in _decks_at(x, z):
		ground = maxf(ground, deck_height(deck, Vector2(x, z)))
	return ground


## Height of the top of `deck` (Bridges.profile) at `p`, -INF beside it.
static func deck_height(deck: Dictionary, p: Vector2) -> float:
	var mid: Vector3 = deck["mid"]
	var from := p - Vector2(mid.x, mid.z)
	var half: float = deck["half_span"]
	var at := from.dot(deck["along"])
	if absf(at) > half or absf(from.dot(deck["side"])) > float(deck["half_width"]):
		return -INF
	var end: Vector3 = deck["a"] if at < 0.0 else deck["b"]
	return lerpf(mid.y, end.y, absf(at) / half)


func _decks_at(x: float, z: float) -> Array:
	if _bridges == null:
		return []
	var cell := Vector2i((Vector2(x, z) / CELL).floor())
	if not _decks.has(cell):
		var found := []
		for site in _bridges.sites_near(Rect2(Vector2(cell) * CELL, Vector2.ONE * CELL)):
			found.append(Bridges.profile(site, _drape))
		_decks[cell] = found
	return _decks[cell]
