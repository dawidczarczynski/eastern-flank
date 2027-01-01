# gdlint: disable=max-public-methods
class_name CameraRig
extends Node3D
## Strategy camera. WASD/arrows – pan, Q/E – rotate, wheel – zoom, LMB drag – grab pan,
## RMB drag – rotate. Tilt (a pitch offset on top
## of the distance curve, kept for the match): Ctrl+wheel (up = towards the horizon), R/F held (R =
## towards the horizon), vertical MMB drag (down = towards top-down), Home – glides back to the
## start view.
## TODO: move the keys to the Input Map (project.godot) once there's a settings screen.

## A LMB/RMB release that never became a drag (the owner decides what a click means).
signal clicked(screen_position: Vector2, button: MouseButton)
## Shift + left button while `left_is_tool`: pressed and released again, no panning, no `clicked`.
signal tool_pressed(screen_position: Vector2)
signal tool_released(screen_position: Vector2)

const TARGET_HEIGHT := 0.4
const DEFAULT_DISTANCE := 24.0
## Distance of the camera when a battle (or the terrain viewer) opens (TASK-275b, ~1.9 km): close
## enough that the start view shows a few kilometres of map, not the horizon, so less is built
## before the first frame; just beyond TerrainNear.ENABLE_DISTANCE (the near terrain comes with
## the first zoom in, not behind the loading screen).
const START_DISTANCE := 13.0
const CLAMP_MARGIN := 2.0
## How far outside the map rectangle the camera position may be (TASK-227): the playable mesh and
## the backdrop ring reach EXTENT + BACKDROP_WIDTH, less a 4-unit margin so the ring's far edge
## stays out of view behind the camera.
const POSITION_REACH := MapView.EXTENT + MapView.BACKDROP_WIDTH - 4.0
const KEY_ROTATE_SPEED := 1.2  # rad/s
const MOUSE_ROTATE_SPEED := 0.005  # rad/px
## Impact shake (TASK-075): a decaying offset of the camera node only. Largest offset (world
## units) at SHAKE_NEAR or closer, fading linearly to 0 at SHAKE_FAR; SHAKE_ENABLED switches it off.
const SHAKE_ENABLED := true
const SHAKE_MAX := 0.03
const SHAKE_NEAR := 6.0
const SHAKE_FAR := 25.0
const SHAKE_DECAY := 0.25  # seconds from SHAKE_MAX to 0

## Shift + left button belongs to a tool of the map (placing a unit: press, turn by dragging,
## release). Every button without Shift works as always, so the camera never changes its controls.
var left_is_tool := false
## A window over the map (the battle's pause): no key, wheel or drag moves the camera.
var locked := false:
	set(value):
		locked = value
		if value:
			_press_button = MOUSE_BUTTON_NONE
			_dragging = false
			_tilt_dragging = false

var _target := Vector2.ZERO  # XZ look-at point (the rig's position, y = 0)
var _yaw := 0.0
var _distance := DEFAULT_DISTANCE
var _bounds := Rect2()
var _has_bounds := false
var _press_button := MOUSE_BUTTON_NONE
var _press_position := Vector2.ZERO
var _dragging := false
var _pitch_offset := 0.0  # player tilt, radians (CameraMath.clamp_pitch_offset range)
var _resetting_tilt := false  # Home pressed: the offset is easing back to 0
var _tool_held := false  # the left button went down for the tool
var _tilt_dragging := false  # middle mouse held
## Callable(x: float, z: float) -> float: the drawn ground height; null = flat ground at 0.
var _ground_height := Callable()
var _shake := 0.0  # current shake amplitude (world units)
## Study override (TASK-110, screenshot tool only): set_view clamps to this instead of
## CameraMath.MIN_DISTANCE.
var _min_distance_override := 0.0
var _height_above_target := 0.0
var _shake_clock := 0.0
## Eased move of the target and yaw (minimap click, north arrow): seconds left and the span.
var _ease_left := 0.0
var _ease_span := 0.0
var _ease_from := Vector2.ZERO
var _ease_to := Vector2.ZERO
var _ease_yaw_from := 0.0
var _ease_yaw_to := 0.0
var _ease_turns := false  # the glide also turns the camera
## reset_view: the same glide also eases distance and tilt offset to the remembered start pose.
var _ease_view := false
var _ease_dist_from := 0.0
var _ease_pitch_from := 0.0
var _has_start := false
var _start_target := Vector2.ZERO
var _start_yaw := 0.0
var _start_distance := DEFAULT_DISTANCE
var _start_pitch := 0.0

@onready var _camera: Camera3D = $Camera3D


func _ready() -> void:
	_apply()


