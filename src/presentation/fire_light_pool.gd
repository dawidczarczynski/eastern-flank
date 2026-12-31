class_name FireLightPool
extends Node3D
## At most `capacity` OmniLight3D for all fire and death-flash glows of a battle (TASK-233,
## ADR 0036 decision 3). Owners (WreckView fire, UnitView death flash) register a *source* – a
## world position, colour, range and the energy they animate – and the pool lends its few lights
## to the sources nearest the camera, young ones first (FxBudget.pick_lights). A light fades in
## and out (no pop); a source without a light simply has none. View-only.
##
## Usage: add to the scene; owners call set_source() whenever their energy or position changes
## and remove_source() when they are done. The pool refreshes itself every frame.

## Seconds a light takes to fade out after its source lost the slot or went away.
const FADE_OUT := 0.5
## Selection runs this often (s); fades advance every step.
const SELECT_INTERVAL := 0.1

var capacity := 8
var max_distance := 25.0
var _sources: Dictionary = {}  # id -> {pos, color, range, energy, born, fade_in}
var _lights: Array[OmniLight3D] = []
var _slot_source: Array[int] = []  # per light: the source id it serves, -1 = free
var _slot_data: Array[Dictionary] = []  # per light: the last known state of that source
var _weight: Array[float] = []  # per light: 0..1 fade share
var _clock := 0.0
var _since_select := 1.0e9
var _picked: Array[int] = []
var _wanted: Array[bool] = []  # per light: its source holds a claim (not fading out)


## A pool of `lights` lights that serve sources within `distance` of the camera.
func setup(lights: int, distance: float) -> void:
	name = "FireLightPool"
	process_mode = Node.PROCESS_MODE_ALWAYS
	capacity = maxi(lights, 0)
	max_distance = distance
	for i in capacity * 2:
		var light := OmniLight3D.new()
		light.name = "Light%d" % i
		light.shadow_enabled = false
		light.visible = false
		light.light_energy = 0.0
		add_child(light)
		_lights.append(light)
		_slot_source.append(-1)
		_slot_data.append({})
		_weight.append(0.0)
		_wanted.append(false)
	set_process(capacity > 0)


## Registers or updates the source `id` (any unique int). `pos` is global, `energy` what the
## owner wants now (before the fade), `fade_in` seconds a freshly lent light takes to come up.
func set_source(
	id: int, pos: Vector3, energy: float, color: Color, omni_range: float, fade_in := 0.5
) -> void:
	var source: Dictionary = _sources.get(id, {})
	if source.is_empty():
		source["born"] = _clock
		_sources[id] = source
		_since_select = 1.0e9  # a new source is considered at the next step
	source["pos"] = pos
	source["energy"] = energy
	source["color"] = color
	source["range"] = omni_range
	source["fade_in"] = fade_in


## The source is over: its light (if any) fades out and is lent on.
func remove_source(id: int) -> void:
	_sources.erase(id)


func has_source(id: int) -> bool:
	return _sources.has(id)


## The light currently lent to source `id` (fading in or lit), or null.
func light_of(id: int) -> OmniLight3D:
	var slot := _slot_source.find(id)
	return _lights[slot] if slot >= 0 and _lights[slot].visible and _wanted[slot] else null


## Lights that serve a source right now (never more than `capacity`; fading-out spares excluded).
func live_count() -> int:
	var count := 0
	for slot in capacity * 2:
		if _lights[slot].visible and _wanted[slot]:
			count += 1
	return count


## Lights on at all, fading-out ones included (at most 2 * capacity).
func lit_count() -> int:
	var count := 0
	for light in _lights:
		if light.visible:
			count += 1
	return count


func _process(delta: float) -> void:
	refresh(delta)


## One step: every SELECT_INTERVAL choose the sources that get a light; every step lend, fade and
## apply. `delta` is the time since the last step (a large value settles all fades at once).
## A light that loses its source's claim is never cut: it fades out in a spare slot (the pool
## owns twice `capacity` lights, at most `capacity` of them serve a wanted source).
func refresh(delta: float) -> void:
	_clock += delta
	_since_select += delta
	if _since_select >= SELECT_INTERVAL:
		_since_select = 0.0
		_select()
	for slot in capacity * 2:
		var id := _slot_source[slot]
		if id < 0:
			continue
		var wanted := _picked.has(id) and _sources.has(id)
		if wanted:
			_slot_data[slot] = _sources[id]
		var seconds: float = _slot_data[slot]["fade_in"] if wanted else FADE_OUT
		_weight[slot] = FxBudget.fade_toward(_weight[slot], 1.0 if wanted else 0.0, delta, seconds)
		if not wanted and _weight[slot] <= 0.0:
			_slot_source[slot] = -1
		_wanted[slot] = wanted
	for id in _picked:
		# A source picked at the last selection may be gone since.
		if _sources.has(id) and not _slot_source.has(id):
			var slot := _free_slot()
			if slot >= 0:
				_slot_source[slot] = id
				_slot_data[slot] = _sources[id]
				_weight[slot] = 0.0
				_wanted[slot] = true
	for slot in capacity * 2:
		_apply(slot)


func _select() -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var candidates: Array[Dictionary] = []
	for id: int in _sources:
		var source: Dictionary = _sources[id]
		var distance := 0.0
		if camera != null:
			distance = camera.global_position.distance_to(source["pos"])
		candidates.append({"id": id, "distance": distance, "age": _clock - source["born"]})
	var held: Array = []
	for slot in capacity * 2:
		if _slot_source[slot] >= 0 and _wanted[slot]:
			held.append(_slot_source[slot])
	_picked = FxBudget.pick_lights(candidates, capacity, max_distance, held)


## A free slot, or -1 while every spare is still fading out (the claim waits for the next step).
func _free_slot() -> int:
	return _slot_source.find(-1)


func _apply(slot: int) -> void:
	var light := _lights[slot]
	if _slot_source[slot] < 0:
		light.visible = false
		light.light_energy = 0.0
		return
	var data := _slot_data[slot]
	if light.is_inside_tree():
		light.global_position = data["pos"]
	else:
		light.position = data["pos"]
	light.light_color = data["color"]
	light.omni_range = data["range"]
	light.light_energy = data["energy"] * _weight[slot]
	light.visible = light.light_energy > 0.0
