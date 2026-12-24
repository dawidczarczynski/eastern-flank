class_name EffectSizes
extends RefCounted
## Real sizes of the battle effects (TASK-137): every effect is specified in metres and turned
## into world units through MapScale, so a flash, a dust puff, a crater or a track mark has the
## size of the real thing next to the real-size unit models (VisualScale). Hex rings, path dots
## and trajectories stay hex-sized stylisations and are not in here.
## Also the screen-size floor of an effect (pixel_floor): a flash of a few metres projects below
## a pixel from the default camera distance, so close up it is 1:1 and farther away it grows.

## Muzzle flash of a direct-fire gun, diameter (3-5 m).
const FLASH_M := 4.0
## Launch flash of a rocket tube (5-10 m) and the burst of its warhead.
const LAUNCH_FLASH_M := 7.0
const IMPACT_FLASH_M := 14.0
## Dust puff of a driving vehicle, birth and end of life (5-15 m).
const DUST_START_M := 5.0
const DUST_END_M := 15.0
## Exhaust puff, birth and end of life.
const EXHAUST_START_M := 1.5
const EXHAUST_END_M := 6.0
## Wreck smoke puff, birth and end of life (5-20 m); the column rises 4 s at this speed (60-100 m).
const SMOKE_START_M := 5.0
const SMOKE_END_M := 20.0
const SMOKE_RISE_MIN_MPS := 15.0
const SMOKE_RISE_MAX_MPS := 25.0
## Sideways push of the wind on the smoke, per unit of wind strength.
const SMOKE_WIND_MPS := 4.0
## Crater diameter (2-5 m).
const CRATER_MIN_M := 2.0
const CRATER_MAX_M := 5.0
## Scorch diameters: a shell's impact, a destroyed unit, the burnt ground under a wreck.
const IMPACT_SCORCH_M := 5.0
const DEATH_SCORCH_M := 10.0
const WRECK_BURNT_M := 20.0
## Width of the mark a tank's tracks / a launcher's wheels leave.
const TANK_TRACK_M := 3.7
const MLRS_TRACK_M := 2.9
## Rocket body, metres (4-8 m long).
const ROCKET_LENGTH_M := 6.0
## Rocket / shell impact (TASK-302), one puff's diameter at birth and end of life; the clouds are
## a little wider (SalvoFxPool throws the puffs apart): fireball ~20 m, smoke 30-50 m.
const FIRE_START_M := 4.0
const FIRE_END_M := 14.0
const IMPACT_SMOKE_START_M := 5.0
const IMPACT_SMOKE_END_M := 26.0
const DEBRIS_START_M := 1.0
const DEBRIS_END_M := 5.0
const DUST_RING_START_M := 2.5
const DUST_RING_END_M := 12.0
## Cloud behind a launching rocket (or in front of a firing gun).
const BACKBLAST_START_M := 3.0
const BACKBLAST_END_M := 22.0
## Flame of a rocket's motor as it leaves the tube.
const PLUME_LENGTH_M := 12.0
const PLUME_WIDTH_M := 1.5
## Reach of the light pulses.
const LAUNCH_LIGHT_RANGE_M := 50.0
const IMPACT_LIGHT_RANGE_M := 80.0
## Glow at a rocket's tail while its motor burns, and of a gun shell in flight.
const ROCKET_GLOW_M := 2.5
const SHELL_GLOW_M := 1.5
## Infantry fire: a rifle's muzzle flash, a bullet's puff, a tracer streak, and the anti-tank
## rocket (its launch flash, body, blast; its impact and back-blast particles are this fraction
## of an artillery rocket's).
const RIFLE_FLASH_M := 0.8
const BULLET_PUFF_M := 0.8
const TRACER_LENGTH_M := 7.0
const TRACER_WIDTH_M := 0.15
const TRACER_LIGHT_RANGE_M := 12.0
const AT_LAUNCH_FLASH_M := 3.0
const AT_ROCKET_LENGTH_M := 1.2
const AT_ROCKET_WIDTH_M := 0.3
const AT_BLAST_M := 6.0
const AT_LIGHT_RANGE_M := 40.0
const AT_IMPACT_SCALE := 0.4
## Pixel floors of a glow (diameter), a tracer streak's width, and impact smoke (a smoke puff
## stays readable as a column from the default camera distance: one puff of this width, its height
## over the ground grown by the same factor, TASK-307).
const GLOW_MIN_PIXELS := 3.0
const TRACER_MIN_PIXELS := 1.5
const SMOKE_MIN_PIXELS := 26.0
const DEBRIS_MIN_PIXELS := 2.0
## Smallest projected size (px) of a flash before it is grown, and the largest growth.
const FLASH_MIN_PIXELS := 6.0
## Smallest projected size (px) of the soft glow that marks a gun's shot from afar (MuzzleFlash,
## TASK-307): from 700 m it shows at a glance which vehicle fired.
const GUN_GLOW_MIN_PIXELS := 64.0
const MAX_GROWTH := 40.0


## `metres` in world units at the current MapScale.
static func units(metres: float) -> float:
	return MapScale.to_units(metres)


## World size of an effect `size` units across that projects at least `min_pixels` seen from
## `distance` units by a camera with vertical field of view `fov_degrees` on a viewport
## `viewport_height` px tall; the real size when it is bigger, at most `max_growth` times it.
## A missing camera (no fov or height) leaves the size alone.
static func pixel_floor(
	size: float,
	distance: float,
	fov_degrees: float,
	viewport_height: float,
	min_pixels := FLASH_MIN_PIXELS,
	max_growth := MAX_GROWTH
) -> float:
	if size <= 0.0 or distance <= 0.0 or fov_degrees <= 0.0 or viewport_height <= 0.0:
		return size
	var pixels_per_unit := viewport_height / (2.0 * distance * tan(deg_to_rad(fov_degrees) * 0.5))
	return clampf(min_pixels / pixels_per_unit, size, size * max_growth)


## pixel_floor() for `camera` looking at an effect at `at`; `size` without a camera.
static func pixel_floor_for(
	camera: Camera3D, at: Vector3, size: float, min_pixels := FLASH_MIN_PIXELS
) -> float:
	if camera == null or not camera.is_inside_tree():
		return size
	var height := camera.get_viewport().get_visible_rect().size.y
	var distance := camera.global_position.distance_to(at)
	return pixel_floor(size, distance, camera.fov, height, min_pixels)
