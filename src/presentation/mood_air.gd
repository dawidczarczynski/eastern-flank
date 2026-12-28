class_name MoodAir
extends Node3D
## Sky and air of a BattleMood on the ULTRA level (TASK-317b, ADR 0049): the cloud sky, the ambient
## light, the haze that thins as the camera climbs and the sun shafts between the clouds.
## BattleController calls `prepare` before anything reads the look and `attach` once the environment
## is set up; HIGH and LOW have no mood, `prepare(null)` puts the shipped look back.

const NODE := "MoodAir"
const SKY_SHADER := "res://assets/shaders/mood_sky.gdshader"
const SHAFT_SHADER := "res://assets/shaders/cloud_shafts.gdshader"
## How fast the haze distances grow with the camera's height over `haze_clear_height_m`.
const CLIMB_POWER := 0.7
## The sky reads its clouds' drift from a global (registered in project.godot): a changed material
## parameter (or TIME in the shader) would make Godot render the sky's light map anew every frame.
const SHIFT_GLOBAL := &"mood_cloud_shift"
const CAMERA_GLOBAL := &"mood_camera"

## How much of the lit air is laid over the sky: more turns the clouds to mud.
const SHAFT_SKY_SHARE := 0.35

## Instance id of the battle whose light is set (0: none).
static var _owner := 0
## The mood in use (null: the shipped look).
static var _current: BattleMood

var _mood: BattleMood
var _environment: Environment
var _drift := Vector2.ZERO


## Makes `mood` the look of everything built from now on (null: the shipped look).
## `battle` is the scene that will `release` it.
## `scene`: the ground and plants that go with it (TASK-317c, SceneLook; null: the shipped ones).
static func prepare(mood: BattleMood, battle: Object = null, scene: SceneLook = null) -> void:
	_owner = battle.get_instance_id() if battle != null else 0
	_current = mood
	SceneTrees.use(mood != null and scene != null)
	SceneGround.apply(scene if mood != null else null)
	SceneGround.light_units(mood if scene != null else null)
	SceneGround.weather(mood if scene != null else null)
	TownGreenRules.use(scene.town_green if mood != null and scene != null else null)
	if mood == null:
		LookPreset.set_mood({})
		return
	var values := mood.look()
	if scene != null:
		values.merge(scene.look())
	LookPreset.set_mood(values)


## The mood in use, null on HIGH and LOW.
static func current() -> BattleMood:
	return _current


## `battle` ends: the shipped look and the project's renderer settings come back for the menu, the
## unit catalog and the next battle, unless a later battle has set its own already.
static func release(battle: Object) -> void:
	if _owner != battle.get_instance_id():
		return
	prepare(null)
	GraphicsQuality.apply_renderer({})


## Puts the sky and the air of `mood` on `environment` under `battle`; removes an earlier one's.
static func attach(
	battle: Node, mood: BattleMood, environment: Environment, quality: Dictionary
) -> void:
	var old := battle.get_node_or_null(NODE)
	if old != null:
		battle.remove_child(old)
		old.queue_free()
	if mood == null:
		return
	var air := MoodAir.new()
	air.name = NODE
	air.process_mode = Node.PROCESS_MODE_ALWAYS  # also while the screenshot tool stops the battle
	air._mood = mood
	air._environment = environment
	battle.add_child(air)
	air._setup_sky()
	if quality.get("air_shafts", false) and mood.shaft_energy > 0.0:
		air._setup_shafts(quality)


func _setup_sky() -> void:
	RenderingServer.global_shader_parameter_set(SHIFT_GLOBAL, Vector2.ZERO)
	RenderingServer.global_shader_parameter_set(CAMERA_GLOBAL, Vector3.ZERO)
	var material := sky_material(_mood)
	_environment.sky.sky_material = material
	_environment.sky_rotation = Vector3.ZERO
	_environment.background_energy_multiplier = 1.0
	_environment.tonemap_exposure = _mood.exposure


