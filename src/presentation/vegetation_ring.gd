class_name VegetationRing
extends RefCounted
## The edge of a near vegetation ring (TASK-249): how the standing crops (CropPlantField) and the
## near grass (GpuGrassField) end around the camera without a visible line. Nothing is dropped by a
## hash: every plant sinks into the ground over a wide band (`height_factor`: 1 up to `from_m`,
## 0 from `to_m` on, a smoothstep between) while its colour blends into the terrain colour under
## it (`blend` = 1 - height factor). A low-frequency world-space value noise moves the band by up
## to +-`noise_m` per point, so the band is no circle around the camera. The far grass band
## (GrassFar) grows in over the same band (`far_factor`), so the two always add up to one.
##
## The GDScript reference of assets/shaders/vegetation_ring.gdshaderinc (the same expression;
## tests/unit/test_vegetation_ring.gd fixes values and checks the include's constant). Distances
## and points in metres. Look data: LookPreset.vegetation() (crop_range_m / crop_fade_from,
## grass_range_m / grass_fade_from, ring_noise_m, ring_noise_wavelength_m); a quality with small
## chunk rings (LOW) scales the ring end, the band and the noise by ChunkRings.low_quality_factor.
## Cosmetic only: no GameState.rng.

## Salt of the band's value noise (VegetationHash.value_noise; one stream for every layer, so the
## crops and the grass end together).
const NOISE_SALT := 0x7A49

var seed_value := 0
## Full height up to here, none from `to_m` on (metres, without the noise).
var from_m := 30.0
var to_m := 60.0
## The most the noise moves the band (metres, either way) and its wavelength (metres).
var noise_m := 8.0
var wavelength_m := 40.0


func _init(seed_v := 0, from := 30.0, to := 60.0, noise := 8.0, wavelength := 40.0) -> void:
	seed_value = seed_v & 0xFFFFFFFF
	from_m = from
	to_m = to
	noise_m = noise
	wavelength_m = wavelength


## The ring of a layer (`prefix` "crop" or "grass": its `<prefix>_range_m` and `<prefix>_fade_from`
## in `values`, LookPreset.vegetation()) for the GraphicsQuality features `quality`: a quality with
## small chunk rings scales the ring end, the band and the noise together by the rings' LOW factor.
static func of(
	prefix: String, values: Dictionary, quality: Dictionary, seed_v: int
) -> VegetationRing:
	var k := quality_factor(quality)
	var to := float(values[prefix + "_range_m"]) * k
	return VegetationRing.new(
		seed_v,
		to * float(values[prefix + "_fade_from"]),
		to,
		float(values["ring_noise_m"]) * k,
		float(values["ring_noise_wavelength_m"])
	)


## The share of the ring a quality level keeps (1 on HIGH; ChunkRings.low_quality_factor where the
## chunk rings are small).
static func quality_factor(quality: Dictionary) -> float:
	if not bool(quality.get("small_chunk_rings", false)):
		return 1.0
	return ChunkRings.load_default().low_quality_factor


## The band's shift at `p_m` (metres): -noise_m .. +noise_m.
func shift_m(p_m: Vector2) -> float:
	if noise_m <= 0.0:
		return 0.0
	var n := VegetationHash.value_noise(seed_value, p_m.x, p_m.y, wavelength_m, NOISE_SALT)
	return (n - 0.5) * 2.0 * noise_m


## A plant's share of its height at `distance_m` from the camera, standing at `p_m`: 1 inside the
## band, 0 beyond it, smooth (and continuous in the distance) between.
func height_factor(distance_m: float, p_m: Vector2) -> float:
	if distance_m <= from_m - noise_m:
		return 1.0
	var s := shift_m(p_m)
	return 1.0 - smoothstep(from_m + s, to_m + s, distance_m)


## How far a plant's colour has blended into the terrain colour under it (0 inside, 1 at the end).
func blend(distance_m: float, p_m: Vector2) -> float:
	return 1.0 - height_factor(distance_m, p_m)


## The far grass band's share of its height over the same band: it grows in as the core sinks
## (height_factor + far_factor = 1 everywhere).
func far_factor(distance_m: float, p_m: Vector2) -> float:
	return 1.0 - height_factor(distance_m, p_m)


## The farthest a plant can still stand (metres): the ring end plus the noise.
func reach_m() -> float:
	return to_m + noise_m


## The nearest a plant can start to sink (metres).
func start_m() -> float:
	return from_m - noise_m


## The shader uniform (vegetation_ring.gdshaderinc): from, to, noise, wavelength (metres).
func uniform() -> Vector4:
	return Vector4(from_m, to_m, noise_m, wavelength_m)
