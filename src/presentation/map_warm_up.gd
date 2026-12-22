class_name MapWarmUp
extends RefCounted
## Camera poses under the loading screen (TASK-240b): the start camera visits a few distances and
## headings around its target for a couple of drawn frames each, so the map layers' pipelines that
## only a closer or a farther look draws (the water at the overview distance, the near LOD of the
## map trees, ...) compile behind the opaque loading screen instead of as a hitch at the player's
## first look at a forest, lake or shore. The layers that follow the camera (shrubs, reeds, full
## trees) are warmed by their own warm-up nodes (RealScaleVegetation.end_warm_up).
##
## Nothing is left changed: the map view does not process while the poses are drawn (no chunk is
## built or freed, the camera-centred layers keep their window), and end() puts the camera back
## exactly where it was. Only the current quality level's layers exist, so only they are warmed.
## Usage: if warm.begin(rig, map_view): while warm.step(): await <a drawn frame>; then warm.end().
## Outside the tree or without a RenderingDevice (headless) begin() does nothing and returns false.

## Camera distances of the poses (world units, clamped by the rig like a zoom): the overview, the
## village / town views, the forest-and-lake view, and as close as the player can go.
const DISTANCES: Array[float] = [CameraRig.DEFAULT_DISTANCE, 1.2, 0.6, 0.0]
## Headings of the closer poses, added to the start yaw (the far pose looks the start way).
const TURNS: Array[float] = [0.0, PI]
## Drawn frames per pose: a pipeline compiles on the frame its first draw is recorded.
const FRAMES_PER_POSE := 2

## Frames drawn from the poses so far.
var frames_drawn := 0

var _rig: CameraRig
var _map_view: Node
var _process_mode := Node.PROCESS_MODE_INHERIT
var _target := Vector2.ZERO
var _yaw := 0.0
var _distance := 0.0
var _poses: Array[Vector2] = []
var _index := -1
var _frames := 0


## The poses around a start heading `yaw`: Vector2(yaw, distance), the far pose first.
static func poses(yaw: float) -> Array[Vector2]:
	var result: Array[Vector2] = [Vector2(yaw, DISTANCES[0])]
	for k in range(1, DISTANCES.size()):
		for turn in TURNS:
			result.append(Vector2(yaw + turn, DISTANCES[k]))
	return result


## A text of the chunk state of `managers` (each layer's built chunks, the target, the jobs left):
## equal before and after the poses when nothing changed.
static func chunk_state(managers: Array[ChunkManager]) -> String:
	var lines := PackedStringArray()
	for manager in managers:
		if manager == null:
			continue
		lines.append("target %s remaining %d" % [manager.target(), manager.remaining()])
		for layer in manager.layers():
			var live := manager.live_chunks(layer.id)
			live.sort()
			lines.append("%s %s" % [layer.id, live])
	return "\n".join(lines)


## Starts the poses: freezes `map_view` and moves `rig` to the first pose. False (nothing done)
## when either is outside the tree or there is no RenderingDevice (headless runs, no GPU).
func begin(rig: CameraRig, map_view: Node) -> bool:
	if rig == null or map_view == null or not rig.is_inside_tree() or not map_view.is_inside_tree():
		return false
	if RenderingServer.get_rendering_device() == null:
		return false
	_rig = rig
	_map_view = map_view
	_target = rig.target()
	_yaw = rig.yaw()
	_distance = rig.distance()
	_process_mode = map_view.process_mode
	map_view.process_mode = Node.PROCESS_MODE_DISABLED
	_poses = poses(_yaw)
	_index = 0
	_frames = 0
	_apply()
	return true


## After a drawn frame: counts it and moves on to the next pose; false once every pose is drawn
## (or when begin() did nothing).
func step() -> bool:
	if _index < 0 or _index >= _poses.size():
		return false
	_frames += 1
	frames_drawn += 1
	if _frames >= FRAMES_PER_POSE:
		_frames = 0
		_index += 1
		if _index >= _poses.size():
			return false
		_apply()
	return true


## Puts the camera back where begin() found it and lets the map view process again.
func end() -> void:
	if _rig == null:
		return
	if is_instance_valid(_rig):
		_rig.set_view(_target, _yaw, _distance)
	if is_instance_valid(_map_view):
		_map_view.process_mode = _process_mode
	_rig = null
	_map_view = null
	_index = -1


## Whether begin() started the poses and end() has not run yet.
func is_running() -> bool:
	return _rig != null


func _apply() -> void:
	var pose := _poses[_index]
	_rig.set_view(_target, pose.x, pose.y)
