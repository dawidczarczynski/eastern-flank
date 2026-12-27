class_name SceneGround
extends RefCounted
## Hands the ground and street colours of SceneLook to the shaders (TASK-317c, ULTRA):
## assets/shaders/scene_ground.gdshaderinc. Its global uniforms are registered in project.godot, so
## they exist before any shader is compiled; there they are switched off, which is HIGH and LOW.

const TONE := &"scene_ground_tone"
const GREEN := &"scene_ground_green"
const EARTH := &"scene_ground_earth"
const STREET := &"scene_street"
const LEAF := &"scene_leaf_specular"
const UNIT_LIGHT := &"scene_unit_light"
const UNIT_REACH := &"scene_unit_reach"
const UNIT_PAINT := &"scene_unit_paint"
## The preprocessor name a shader's ULTRA variant is compiled with (shader_of).
const DEFINE := "#define SCENE_LOOK\n"

static var _on := false
static var _look: SceneLook
static var _variants: Dictionary[Shader, Shader] = {}


## Sets the colours of `look`; null switches them off.
static func apply(look: SceneLook) -> void:
	_on = look != null
	_look = look
	TownPavingMesh.end_fade_m = look.end_fade_m if _on else TownPavingMesh.EDGE_M
	var values := values_of(look)
	for key: StringName in values:
		RenderingServer.global_shader_parameter_set(key, values[key])


## Sets how units stand out in `mood` (TASK-317f); null switches it off.
static func light_units(mood: BattleMood) -> void:
	var values := unit_values(mood)
	for key: StringName in values:
		RenderingServer.global_shader_parameter_set(key, values[key])


## The globals of unit_paint.gdshader for `mood`: light, edge, colourless edge, tone; the distances
## in world units and the colour of that light; knee, middle and hue of the paint.
static func unit_values(mood: BattleMood) -> Dictionary:
	if mood == null:
		return {
			UNIT_LIGHT: Vector4(0, 0, 0, 0.1),
			UNIT_REACH: Vector4(0.2, 1.8, 1, 0),
			UNIT_PAINT: Vector4(1000, 0, 1, 0),
		}
	return {
		UNIT_LIGHT:
		Vector4(mood.unit_light, mood.unit_edge, mood.unit_sky_edge, mood.unit_light_tone),
		UNIT_REACH:
		Vector4(
			MapScale.to_units(mood.unit_light_from_m),
			MapScale.to_units(mood.unit_light_full_m),
			mood.unit_light_color,
			0.0
		),
		UNIT_PAINT: Vector4(mood.unit_paint_knee, mood.unit_paint_mid, mood.unit_paint_hue, 0.0),
	}


## The water of the look in use (TASK-317e), null on HIGH and LOW.
static func water() -> SceneWater:
	return _look.water if _look != null else null


## The cars and small things of the look in use (TASK-317f), null on HIGH and LOW.
static func life() -> SceneLife:
	return _look.life if _look != null else null


## `shader` itself, or while the look is on its variant with SCENE_LOOK defined. For vertex shaders
## where even an untaken branch costs HIGH (the standing crops); others test scene_ground_tone.w.
static func shader_of(shader: Shader) -> Shader:
	return variant_of(shader) if _on else shader


## `shader` compiled with SCENE_LOOK, made once.
static func variant_of(shader: Shader) -> Shader:
	if not _variants.has(shader):
		var variant := Shader.new()
		variant.code = DEFINE + shader.code
		_variants[shader] = variant
	return _variants[shader]


## Whether `shader` is `base` or its ULTRA variant.
static func is_variant(shader: Shader, base: Shader) -> bool:
	return shader == base or (shader != null and shader == _variants.get(base))


## The globals for `look` (null: off).
static func values_of(look: SceneLook) -> Dictionary:
	if look == null:
		return {TONE: Vector4(1, 1, 1, 0), STREET: Vector4(1, 1, 0, 0), LEAF: 0.5}
	var green := look.ground_green.srgb_to_linear()
	var earth := look.ground_earth.srgb_to_linear()
	return {
		TONE: Vector4(look.ground_gain, look.ground_knee, look.ground_own_hue, 1.0),
		GREEN: Vector4(green.r, green.g, green.b, look.ground_swing),
		EARTH: Vector4(earth.r, earth.g, earth.b, MapScale.metres_per_unit),
		STREET: Vector4(look.asphalt_gain, look.paving_gain, look.street_wear, look.kerb_dirt_m),
		LEAF: look.leaf_specular,
	}
