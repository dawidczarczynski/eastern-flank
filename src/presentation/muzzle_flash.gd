class_name MuzzleFlash
extends Node3D
## The flash of a direct-fire gun (TASK-048): one FlashFx ball and, on HIGH graphics, one
## OmniLight3D, reused for every shot of the battle (shots play one at a time). Placed by fire(),
## then a pure function of the shot's age (pose) so the shot's tween can drive it.
## From afar a soft glow joins the ball (TASK-307): at least EffectSizes.GUN_GLOW_MIN_PIXELS across
## and lasting longer than the light, which washes out the ground round the gun. Close up, where
## the real flash is large enough, there is no glow; in between it comes in smoothly.

const FLASH_COLOR := Color("ffd28a")
const LIGHT_COLOR := Color("ffb060")
const LIGHT_ENERGY := 4.0
const LIGHT_RANGE := 2.0
const FLASH_TIME := 0.12
## The glow: its time, its brightness at the shot, and the growth by the pixel floor up to
## which there is none and from which it is fully there.
const GLOW_TIME := 0.3
const GLOW_ENERGY := 3.0
const GLOW_FROM_GROWTH := 2.0
const GLOW_FULL_GROWTH := 5.0
## Scale of the flash while warm_up() shows it (a speck in view, behind the loading screen).
const WARM_UP_SCALE := 0.01

## Real flash diameter, world units (EffectSizes.FLASH_M); FlashFx grows it when it would project
## below a few pixels.
var flash_size := 0.0

var _ball: FlashFx
var _light: OmniLight3D
var _glow: MeshInstance3D
var _glow_material: StandardMaterial3D


## A flash added to `parent`; the light only when `quality["fx_lights"]`. The battle warms it up
## behind the loading screen (warm_up / end_warm_up, TASK-240).
static func create(parent: Node, quality: Dictionary) -> MuzzleFlash:
	var flash := MuzzleFlash.new().setup(quality.get("fx_lights", false))
	flash.name = "MuzzleFlash"
	parent.add_child(flash)
	return flash


## Builds the ball (and the light when `with_light`), hidden. Returns self.
func setup(with_light: bool) -> MuzzleFlash:
	flash_size = EffectSizes.units(EffectSizes.FLASH_M)
	_ball = FlashFx.new().setup(FLASH_COLOR, flash_size, FLASH_TIME)
	add_child(_ball)
	_make_glow()
	if with_light:
		_light = OmniLight3D.new()
		_light.name = "Light"
		_light.light_color = LIGHT_COLOR
		_light.omni_range = LIGHT_RANGE
		_light.shadow_enabled = false
		add_child(_light)
	pose(-1.0)
	return self


## Shows a speck of the flash (and a faint light) at world `at` – a point in front of the camera
## while the loading screen covers the view – so its pipelines compile behind the loading screen,
## not at the first shot (TASK-240); end_warm_up() hides it again. Outside the tree (headless
## tests, a stage not shown yet) there is nothing to render, so it does nothing.
func warm_up(at: Vector3) -> void:
	if not is_inside_tree():
		return
	global_position = at
	pose(0.0)
	_ball.scale *= WARM_UP_SCALE
	_glow.visible = true  # its pipeline too, whatever the camera distance
	_glow.scale = Vector3.ONE * flash_size * WARM_UP_SCALE
	if _light != null:
		_light.light_energy = 0.01


## Hides the flash shown by warm_up() (idle, as before it).
func end_warm_up() -> void:
	pose(-1.0)


## Places the flash just in front of the muzzle at world `muzzle`, along the world bore direction.
func fire(muzzle: Vector3, bore_dir: Vector3) -> void:
	var at := muzzle + bore_dir.normalized() * flash_size * 0.5
	if is_inside_tree():
		global_position = at
	else:
		position = at


## Shows the flash `age` seconds after the shot (hidden before 0 and from FLASH_TIME on; its far
## glow: from GLOW_TIME on).
func pose(age: float) -> void:
	_ball.pose(age)
	_pose_glow(age)
	if _light == null:
		return
	var live := age >= 0.0 and age < FLASH_TIME
	_light.visible = live
	_light.light_energy = LIGHT_ENERGY * (1.0 - age / FLASH_TIME) if live else 0.0


## Strength 0..1 of the glow when the pixel floor draws it `growth` times the flash's real size.
static func glow_share(growth: float) -> float:
	return clampf((growth - GLOW_FROM_GROWTH) / (GLOW_FULL_GROWTH - GLOW_FROM_GROWTH), 0.0, 1.0)


func _pose_glow(age: float) -> void:
	_glow.visible = false
	if age < 0.0 or age >= GLOW_TIME or not is_inside_tree():
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var size := EffectSizes.pixel_floor_for(
		camera, global_position, flash_size, EffectSizes.GUN_GLOW_MIN_PIXELS
	)
	var v := age / GLOW_TIME
	var strength := glow_share(size / flash_size) * (1.0 - v * v)
	if strength <= 0.0:
		return
	_glow.visible = true
	_glow.scale = Vector3.ONE * size
	# Half its size towards the camera, so the ground does not cut its lower half.
	var towards := global_position.direction_to(camera.global_position)
	_glow.global_position = global_position + towards * size * 0.5
	var light := strength * GLOW_ENERGY
	_glow_material.albedo_color = Color(
		FLASH_COLOR.r * light, FLASH_COLOR.g * light, FLASH_COLOR.b * light, 1.0
	)


## A camera-facing additive quad, 1 unit wide, bright in the middle and fading to nothing.
func _make_glow() -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.25, 0.6, 1.0])
	gradient.colors = PackedColorArray(
		[Color(1, 1, 1), Color(0.6, 0.6, 0.6), Color(0.1, 0.1, 0.1), Color(0, 0, 0)]
	)
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	_glow_material = StandardMaterial3D.new()
	_glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_glow_material.billboard_keep_scale = true
	_glow_material.disable_fog = true
	_glow_material.albedo_texture = texture
	_glow = MeshInstance3D.new()
	_glow.name = "FarGlow"
	_glow.mesh = QuadMesh.new()
	_glow.material_override = _glow_material
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.visible = false
	add_child(_glow)
