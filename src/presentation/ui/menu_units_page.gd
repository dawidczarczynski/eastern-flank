class_name MenuUnitsPage
extends MenuPage
## Main menu, Units (TASK-346c; the unit catalog of TASK-084): the units of both sides in the
## ribbon, the chosen one as a 3D model on a blue disc that the player turns and zooms, its values
## and its animations beside the menu. The 3D scene is CatalogStage, the camera maths OrbitMath,
## the button table CatalogAnimations; this script is the UI and the input. No GameState, no rules.
## MainMenu loads it by path when the page is first opened: it pulls in the battle's code.

const WIDTH := 300.0
const LABEL_WIDTH := 86.0
const BAR := Vector2(150, 5)
## The bars are full at this value (attack, armour, speed).
const FULL_VALUE := 8.0
const AUTO_ROTATE_SPEED := 0.45  # rad/s
const FAR := 60.0
## The model stands in the middle of the screen right of this (design pixels) ...
const MODEL_FROM := 640.0
const MODEL_LOWER := 0.04  # ... and this share of the height below the middle
const DISC_ROOM := 1.12  # disc radius per half length of the model
const DISC_COLOR := Color(70 / 255.0, 158 / 255.0, 1.0, 0.16)
const DISC_LINE := Color(111 / 255.0, 182 / 255.0, 1.0, 0.75)

var quality: Dictionary = {}
var _stage := CatalogStage.new()
var _camera := Camera3D.new()
var _holder := SubViewportContainer.new()
var _viewport := SubViewport.new()
var _yaw := OrbitMath.DEFAULT_YAW
var _pitch := OrbitMath.DEFAULT_PITCH
var _distance := 1.0
var _target := Vector3.ZERO
var _radius := 1.0
var _dragging := false
var _auto_rotate := false
var _faction_index := 0
var _definition: UnitDefinition
var _slots := {}  # unit id -> HudRibbonSlot
var _anim_buttons := {}  # animation id -> HudButton
var _name: HudLabel
var _kind: HudLabel
var _factions := HBoxContainer.new()
var _facts := VBoxContainer.new()
var _animations := HFlowContainer.new()
var _hint: HudLabel


func _init() -> void:
	super()
	_build_view()
	_name = _title()
	_name.wrap_width = WIDTH
	_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name.apply_hud_size()
	_kind = HudLabel.new("", 12, TEXT_INK, false, WIDTH)
	column.add_child(_kind)
	for box: Container in [_factions, _facts, _animations]:
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(box)
	_factions.add_theme_constant_override(&"separation", 5)
	_facts.add_theme_constant_override(&"separation", 4)
	_animations.add_theme_constant_override(&"h_separation", 5)
	_animations.add_theme_constant_override(&"v_separation", 5)
	_build_ribbon()
	_stage.state_changed.connect(_refresh_animation_buttons)
	apply_hud_size()


func _ready() -> void:
	_setup_quality()
	select_unit(_definition if _definition != null else _first_unit())


func stage() -> CatalogStage:
	return _stage


## The unit shown, null before the first selection.
func selected_unit() -> UnitDefinition:
	return _definition


func slot(unit_id: StringName) -> HudRibbonSlot:
	return _slots.get(unit_id)


## The buttons of the shown unit's animations: {id: HudButton}.
func animation_buttons() -> Dictionary:
	return _anim_buttons


## Camera state (yaw, pitch, distance), for tests and the screenshot tool.
func orbit_state() -> Dictionary:
	return {"yaw": _yaw, "pitch": _pitch, "distance": _distance}


## Sets the orbit camera; the values are clamped like input.
func set_orbit(yaw: float, pitch: float, distance: float) -> void:
	_yaw = OrbitMath.wrap_yaw(yaw)
	_pitch = OrbitMath.clamp_pitch(pitch)
	_distance = OrbitMath.clamp_distance(distance, _radius)
	_place_camera()


## Shows a unit (faction index 0 = the first faction that fields it), resets the camera.
func select_unit(definition: UnitDefinition, faction_index := 0) -> void:
	_definition = definition
	_faction_index = faction_index
	for id: StringName in _slots:
		(_slots[id] as HudRibbonSlot).button_pressed = id == definition.id
	_show_model()
	refresh_texts()


## Rebuilds the model in a fresh state (also the Reset button after Hit and Death).
func reset_model() -> void:
	_show_model(false)
	_refresh_animation_buttons()


func reset_camera() -> void:
	var state := OrbitMath.default_state(_radius)
	set_orbit(state["yaw"], state["pitch"], state["distance"])


func first_focus() -> Control:
	return _slots.get(_definition.id) if _definition != null else null


## The hint stands above the right end of the ribbon, whose slots need the whole width.
func _place() -> void:
	super()
	if _hint == null:
		return  # called while the page is being built
	_hint.size = _hint.get_combined_minimum_size()
	var corner := size - Vector2(HudSize.px(HudRibbon.SIDE), HudSize.px(HudRibbon.HEIGHT + EDGE))
	_hint.position = (corner - _hint.size).round()