## A release lost to focus change must not leave the rig stuck in a press.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_press_button = MOUSE_BUTTON_NONE
		_dragging = false
		_tilt_dragging = false


## The XZ point the camera looks at.
func target() -> Vector2:
	return _target


func distance() -> float:
	return _distance


## The heading (radians) set_view and the rotate keys / drag use.
func yaw() -> float:
	return _yaw


## Pitch of the camera above the ground plane, radians (the curve + tilt offset + ground clearance).
func pitch() -> float:
	return asin(clampf(_height_above_target / maxf(_distance, 0.0001), -1.0, 1.0))


## Vertical field of view of the camera, degrees (0 before the scene is ready).
func fov_degrees() -> float:
	return _camera.fov if _camera != null else 0.0


## Height of the point the camera looks at (the plane the minimap footprint is cut with).
func look_height() -> float:
	return _look_height()


## One zoom step like a wheel notch: positive zooms out, negative in (the distance is clamped).
func zoom_step(notches: float) -> void:
	_ease_view = false
	_distance = CameraMath.zoom(_distance, notches)
	_apply()


## Sets the distance (the zoom row of the minimap), clamped like a wheel zoom.
func set_distance(distance: float) -> void:
	_ease_view = false
	_distance = clampf(
		distance, DevTunables.camera_min_distance(), DevTunables.camera_max_distance()
	)
	_apply()


## Glides the target to `target` (and the yaw to `yaw`, by the shortest turn, unless NAN) in
## `seconds`; distance and tilt stay. A new call, a pan or a drag replaces a running glide.
func ease_to(target: Vector2, yaw := NAN, seconds := 0.25) -> void:
	_ease_from = _target
	_ease_to = CameraMath.clamp_target(target, _bounds, CLAMP_MARGIN) if _has_bounds else target
	_ease_yaw_from = _yaw
	_ease_turns = not is_nan(yaw)
	_ease_yaw_to = _yaw + wrapf(yaw - _yaw, -PI, PI) if _ease_turns else _yaw
	_ease_span = maxf(seconds, 0.001)
	_ease_left = _ease_span
	_ease_view = false


## Remembers the current pose (target, yaw, distance, tilt offset) as the start view reset_view
## glides back to; the battle controller calls it once after placing the initial view.
func remember_start_view() -> void:
	_has_start = true
	_start_target = _target
	_start_yaw = _yaw
	_start_distance = _distance
	_start_pitch = _pitch_offset


## Glides back to the remembered start view (target, yaw by the shortest turn, distance, tilt
## offset) in 0.25 s; without a remembered view only the tilt eases back (Home, ⌂, RESET VIEW).
func reset_view() -> void:
	if not _has_start:
		reset_tilt()
		return
	_resetting_tilt = false
	ease_to(_start_target, _start_yaw)
	_ease_view = true
	_ease_dist_from = _distance
	_ease_pitch_from = _pitch_offset


## True while an ease_to glide runs.
func is_easing() -> bool:
	return _ease_left > 0.0


## Player tilt offset in radians (0 = the automatic pitch curve).
## Camera height above its look-at point (world units, without shake) – the zoom tape's ALT.
func height_above_target() -> float:
	return _height_above_target


func pitch_offset() -> float:
	return _pitch_offset


## Screenshot tool: sets the tilt offset directly (clamped).
func set_pitch_offset(offset: float) -> void:
	_pitch_offset = CameraMath.clamp_pitch_offset(offset)
	_ease_view = false
	_resetting_tilt = false
	_apply()


## Eases the tilt offset back to 0 (the Home key, or the action bar's RESET VIEW).
func reset_tilt() -> void:
	_resetting_tilt = true


## True while a pressed mouse button is being dragged (pan / rotate), not for plain clicks.
func is_dragging() -> bool:
	return _dragging


## Limits the target to the map rectangle (see CameraMath.map_bounds).
func set_bounds(rect: Rect2) -> void:
	_bounds = rect
	_has_bounds = true
	_apply()


## The map rectangle the target is limited to (empty before set_bounds).
func bounds() -> Rect2:
	return _bounds


## The camera keeps CameraMath.clearance() above the ground this query returns.
func set_ground_query(query: Callable) -> void:
	_ground_height = query
	_apply()


func set_target(target: Vector2) -> void:
	_ease_left = 0.0
	_target = target
	_apply()


## Places the camera in one go (screenshot tool); the distance is clamped like a zoom.
func set_view(target: Vector2, yaw: float, distance: float) -> void:
	_target = target
	_yaw = yaw
	var lowest := DevTunables.camera_min_distance()
	if _min_distance_override > 0.0:
		lowest = minf(lowest, _min_distance_override)
	_distance = clampf(distance, lowest, DevTunables.camera_max_distance())
	_apply()