## The sky of `mood`: its panorama in the mood's colours, its light map (the ambient light) from the
## mood's three ambient colours.
static func sky_material(mood: BattleMood) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load(SKY_SHADER)
	var values := cloud_values(mood)
	(
		values
		. merge(
			{
				"land_end": FarLand.MELT.y,
				"sun_color": mood.sun_color,
				"sun_dir": LookPreset.sun_toward(LookPreset.sun()),
				"ambient_zenith": mood.ambient_zenith,
				"ambient_horizon": mood.ambient_horizon,
				"ambient_ground": mood.ambient_ground,
				"ambient_energy": mood.ambient_energy,
				"ambient_sun": mood.ambient_sun,
			}
		)
	)
	for key: String in values:
		material.set_shader_parameter(key, values[key])
	return material


## The clouds of `mood` for mood_clouds.gdshaderinc: the sky and the lakes that mirror it.
static func cloud_values(mood: BattleMood) -> Dictionary:
	return {
		"panorama": mood.panorama,
		"turn": mood.panorama_turn_deg / 360.0,
		"levels": mood.panorama_levels,
		"own_color": mood.panorama_color,
		"lift": mood.panorama_lift,
		"base": deg_to_rad(mood.panorama_base_deg),
		"cloud_dark": mood.cloud_dark,
		"sky_mid": mood.sky_mid,
		"cloud_light": mood.cloud_light,
		"haze": mood.haze_color,
		"energy": mood.sky_energy,
		"horizon": Vector2(sin(deg_to_rad(mood.horizon_deg)), mood.horizon_light / mood.sky_energy),
		"cloud_height": MapScale.to_units(mood.cloud_height_m),
	}


func _setup_shafts(quality: Dictionary) -> void:
	# The shader reads the cloud shadows' globals: Godot compiles one that comes before them without
	# them for good. MapView.build, which registers them otherwise, runs later.
	CloudShadows.setup(quality.get("clouds", true))
	_environment.volumetric_fog_enabled = true
	# All of the lit air comes from the volume below; the sun's own share would ignore the clouds.
	_environment.volumetric_fog_density = 0.0
	_environment.volumetric_fog_length = MapScale.to_units(quality["air_shaft_range_m"])
	_environment.volumetric_fog_detail_spread = 1.0
	_environment.volumetric_fog_ambient_inject = 0.0
	_environment.volumetric_fog_sky_affect = SHAFT_SKY_SHARE
	var material := ShaderMaterial.new()
	material.shader = load(SHAFT_SHADER)
	material.set_shader_parameter(&"shaft_color", _mood.shaft_color)
	material.set_shader_parameter(&"shaft_energy", _mood.shaft_energy)
	material.set_shader_parameter(
		&"density", _mood.shaft_density_per_km * MapScale.metres_per_unit / 1000.0
	)
	material.set_shader_parameter(&"height", MapScale.to_units(_mood.shaft_height_m))
	material.set_shader_parameter(&"sun_dir", LookPreset.sun_toward(LookPreset.sun()))
	var volume := FogVolume.new()
	volume.name = "SunShafts"
	volume.shape = RenderingServer.FOG_VOLUME_SHAPE_WORLD
	volume.material = material
	add_child(volume)


## How much farther the haze reaches from a camera `height_m` above the ground.
static func climb_factor(height_m: float, clear_height_m: float) -> float:
	return pow(maxf(1.0, height_m / clear_height_m), CLIMB_POWER)


func _process(delta: float) -> void:
	# The same drift as cloud_shadow_factor (speed and direction; TIME there starts a little earlier).
	_drift += Wind.DIRECTION.normalized() * (CloudShadows.speed() * delta)
	RenderingServer.global_shader_parameter_set(SHIFT_GLOBAL, _drift)
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	RenderingServer.global_shader_parameter_set(CAMERA_GLOBAL, camera.global_position)
	var height_m := camera.global_position.y * MapScale.metres_per_unit
	var k := climb_factor(height_m, _mood.haze_clear_height_m)
	_environment.fog_depth_begin = MapScale.to_units(_mood.haze_begin_m) * k
	_environment.fog_depth_end = MapScale.to_units(_mood.haze_end_m) * k