func apply_hud_size() -> void:
	_animations.custom_minimum_size.x = HudSize.px(WIDTH)
	super()


func refresh_texts() -> void:
	_hint.text = "%s\n%s" % [tr("MENU_UNITS_TURN"), tr("MENU_UNITS_RESET")]
	for id: StringName in _slots:
		var entry := _slots[id] as HudRibbonSlot
		entry.caption = UnitDrawings.short_name(id)
		if not UnitModels.has_model(id):
			entry.caption += " (!)"
			entry.tooltip_text = tr("No model yet (placeholder)")
		entry.apply_hud_size()
	if _definition == null:
		return
	_name.text = tr(_definition.display_name)
	_kind.text = (
		"%s, %s"
		% [
			tr("CLASS_%s" % String(_definition.unit_class).to_upper()),
			tr("MOBILITY_%s" % String(_definition.mobility).to_upper())
		]
	)
	_rebuild_factions()
	_rebuild_facts()
	_rebuild_animation_buttons()


# --- 3D view and camera -----------------------------------------------------------------------


func _build_view() -> void:
	_holder.stretch = true
	_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_holder.gui_input.connect(_on_view_input)
	add_child(_holder)
	move_child(_holder, 0)
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	_holder.add_child(_viewport)
	_viewport.add_child(_stage)
	_stage.set_disc(DISC_COLOR, DISC_LINE)
	_camera.fov = OrbitMath.FOV_DEGREES
	_camera.near = 0.02
	_camera.far = FAR
	_camera.current = true
	_viewport.add_child(_camera)
	resized.connect(_place_camera)


func _setup_quality() -> void:
	if quality.is_empty():
		var level := GraphicsQuality.pick(
			OS.get_cmdline_user_args(),
			RenderingServer.get_current_rendering_method(),
			RenderingServer.get_video_adapter_name()
		)
		quality = GraphicsQuality.features(level)
	_stage.quality = quality
	var environment := _stage.world_environment().environment
	GraphicsQuality.apply_environment(environment, quality)
	environment.ssao_enabled = false  # a single model on a disc needs no ambient occlusion pass
	environment.ssil_enabled = false
	GraphicsQuality.apply_sun(_stage.sun(), quality)
	GraphicsQuality.apply_viewport(_viewport, quality)
	# The page behind shows through, and only MSAA keeps the picture's transparency.
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.use_taa = false
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	_viewport.scaling_3d_scale = 1.0
	environment.glow_enabled = false


func _faction_for(definition: UnitDefinition, index: int) -> FactionDefinition:
	var factions := CatalogUnits.factions_for(definition)
	if factions.is_empty():
		return null
	return factions[clampi(index, 0, factions.size() - 1)]


func _show_model(frame_camera := true) -> void:
	_stage.show_unit(_definition, _faction_for(_definition, _faction_index))
	var bounds := _stage.framing_bounds()
	_target = bounds.get_center()
	_radius = OrbitMath.radius(bounds)
	_stage.set_disc_radius(_radius * DISC_ROOM)
	if frame_camera:
		reset_camera()
	else:
		set_orbit(_yaw, _pitch, _distance)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if _auto_rotate and not _dragging:
		_yaw = OrbitMath.wrap_yaw(_yaw + AUTO_ROTATE_SPEED * delta)
	_place_camera()


## The picture is as large as the screen, so rockets and smoke are not cut off; the model stands
## right of the texts because the camera is shifted sideways.
func _place_camera() -> void:
	if not _camera.is_inside_tree() or size.y <= 0.0:
		return
	_camera.position = OrbitMath.eye(_target, _yaw, _pitch, _distance)
	_camera.look_at(_target, Vector3.UP)
	var per_pixel := 2.0 * _distance * tan(deg_to_rad(OrbitMath.FOV_DEGREES) * 0.5) / size.y
	_camera.h_offset = -HudSize.px(MODEL_FROM) * 0.5 * per_pixel
	_camera.v_offset = size.y * MODEL_LOWER * per_pixel


func _on_view_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null:
		_on_mouse_button(button)
		return
	var motion := event as InputEventMouseMotion
	if motion != null and _dragging:
		var state := OrbitMath.dragged(_yaw, _pitch, motion.relative)
		_yaw = state["yaw"]
		_pitch = state["pitch"]


func _on_mouse_button(button: InputEventMouseButton) -> void:
	match button.button_index:
		MOUSE_BUTTON_LEFT:
			_dragging = button.pressed
			if button.pressed and button.double_click:
				reset_camera()
		MOUSE_BUTTON_WHEEL_UP:
			_distance = OrbitMath.zoomed(_distance, button.factor, _radius)
		MOUSE_BUTTON_WHEEL_DOWN:
			_distance = OrbitMath.zoomed(_distance, -button.factor, _radius)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or not is_visible_in_tree():
		return
	if key.keycode == KEY_HOME:
		reset_camera()
		get_viewport().set_input_as_handled()


