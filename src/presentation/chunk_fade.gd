class_name ChunkFade
extends RefCounted
## The fade-in of chunks built after the first frame (TASK-275n): fine and near terrain chunks
## and – through their tile mask – the buildings. A fading node's `chunk_fade` instance uniform
## rises from 0 to 1 over SECONDS; the shaders (assets/shaders/chunk_fade.gdshaderinc, the text of
## SHADER_FUNCTIONS; a test compares them) morph a terrain chunk from the coarser surface it
## replaces to its own (TerrainChunks.morph_uv) and let a building no coarser LOD drew rise from its
## base. All in the vertex shader: a dithered `discard` in the opaque terrain and building shaders
## cost every view of the frame suite 0.5-1.1 ms of GPU, and an alpha-blended fade
## (GeometryInstance3D.transparency) draws without the depth prepass in a pipeline of its own.
## Chunks built behind the loading screen or by finish_chunks never fade.

## Seconds from fade 0 to 1 (as the road chunks, TASK-275b).
const SECONDS := 0.6
## The instance uniform of the terrain shader.
const PARAM := &"chunk_fade"
## Fade value of a node drawn as it is (the uniform's default).
const DONE := 1.0
## Steps per axis of a normal packed into one float (pack_normal).
const NORMAL_STEPS := 2047.0

## The shader functions (assets/shaders/chunk_fade.gdshaderinc holds this very text).
const SHADER_FUNCTIONS := """float chunk_fade_ease(float f) {
	float t = clamp(f, 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

vec3 chunk_fade_normal(float packed) {
	float qx = floor(packed / 2048.0);
	float qz = packed - qx * 2048.0;
	vec2 xz = vec2(qx, qz) / 2047.0 * 2.0 - 1.0;
	return vec3(xz.x, sqrt(max(1.0 - dot(xz, xz), 0.0)), xz.y);
}"""

## GeometryInstance3D -> {"fade": float, "done": Callable}.
var _fading: Dictionary = {}


## GDScript twin of chunk_fade_ease.
static func eased(f: float) -> float:
	var t := clampf(f, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## An upward unit normal packed into one float (x and z in NORMAL_STEPS + 1 steps each, exact in a
## 32-bit float); chunk_fade_normal unpacks it.
static func pack_normal(normal: Vector3) -> float:
	var qx := roundf((clampf(normal.x, -1.0, 1.0) * 0.5 + 0.5) * NORMAL_STEPS)
	var qz := roundf((clampf(normal.z, -1.0, 1.0) * 0.5 + 0.5) * NORMAL_STEPS)
	return qx * 2048.0 + qz


## GDScript twin of chunk_fade_normal.
static func unpack_normal(packed: float) -> Vector3:
	var qx := floorf(packed / 2048.0)
	var qz := packed - qx * 2048.0
	var x := qx / NORMAL_STEPS * 2.0 - 1.0
	var z := qz / NORMAL_STEPS * 2.0 - 1.0
	return Vector3(x, sqrt(maxf(1.0 - x * x - z * z, 0.0)), z)


## Starts `node` at fade 0; `on_done` runs when the fade ends or is cancelled.
func start(node: GeometryInstance3D, on_done := Callable()) -> void:
	cancel(node)
	_fading[node] = {"fade": 0.0, "done": on_done}
	node.set_instance_shader_parameter(PARAM, 0.0)


## Whether `node` is fading in.
func is_fading(node: GeometryInstance3D) -> bool:
	return _fading.has(node)


## The fade 0..1 of `node` (1: done, also for a node that never faded).
func fade_of(node: GeometryInstance3D) -> float:
	return float((_fading.get(node, {}) as Dictionary).get("fade", DONE))


## The nodes fading in now.
func count() -> int:
	return _fading.size()


## Ends `node`'s fade at once and runs its `on_done` (the node is freed, or the fade cut short).
func cancel(node: GeometryInstance3D) -> void:
	if not _fading.has(node):
		return
	node.set_instance_shader_parameter(PARAM, DONE)
	_end(node)


## Moves every fade on by `delta` seconds (once a frame, main thread).
func advance(delta: float) -> void:
	if _fading.is_empty():
		return
	for key: Variant in _fading.keys():
		if not is_instance_valid(key):
			_end(key)
			continue
		var node: GeometryInstance3D = key
		var entry: Dictionary = _fading[node]
		var fade := minf(float(entry["fade"]) + delta / SECONDS, 1.0)
		if fade >= 1.0:
			cancel(node)
			continue
		entry["fade"] = fade
		node.set_instance_shader_parameter(PARAM, fade)


## Drops the fade of `key` (a node, possibly freed) and runs its `on_done`.
func _end(key: Variant) -> void:
	var entry: Dictionary = _fading[key]
	_fading.erase(key)
	var done: Callable = entry["done"]
	if done.is_valid():
		done.call()
