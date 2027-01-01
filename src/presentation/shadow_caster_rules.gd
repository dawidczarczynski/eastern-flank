class_name ShadowCasterRules
extends RefCounted
## Which sun-shadow cascades the heavy vegetation casters are drawn into (TASK-241, ADR 0036
## decision 4). With the baked far shadow (TASK-234) the sun has two cascades to 1.5 km, and Godot
## draws a caster into every cascade whose light box it touches: the compacted shrub / full-tree
## lists and the chunked impostor layers have big AABBs, so near casters were drawn into both. The
## vertex shaders (assets/shaders/shadow_caster.gdshaderinc, this class is its GDScript reference)
## collapse a caster in a cascade its shadow cannot reach (a pixel reads the first cascade when
## its view depth is below the split) and beyond the layer's own reach per cascade
## (GraphicsQuality `shadow_casters`, data). Nothing per instance on the CPU: a few globals per
## frame.
##
## Off (every caster as before) until `apply` – BattleController calls it only when the far shadow
## baked and cut the cascades; LOW, other presets and no-GPU runs keep the old cascades and casters.

## The layers and the global each one's shaders read (#define SHADOW_CASTER_LAYER <global>).
const LAYERS := {
	&"shrubs": &"shadow_caster_shrubs",
	&"full_trees": &"shadow_caster_full_trees",
	&"forest_impostors": &"shadow_caster_forest_impostors",
	&"map_trees": &"shadow_caster_map_trees",
	&"buildings": &"shadow_caster_buildings",
	&"town_walls": &"shadow_caster_town_walls",
}
const CASCADE_GLOBAL := &"shadow_caster_cascade"
## SHADOW_CASTER_RULES_OFF=1 keeps the rules off (before / after screenshots and perf runs).
const OFF_ENV := "SHADOW_CASTER_RULES_OFF"
const DEBUG_ENV := "SHADOW_CASTER_DEBUG"
## A reach that never cuts (world units).
const UNLIMITED := 1.0e9
## A layer's reach hands over item by item, each at its own point (its LOD phase) of a band of
## this share of the reach around it (shadow_caster.gdshaderinc SHADOW_CASTER_BAND).
const BAND := 0.1

static var _added: Dictionary = {}
static var _on := false
static var _max_distance := 0.0
static var _split := 0.25
## End of the second cascade as a share of the range: 1 with two splits, less with four (battle
## look).
static var _second_split := 1.0
static var _toward_sun := Vector3.UP
static var _cascade := Vector4.ZERO


