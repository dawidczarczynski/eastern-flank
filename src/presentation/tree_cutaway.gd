class_name TreeCutaway
extends RefCounted
## Foreground trees out of the way of a unit in a forest (TASK-365): with the camera close, the
## plants between it and the units nearest to the point it looks at are not drawn (trees leave a
## stump; assets/shaders/tree_cutaway.gdshaderinc, twin of gone()). Picks the units, fades them
## in and out and sets the global uniforms, which are registered in project.godot. Look only:
## lines of sight, cover and the trees of the rules do not change.

## Units opened at once (the shader's tree_cutaway_0..3).
const SLOTS := 4
const GLOBALS: Array[StringName] = [
	&"tree_cutaway_0", &"tree_cutaway_1", &"tree_cutaway_2", &"tree_cutaway_3"
]
const SHAPE := &"tree_cutaway_shape"
## The dissolve noise moves by this many pixels a frame, over GRAIN_FRAMES frames.
const GRAIN := &"tree_cutaway_grain"
const GRAIN_STEP := 5.588238
const GRAIN_FRAMES := 64
## Metres: half width of the gap at the camera and at the unit, its reach behind the unit, the soft
## edge (narrow: only a plant right at the edge stands half dissolved).
const SHAPE_M := Vector4(7.0, 15.0, 6.0, 1.0)
## Camera distance (m) up to which the trees are gone, and from which all of them stand.
const FULL_M := 300.0
const NONE_M := 420.0
## How far from the point the camera looks at a unit may stand: a share of the camera distance, at
## least NEAR_M.
const LOOK_SHARE := 0.6
const NEAR_M := 40.0
## An opened unit keeps its place against one that is a little nearer.
const KEEP := 0.8
const FADE_SECONDS := 0.3
## A unit at the edge of a wood has the trees in front of it: these points (m towards the camera)
## count as well.
const EDGE_M: Array[float] = [0.0, 15.0, 30.0]

var _strength: Dictionary[int, float] = {}
var _places: Dictionary[int, Vector3] = {}
var _sent := false


## One frame: `places` are the ground points of the units that may be opened (id -> world point).
func update(
	places: Dictionary[int, Vector3], look_at: Vector2, distance: float, delta: float
) -> void:
	var wanted := chosen(places, look_at, distance, _strength)
	var most := zoom_strength(distance)
	var step := delta / FADE_SECONDS
	for id in wanted:
		if not _strength.has(id) and _strength.size() < SLOTS:
			_strength[id] = 0.0
	for id: int in _strength.keys():
		if places.has(id):
			_places[id] = places[id]
		var goal := most if wanted.has(id) else 0.0
		_strength[id] = move_toward(_strength[id], goal, step)
		if _strength[id] <= 0.0 and goal <= 0.0:
			_strength.erase(id)
			_places.erase(id)
	_send()


## Nobody is opened any more, at once (the battle closes: the globals outlive it).
func clear() -> void:
	_strength.clear()
	_places.clear()
	_send()


## Whether units are still opened or fading.
func is_active() -> bool:
	return not _strength.is_empty()


## How much of a plant at `foot` (world), `height` tall, is gone for a camera at `cam`.
func gone(foot: Vector3, height: float, cam: Vector3) -> float:
	var most := 0.0
	for id in _strength:
		most = maxf(most, _strength[id] * gone_for(_places[id], foot, height, cam))
	return most


## tree_cutaway_one of the shader at strength 1.
static func gone_for(unit: Vector3, foot: Vector3, height: float, cam: Vector3) -> float:
	var size := shape()
	var way := Vector2(unit.x - cam.x, unit.z - cam.z)
	var reach := maxf(way.length(), 1.0e-5)
	var direction := way / reach
	var offset := Vector2(foot.x - cam.x, foot.z - cam.z)
	var along := offset.dot(direction)
	var side := absf(offset.cross(direction))
	var t := clampf(along / reach, 0.0, 1.0)
	var wide := lerpf(size.x, size.y, t)
	var over := foot.y + height - lerpf(cam.y, unit.y, t)
	var end := reach + size.z
	return (
		(1.0 - smoothstep(wide, wide + size.w, side))
		* (1.0 - smoothstep(end, end + size.w, along))
		* smoothstep(-size.w, 0.0, over)
	)


## SHAPE_M in world units.
static func shape() -> Vector4:
	return SHAPE_M / MapScale.metres_per_unit


## 1 with the camera close, 0 from NONE_M on.
static func zoom_strength(distance: float) -> float:
	return 1.0 - smoothstep(FULL_M, NONE_M, distance * MapScale.metres_per_unit)


## The ids of the units to open: the SLOTS nearest to `look_at` within reach; those in `current`
## count as nearer.
static func chosen(
	places: Dictionary[int, Vector3], look_at: Vector2, distance: float, current: Dictionary
) -> Array[int]:
	var found: Array[int] = []
	if zoom_strength(distance) <= 0.0:
		return found
	var most := maxf(distance * LOOK_SHARE, MapScale.to_units(NEAR_M))
	var away: Dictionary[int, float] = {}
	for id in places:
		var d := Vector2(places[id].x, places[id].z).distance_to(look_at)
		if d <= most:
			away[id] = d * (KEEP if current.has(id) else 1.0)
			found.append(id)
	found.sort_custom(
		func(a: int, b: int) -> bool: return away[a] < away[b] or (away[a] == away[b] and a < b)
	)
	return found.slice(0, SLOTS)


## Whether a unit at metre point `p` stands in a forest or right behind its edge as seen from `cam`
## (metres).
static func in_forest(map: TacticalMap, p: Vector2, cam: Vector2) -> bool:
	var toward := (cam - p).normalized()
	for step in EDGE_M:
		var at := p + toward * step
		if map.in_bounds(at) and map.cover_at(at) == LandCover.Kind.FOREST:
			return true
	return false


func _send() -> void:
	if _strength.is_empty() and not _sent:
		return
	_sent = not _strength.is_empty()
	RenderingServer.global_shader_parameter_set(SHAPE, shape())
	if _sent != RenderingServer.frame_pre_draw.is_connected(_move_grain):
		if _sent:
			RenderingServer.frame_pre_draw.connect(_move_grain)
		else:
			RenderingServer.frame_pre_draw.disconnect(_move_grain)
	var ids := _strength.keys()
	for slot in SLOTS:
		var value := Vector4.ZERO
		if slot < ids.size():
			var place := _places[ids[slot]]
			value = Vector4(place.x, place.y, place.z, maxf(_strength[ids[slot]], 1.0e-4))
		RenderingServer.global_shader_parameter_set(GLOBALS[slot], value)


## Every drawn frame while a unit is open, also with the game paused: a noise that stands still
## shows as a dot pattern on the half dissolved trees.
func _move_grain() -> void:
	var grain := GRAIN_STEP * (Engine.get_frames_drawn() % GRAIN_FRAMES)
	RenderingServer.global_shader_parameter_set(GRAIN, grain)