## Lets set_view go closer than CameraMath.MIN_DISTANCE, down to `distance` (> 0; 0 = off).
## Temporary study aid (TASK-110 real-scale screenshots); the player's zoom keeps its limits.
func set_min_distance_override(distance: float) -> void:
	_min_distance_override = maxf(distance, 0.0)


## Height of the look-at point (CameraMath.look_height): TARGET_HEIGHT above y = 0 when far, the
## ground under the target in the close range.
func _look_height() -> float:
	if not _ground_height.is_valid() or _distance >= 2.0 * CameraMath.CLOSE_RANGE_DISTANCE:
		return TARGET_HEIGHT
	var ground: float = _ground_height.call(_target.x, _target.y)
	return CameraMath.look_height(_distance, ground, TARGET_HEIGHT)


## Largest shake amplitude: SHAKE_MAX, or the dev arena's tunable.
static func shake_max() -> float:
	return DevTunables.get_value(DevTunables.CAMERA_SHAKE)


## Shake amplitude of an impact `distance` world units from the camera.
static func shake_strength(distance: float) -> float:
	return shake_max() * clampf((SHAKE_FAR - distance) / (SHAKE_FAR - SHAKE_NEAR), 0.0, 1.0)


## Adds `strength` (shake_strength) to the shake; the sum never exceeds SHAKE_MAX.
func add_shake(strength: float) -> void:
	if SHAKE_ENABLED:
		_shake = minf(shake_max(), _shake + maxf(strength, 0.0))


## Current shake amplitude (0 at rest).
func shake() -> float:
	return _shake


func _process(delta: float) -> void:
	var changed := false
	if _ease_left > 0.0:
		_ease_left = maxf(0.0, _ease_left - delta)
		var t := 1.0 - _ease_left / _ease_span
		var k := t * t * (3.0 - 2.0 * t)  # smoothstep
		_target = _ease_from.lerp(_ease_to, k)
		if _ease_turns:
			_yaw = lerpf(_ease_yaw_from, _ease_yaw_to, k)
		if _ease_view:
			_distance = lerpf(_ease_dist_from, _start_distance, k)
			_pitch_offset = lerpf(_ease_pitch_from, _start_pitch, k)
		changed = true
	if _shake > 0.0:
		_shake_clock += delta
		_shake = maxf(0.0, _shake - shake_max() / SHAKE_DECAY * delta)
		if _shake == 0.0:
			_shake_clock = 0.0
		changed = true
	if locked:
		if changed:
			_apply()
		return
	var input := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		input.y += 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		input.y -= 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		input.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		input.x += 1.0
	if input != Vector2.ZERO:
		_ease_left = 0.0
		_target += CameraMath.key_pan(input, _yaw) * CameraMath.key_pan_speed(_distance) * delta
		changed = true

	var rotation_input := 0.0
	if Input.is_physical_key_pressed(KEY_Q):
		rotation_input += 1.0
	if Input.is_physical_key_pressed(KEY_E):
		rotation_input -= 1.0
	if rotation_input != 0.0:
		_rotate_by_key(rotation_input, delta)
		changed = true

	var tilt_input := 0.0  # + = towards the horizon
	if not (Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_ALT)):
		if Input.is_physical_key_pressed(KEY_R):
			tilt_input += 1.0
		if Input.is_physical_key_pressed(KEY_F):
			tilt_input -= 1.0
	if tilt_input != 0.0:
		_ease_view = false
		_resetting_tilt = false
		_pitch_offset = CameraMath.tilt_toward_horizon(
			_pitch_offset, tilt_input * CameraMath.TILT_KEY_SPEED * delta
		)
		changed = true
	elif _resetting_tilt:
		_pitch_offset = CameraMath.reset_offset(_pitch_offset, delta)
		_resetting_tilt = _pitch_offset != 0.0
		changed = true
	if changed:
		_apply()


## Q / E turn: the player's rotation wins over the yaw part of a running glide.
func _rotate_by_key(direction: float, delta: float) -> void:
	_ease_turns = false
	_yaw += direction * KEY_ROTATE_SPEED * delta


