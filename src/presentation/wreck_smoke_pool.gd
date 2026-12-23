class_name WreckSmokePool
extends Node3D
## The smoke of all wrecks of a battle at a fixed cost (TASK-233, ADR 0036 decision 3; the
## pattern of SalvoFxPool): a few GPUParticles3D emitters (`emitter_count`) are lent to the
## wrecks nearest the camera that are in view; every other wreck within `billboard_range` shows
## a cheap static smoke column – three camera-facing puffs of one shared MultiMesh (one draw
## call for all of them); beyond that a wreck smokes not at all. Emission ramps in and the
## column fades out over FxBudget.FADE_SECONDS (and the other way round), so a wreck that
## gains or loses an emitter while the camera pans never pops. The puffs an emitter has already
## released live on in world space when it is lent elsewhere. View-only.
##
## A wreck (WreckView) registers itself; the pool asks it for `smoke_point()` (global),
## `smoke_factor()` (0 when its smoke stopped) and `is_hidden()`.

const BILLBOARD_PUFFS := 3
## Puff heights above the smoke point and sizes of a billboard column (metres, real size
## TASK-137): the column the emitter would build, flattened.
const PUFF_HEIGHT_M := [12.0, 40.0, 70.0]
const PUFF_SIZE_M := [8.0, 13.0, 18.0]
const PUFF_COLOR := [WreckView.SMOKE_DARK, WreckView.SMOKE_DARK, WreckView.SMOKE_LIGHT]
const BILLBOARD_ALPHA := 0.4
## Selection runs this often (s); fades advance every frame.
const SELECT_INTERVAL := 0.1

var emitter_count := 8
var emitter_range := 30.0
var billboard_range := 90.0
var billboard_max := 24
var _emitters: Array[GPUParticles3D] = []
var _slot_wreck: Array[int] = []  # per emitter: the wreck's instance id it serves, -1 = free
var _slot_share: Array[float] = []  # per emitter: 0..1 emission share (fade)
var _wrecks: Dictionary = {}  # instance id -> {"wreck": WreckView, "bb": float, "distance": float}
var _picked: Array[int] = []
var _columns: Array[int] = []  # wrecks that may show a billboard column (in view, nearest first)
var _since_select := 1.0e9
var _multimesh: MultiMesh
var _dirty := true
var _warming := false


## `count` emitters; wrecks closer than `near_range` (and in view) may get one, those closer than
## `far_range` get a billboard, at most `columns` of them (the nearest in view).
func setup(count: int, near_range: float, far_range: float, columns := 24) -> void:
	name = "WreckSmokePool"
	process_mode = Node.PROCESS_MODE_ALWAYS
	emitter_count = maxi(count, 0)
	emitter_range = near_range
	billboard_range = far_range
	billboard_max = maxi(columns, 0)
	for i in emitter_count:
		var emitter := WreckView.make_smoke_emitter()
		emitter.name = "Smoke%d" % i
		add_child(emitter)
		_emitters.append(emitter)
		_slot_wreck.append(-1)
		_slot_share.append(0.0)
	_build_billboards(billboard_max * 2)  # room for the columns that fade out
	set_process(true)


## Shows the first emitter and one billboard column at world `at` – while the loading screen
## covers the view – so their pipelines compile behind the loading screen, not at the first
## wreck (TASK-240); end_warm_up() returns them idle (the emitter's puffs are cleared). Outside
## the tree, or before any wreck could use them, it does nothing.
func warm_up(at: Vector3) -> void:
	if not is_inside_tree() or _warming or _emitters.is_empty() or _slot_wreck[0] >= 0:
		return
	_warming = true
	var emitter := _emitters[0]
	_put(emitter, at)
	emitter.amount_ratio = 1.0
	emitter.emitting = true
	if _multimesh != null and _multimesh.instance_count > 0:
		_multimesh.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ONE * 0.01), at))
		_multimesh.set_instance_color(0, Color(PUFF_COLOR[0], 0.01))
		_multimesh.visible_instance_count = 1


## Ends warm_up(): the emitter stops with its puffs cleared, the column goes.
func end_warm_up() -> void:
	if not _warming:
		return
	_warming = false
	if _slot_wreck[0] < 0:
		var emitter := _emitters[0]
		emitter.restart()
		emitter.emitting = false
		emitter.amount_ratio = 0.0
	_dirty = true
	_write_billboards()


func register(wreck: SmokeSource) -> void:
	_wrecks[wreck.get_instance_id()] = {"wreck": wreck, "bb": 0.0}
	_since_select = 1.0e9


func unregister(wreck: SmokeSource) -> void:
	var id := wreck.get_instance_id()
	_wrecks.erase(id)
	var slot := _slot_wreck.find(id)
	if slot >= 0:
		_release(slot)
	_dirty = true


## The emitter currently lent to `wreck` (emitting or fading), or null.
func emitter_of(wreck: SmokeSource) -> GPUParticles3D:
	var slot := _slot_wreck.find(wreck.get_instance_id())
	return _emitters[slot] if slot >= 0 else null


## Emitters that emit right now (never more than `emitter_count`).
func live_emitters() -> int:
	var count := 0
	for emitter in _emitters:
		if emitter.emitting:
			count += 1
	return count


## Billboard columns shown right now.
func billboard_columns() -> int:
	return _multimesh.visible_instance_count / BILLBOARD_PUFFS if _multimesh != null else 0


func emitter_node_count() -> int:
	return _emitters.size()


## A wreck's smoke state changed (turn started, hidden): re-select at the next step.
func invalidate() -> void:
	_since_select = 1.0e9