## Registers the globals with the rules off (before any vegetation material is drawn).
static func register_off() -> void:
	_on = false
	_cascade = Vector4.ZERO
	_global(CASCADE_GLOBAL, RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
	for layer: StringName in LAYERS:
		_global(
			LAYERS[layer],
			RenderingServer.GLOBAL_VAR_TYPE_VEC4,
			Vector4(UNLIMITED, UNLIMITED, 0.0, 0.0)
		)


static func _global(param: StringName, type_id: int, value: Variant) -> void:
	# global_shader_parameter_get_list() is editor-only, so remember what was added.
	if _added.has(param):
		RenderingServer.global_shader_parameter_set(param, value)
	else:
		RenderingServer.global_shader_parameter_add(param, type_id, value)
		_added[param] = true


## Turns the rules on for `sun` (its cascades as GraphicsQuality.apply_sun set them for the far
## bake: two splits) with the layers of `quality` ("shadow_casters"); the cascade numbers follow
## the camera through update_view.
static func apply(sun: DirectionalLight3D, quality: Dictionary) -> void:
	if not _added.has(CASCADE_GLOBAL):
		register_off()
	var rules: Dictionary = quality.get("shadow_casters", {})
	for layer: StringName in LAYERS:
		var rule: Vector3 = rules.get(layer, Vector3(UNLIMITED, UNLIMITED, 0.0))
		RenderingServer.global_shader_parameter_set(LAYERS[layer], layer_uniform(rule))
	_max_distance = sun.directional_shadow_max_distance
	_split = sun.directional_shadow_split_1
	var four := sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_second_split = sun.directional_shadow_split_2 if four else 1.0
	_toward_sun = LookPreset.sun_toward(LookPreset.sun())
	_on = true
	print("Shadow caster rules: on (split %.2f of %.2f units)" % [_split, _max_distance])
	_debug_overrides(rules)


## SHADOW_CASTER_DEBUG=<layer>:<first m>:<later m>;... overrides layers' reaches (measurements).
static func _debug_overrides(rules: Dictionary) -> void:
	for item in OS.get_environment(DEBUG_ENV).split(";", false):
		var parts := item.split(":")
		var layer := StringName(parts[0])
		if parts.size() < 3 or not LAYERS.has(layer):
			push_warning("%s: bad item '%s'" % [DEBUG_ENV, item])
			continue
		var rule: Vector3 = rules.get(layer, Vector3(UNLIMITED, UNLIMITED, 0.0))
		rule.x = parts[1].to_float()
		rule.y = parts[2].to_float()
		RenderingServer.global_shader_parameter_set(LAYERS[layer], layer_uniform(rule))
		print("Shadow caster rules: %s %s (%s)" % [layer, rule, DEBUG_ENV])


## A layer's rule (first-cascade reach, later-cascade reach, height bound; metres, 0 = never) as
## its global: world units, x / y from which distance on a caster is left out.
static func layer_uniform(rule: Vector3) -> Vector4:
	return Vector4(_reach_units(rule.x), _reach_units(rule.y), MapScale.to_units(rule.z), 0.0)


static func _reach_units(metres: float) -> float:
	return UNLIMITED if metres >= UNLIMITED else MapScale.to_units(metres)


## How far a caster and its shadow can reach in view depth per unit of its height, nearer to the
## camera than its base (x) and farther (y), for the camera's back axis `back` (basis.z: view depth
## = dot(camera - point, back)) and the unit vector towards the sun: the caster's top, a crown
## radius of half its height in any direction, and its shadow's tip on flat ground.
static func reach_per_height(back: Vector3, toward_sun: Vector3) -> Vector2:
	var tip := -Vector3(toward_sun.x, 0.0, toward_sun.z) / maxf(toward_sun.y, 0.05)
	# A point offset by v from the base changes the view depth by -dot(v, back).
	var top := -back.y
	var shadow := -tip.dot(back)
	return Vector2(0.5 + maxf(0.0, maxf(-top, -shadow)), 0.5 + maxf(0.0, maxf(top, shadow)))


## The cascade globals for `camera` (perspective; `aspect` = width / height of the viewport),
## called every frame while the rules are on.
static func update_view(camera: Camera3D, aspect: float) -> void:
	if not _on:
		return
	# Godot sizes the cascades on min(shadow max distance, camera far).
	var reach_end := minf(_max_distance, camera.far)
	var value := cascade_of(camera.fov, aspect, camera.near, reach_end, _split, _second_split)
	var reach := reach_per_height(camera.global_basis.z, _toward_sun)
	value.z = reach.x
	value.w = reach.y
	if not value.is_equal_approx(_cascade):
		_cascade = value
		RenderingServer.global_shader_parameter_set(CASCADE_GLOBAL, value)


## shadow_caster_cascade x, y (z, w: reach_per_height): the view depth where the first cascade
## ends and an orthographic width between the first and the second cascade's. Godot's two-split
## directional shadow (render_scene_cull, _light_instance_setup_directional_shadow): split i covers
## view depths [d_i, d_i+1] with d_0 = near and d_1 = near + split x (max - near); its light box is
## the sphere around the average of the slice's eight frustum corners through the farthest one
## (plus a texel and the penumbra each side), so the first cascade is always the narrower one.
## With four splits (battle look) the second one ends at `second_split`; the shaders treat the third
## and fourth like it: a caster whose shadow reaches past the first is drawn into all of them. A
## rule of their own saved only 0.5 ms in a forest with the battle look and sat in the vertex code:
## dropped.
static func cascade_of(
	fov_deg: float,
	aspect: float,
	near: float,
	max_distance: float,
	split: float,
	second_split := 1.0
) -> Vector4:
	var far := maxf(max_distance, near + 0.001)
	var first_end := near + split * (far - near)
	var first := slice_radius(fov_deg, aspect, near, first_end)
	var second := slice_radius(fov_deg, aspect, first_end, near + second_split * (far - near))
	return Vector4(first_end, 2.0 * sqrt(first * second), 0.0, 0.0)


## The radius of Godot's light sphere around the camera frustum slice [from, to] (view depth).
static func slice_radius(fov_deg: float, aspect: float, from: float, to: float) -> float:
	var half := tan(deg_to_rad(fov_deg) * 0.5)
	var corners: Array[Vector3] = []
	for depth in [from, to]:
		var y: float = depth * half
		var x: float = y * aspect
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				corners.append(Vector3(sx * x, sy * y, -depth))
	var center := Vector3.ZERO
	for corner in corners:
		center += corner
	center /= corners.size()
	var radius := 0.0
	for corner in corners:
		radius = maxf(radius, center.distance_to(corner))
	return radius


## The reach of an item of hand-over `phase` (0..1): its own point of the band (shader twin
## shadow_caster_reach).
static func reach_of(reach: float, phase: float) -> float:
	return reach * (1.0 + BAND * (2.0 * phase - 1.0))


## The GDScript twin of shadow_caster_skipped (shadow_caster.gdshaderinc): whether a caster at
## `origin` (hand-over `phase`) is left out of an orthographic shadow pass of width `ortho_width`
## (world units), for the main camera `camera`, the cascade globals `cascade` (off: y = 0) and the
## layer's `rule`.
static func skipped(
	origin: Vector3,
	phase: float,
	camera: Transform3D,
	ortho_width: float,
	cascade: Vector4,
	rule: Vector4
) -> bool:
	if cascade.y <= 0.0:
		return false
	var cam := camera.origin
	var depth := (cam - origin).dot(camera.basis.z)
	var camera_distance := origin.distance_to(cam)
	if ortho_width < cascade.y:
		return depth - rule.z * cascade.z > cascade.x or camera_distance >= reach_of(rule.x, phase)
	return depth + rule.z * cascade.w < cascade.x or camera_distance >= reach_of(rule.y, phase)