func _unhandled_input(event: InputEvent) -> void:
	if locked:
		return
	var key := event as InputEventKey
	if key != null:
		if key.pressed and not key.echo and key.keycode == KEY_HOME:
			reset_view()
		return
	var button := event as InputEventMouseButton
	if button != null:
		_on_mouse_button(button)
		return
	var motion := event as InputEventMouseMotion
	if motion == null:
		return
	if _tilt_dragging and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		_tilt_dragging = false  # the release was eaten elsewhere (e.g. a HUD control)
	if _tilt_dragging:
		_ease_view = false
		_resetting_tilt = false
		_pitch_offset = CameraMath.tilt_toward_horizon(
			_pitch_offset, -motion.relative.y * CameraMath.TILT_MOUSE_SPEED
		)
		_apply()
	elif _press_button != MOUSE_BUTTON_NONE:
		_on_mouse_motion(motion)


func _on_mouse_button(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				var notches := event.factor if event.factor > 0.0 else 1.0
				if event.ctrl_pressed:  # Ctrl+wheel tilts instead of zooming; up = to the horizon
					if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
						notches = -notches
					_ease_view = false
					_resetting_tilt = false
					_pitch_offset = CameraMath.tilt_step(_pitch_offset, notches)
				else:
					if event.button_index == MOUSE_BUTTON_WHEEL_UP:
						notches = -notches
					_ease_view = false
					_distance = CameraMath.zoom(_distance, notches)
				_apply()
		MOUSE_BUTTON_MIDDLE:
			_tilt_dragging = event.pressed
		MOUSE_BUTTON_LEFT when _is_for_tool(event):
			_tool_held = event.pressed
			if event.pressed:
				tool_pressed.emit(event.position)
			else:
				tool_released.emit(event.position)
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
			if event.pressed:
				# A held button whose release never arrived (e.g. eaten by a HUD control) is
				# dropped.
				if (
					_press_button == MOUSE_BUTTON_NONE
					or not Input.is_mouse_button_pressed(_press_button)
				):
					_press_button = event.button_index
					_press_position = event.position
					_dragging = false
			elif event.button_index == _press_button:
				var was_drag := _dragging
				_press_button = MOUSE_BUTTON_NONE
				_dragging = false
				if not was_drag:
					clicked.emit(event.position, event.button_index)


## Shift counts when the button goes down; its release then is the tool's, with Shift or without.
func _is_for_tool(event: InputEventMouseButton) -> bool:
	if event.pressed:
		return left_is_tool and event.shift_pressed
	return _tool_held


func _on_mouse_motion(event: InputEventMouseMotion) -> void:
	if not _dragging and CameraMath.is_drag(_press_position, event.position):
		_dragging = true
	if not _dragging:
		return
	_ease_left = 0.0
	if _press_button == MOUSE_BUTTON_LEFT:
		_target += CameraMath.pan_delta(event.relative, _yaw, _distance)
	else:
		_yaw -= event.relative.x * MOUSE_ROTATE_SPEED
	_apply()


func _apply() -> void:
	if _has_bounds:
		_target = CameraMath.clamp_target(_target, _bounds, CLAMP_MARGIN)
	position = Vector3(_target.x, 0.0, _target.y)
	if _camera == null:
		return
	var look_at_point := Vector3.UP * _look_height()
	_camera.near = CameraMath.near_plane(_distance)
	_camera.position = look_at_point + _clear_offset(look_at_point)
	_height_above_target = _camera.position.y - look_at_point.y
	# The rig only translates, so aiming in its local space equals look_at() (and works headless).
	_camera.basis = Basis.looking_at(look_at_point - _camera.position, Vector3.UP)
	if _shake > 0.0:  # translation only: the rig target, the pitch and the aim stay untouched
		var t := _shake_clock
		# In the close range the offset shrinks with the distance (the same angular shake), so a
		# 25 m close-up neither jumps 4 m nor dips under the ground clearance.
		var amplitude := _shake * minf(_distance / CameraMath.CLOSE_RANGE_DISTANCE, 1.0)
		_camera.position += Vector3(sin(t * 91.0), sin(t * 77.0 + 1.3), cos(t * 63.0)) * amplitude


## Camera offset with the pitch raised where needed so the camera stays above the ground under it.
func _clear_offset(look_at_point: Vector3) -> Vector3:
	var floor_pitch := 0.0
	if _has_bounds:
		floor_pitch = CameraMath.min_pitch_for_position(
			_target, _yaw, _distance, _bounds, POSITION_REACH
		)
	if not _ground_height.is_valid():
		return CameraMath.camera_offset(_yaw, _distance, floor_pitch, _pitch_offset)
	var pitch := CameraMath.clear_pitch(
		_ground_height,
		_target,
		_yaw,
		_distance,
		look_at_point.y,
		_pitch_offset,
		CameraMath.clearance(_distance)
	)
	return CameraMath.camera_offset_at_pitch(_yaw, _distance, maxf(pitch, floor_pitch))