func _process(delta: float) -> void:
	refresh(delta)


## One step. `delta` is the time since the last one (a large value settles every fade and always
## re-selects).
func refresh(delta: float) -> void:
	_since_select += delta
	if _since_select >= SELECT_INTERVAL:
		_since_select = 0.0
		_select()
	_advance(delta)
	if _dirty:
		_dirty = false
		_write_billboards()


func _select() -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var candidates: Array[Dictionary] = []
	var lendable: Array[Dictionary] = []  # the ones that may get an emitter
	for id: int in _wrecks:
		var wreck := _wrecks[id]["wreck"] as SmokeSource
		var point := wreck.smoke_point()
		var distance := 0.0
		var in_view := true
		if camera != null:
			distance = camera.global_position.distance_to(point)
			in_view = camera.is_position_in_frustum(point)
		_wrecks[id]["distance"] = distance
		if wreck.smoke_factor() > 0.0:
			var entry := {"id": id, "distance": distance, "in_view": in_view}
			candidates.append(entry)
			if wreck.uses_emitter():
				lendable.append(entry)
	_picked = FxBudget.pick_nearest(lendable, emitter_count, emitter_range, _slot_wreck)
	_columns = FxBudget.pick_nearest(
		candidates, emitter_count + billboard_max, billboard_range, _columns
	)


func _advance(delta: float) -> void:
	for slot in emitter_count:
		var id := _slot_wreck[slot]
		if id >= 0:
			var wanted := _picked.has(id) and _wrecks.has(id)
			_slot_share[slot] = FxBudget.fade_toward(
				_slot_share[slot], 1.0 if wanted else 0.0, delta
			)
			if not wanted and _slot_share[slot] <= 0.0:
				_release(slot)
	for id in _picked:
		if _wrecks.has(id) and not _slot_wreck.has(id):
			var slot := _lendable_slot()
			if slot >= 0:
				_lend(slot, id)
	for slot in emitter_count:
		_apply_emitter(slot)
	for id: int in _wrecks:
		var entry: Dictionary = _wrecks[id]
		var wreck := entry["wreck"] as SmokeSource
		var slot := _slot_wreck.find(id)
		var share := _slot_share[slot] if slot >= 0 else 0.0
		var target := (1.0 - share) * wreck.smoke_factor() if _columns.has(id) else 0.0
		var bb := FxBudget.fade_toward(entry["bb"], target, delta)
		if not is_equal_approx(bb, entry["bb"]):
			_dirty = true
		entry["bb"] = bb


func _lendable_slot() -> int:
	var best := -1
	for slot in emitter_count:
		if _slot_wreck[slot] < 0:
			return slot
		if (
			not _picked.has(_slot_wreck[slot])
			and (best < 0 or _slot_share[slot] < _slot_share[best])
		):
			best = slot
	return best


func _lend(slot: int, id: int) -> void:
	_slot_wreck[slot] = id
	_slot_share[slot] = 0.0
	_put(_emitters[slot], (_wrecks[id]["wreck"] as SmokeSource).smoke_point())
	_dirty = true


func _release(slot: int) -> void:
	_slot_wreck[slot] = -1
	_slot_share[slot] = 0.0
	_emitters[slot].emitting = false
	_emitters[slot].amount_ratio = 0.0


func _apply_emitter(slot: int) -> void:
	var emitter := _emitters[slot]
	var id := _slot_wreck[slot]
	if id < 0:
		return
	var entry: Variant = _wrecks.get(id)
	if entry == null:
		_release(slot)
		return
	var wreck := entry["wreck"] as SmokeSource
	_put(emitter, wreck.smoke_point())
	var rate := wreck.smoke_factor() * _slot_share[slot]
	emitter.amount_ratio = maxf(rate, 0.01)
	emitter.emitting = rate > 0.0


func _put(node: Node3D, pos: Vector3) -> void:
	if node.is_inside_tree():
		node.global_position = pos
	else:
		node.position = pos


func _build_billboards(capacity: int) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = ParticleFx.smoke_texture()
	material.billboard_keep_scale = true
	material.disable_receive_shadows = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = material
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = quad
	_multimesh.instance_count = capacity * BILLBOARD_PUFFS
	_multimesh.visible_instance_count = 0
	var instance := MultiMeshInstance3D.new()
	instance.name = "Columns"
	instance.multimesh = _multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.custom_aabb = AABB(Vector3(-500.0, -10.0, -500.0), Vector3(1000.0, 30.0, 1000.0))
	add_child(instance)


func _write_billboards() -> void:
	var limit := _multimesh.instance_count / BILLBOARD_PUFFS
	var written := 0
	for id: int in _wrecks:
		var entry: Dictionary = _wrecks[id]
		var alpha: float = entry["bb"] * BILLBOARD_ALPHA
		if alpha <= 0.002 or written >= limit:
			continue
		var source := entry["wreck"] as SmokeSource
		var base := source.smoke_point()
		var scale := source.smoke_scale()
		var rise := source.smoke_rise()
		for puff in BILLBOARD_PUFFS:
			var size := EffectSizes.units(PUFF_SIZE_M[puff] * scale)
			var at := base + Vector3.UP * EffectSizes.units(PUFF_HEIGHT_M[puff] * rise)
			var index := written * BILLBOARD_PUFFS + puff
			_multimesh.set_instance_transform(
				index, Transform3D(Basis.from_scale(Vector3.ONE * size), at)
			)
			_multimesh.set_instance_color(index, Color(PUFF_COLOR[puff], alpha))
		written += 1
	_multimesh.visible_instance_count = written * BILLBOARD_PUFFS