# --- Texts and controls -----------------------------------------------------------------------


func _build_ribbon() -> void:
	_add_ribbon()
	for nato: bool in [true, false]:
		if not nato:
			ribbon.add_divider()
		for definition in CatalogUnits.definitions():
			if is_nato(definition) != nato:
				continue
			var entry := HudRibbonSlot.for_unit("", definition.id, nato)
			ribbon.add_slot(entry)
			entry.pressed.connect(select_unit.bind(definition, 0))
			_slots[definition.id] = entry
	_hint = HudLabel.new("", 11, HudColors.SOFT)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint.minimum_size_changed.connect(_place)
	add_child(_hint)


## The side that fields the unit; one that nobody fields counts as NATO's.
static func is_nato(definition: UnitDefinition) -> bool:
	var factions := CatalogUnits.factions_for(definition)
	if factions.is_empty():
		return true
	var side := SideDefinition.find_for_faction(factions[0].id)
	return side == null or side.id == SideDefinition.IDS[0]


func _first_unit() -> UnitDefinition:
	for definition in CatalogUnits.definitions():
		if is_nato(definition) and UnitModels.is_vehicle(definition):
			return definition
	return CatalogUnits.definitions()[0]


func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


## One button per army that fields the unit; its name alone when there is only one.
func _rebuild_factions() -> void:
	_clear(_factions)
	var factions := CatalogUnits.factions_for(_definition)
	if factions.size() == 1:
		_factions.add_child(HudLabel.new(tr(factions[0].display_name), 12, HudColors.SOFT))
	if factions.size() < 2:
		return
	var group := ButtonGroup.new()
	for i in factions.size():
		var button := HudButton.new(tr(factions[i].display_name), HudButton.Kind.PLAIN, true)
		button.button_group = group
		button.set_pressed_no_signal(i == _faction_index)
		button.pressed.connect(select_unit.bind(_definition, i))
		_factions.add_child(button)


func _rebuild_facts() -> void:
	_clear(_facts)
	var d := _definition
	_add_fact("Attack", str(d.attack), d.attack)
	_add_fact("MENU_ARMOUR", str(d.defense), d.defense)
	_add_fact("MENU_SPEED", str(d.move_points), d.move_points)
	_add_fact("Hit points", str(d.max_hp))
	_add_fact("Range", RangeText.line(d))
	var metres := _stage.model_size_m()
	_add_fact("MENU_MODEL_SIZE", "%.1f × %.1f × %.1f m" % [metres.x, metres.z, metres.y])


## A line "name, bar, value"; without a bar when `bar_value` is negative.
func _add_fact(key: String, value: String, bar_value := -1) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 12)
	row.add_child(HudLabel.new(tr(key), 12, HudColors.SOFT, false, LABEL_WIDTH))
	if bar_value >= 0:
		var bar := HudValueBar.new(bar_value / FULL_VALUE, HudColors.BLUE, BAR)
		bar.track = Color(HudColors.SOFT, 0.25)
		row.add_child(bar)
		row.add_child(HudLabel.new(value, 12, Color.WHITE, true))
	else:
		row.add_child(HudLabel.new(value, 12, Color.WHITE, true, WIDTH - LABEL_WIDTH - 12.0))
	_facts.add_child(row)


func _rebuild_animation_buttons() -> void:
	_clear(_animations)
	_anim_buttons.clear()
	var ids: Array[StringName] = []
	ids.append_array(_stage.animations())
	ids.append_array(CatalogAnimations.COMMON)
	for id in ids:
		var toggles := id not in CatalogAnimations.COMMON
		var words := tr(CatalogAnimations.label(id))
		var button := HudButton.new(words, HudButton.Kind.PLAIN, toggles)
		button.pressed.connect(_stage.play.bind(id))
		_animations.add_child(button)
		_anim_buttons[id] = button
	var reset := HudButton.new(tr("Reset"))
	reset.pressed.connect(reset_model)
	_animations.add_child(reset)
	var rotate := HudButton.new(tr("MENU_ROTATE"), HudButton.Kind.PLAIN, true)
	rotate.set_pressed_no_signal(_auto_rotate)
	rotate.toggled.connect(func(on: bool) -> void: _auto_rotate = on)
	_animations.add_child(rotate)
	_refresh_animation_buttons()


## Pressed / disabled state of the animation buttons after the stage changed.
func _refresh_animation_buttons() -> void:
	for id: StringName in _anim_buttons:
		var button := _anim_buttons[id] as HudButton
		button.disabled = not _stage.can_play(id) and not _stage.is_on(id)
		if button.toggle_mode:
			button.set_pressed_no_signal(_stage.is_on(id))
