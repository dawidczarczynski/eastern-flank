class_name SpeckLook
extends RefCounted
## The far look of small vegetation items (TASK-253b): the shrub impostors and the tree-line
## impostors read as soft lit volumes from 300 m on, never as flat black dots.
##
## - albedo(): the impostor picture is speck_under x its colour at the base and speck_top x at the
##   crown top (a sunlit top lighter than the shaded underside), and its albedo luminance is at
##   least speck_min_luma (LookPreset.vegetation()).
## - size_floor(): an item never shrinks below speck_min_angle (radians, ~2 px at 720p): a smaller
##   one grows to that size and is kept with the share that keeps what the items cover – the
##   length along a line (1 dimension) or the area of scattered shrubs (2) – so the far view
##   thins instead of turning into dots.
##
## The GLSL twin: assets/shaders/speck_look.gdshaderinc (tests/unit/test_speck_look.gd checks it).

## Rec. 709 luminance weights (linear colour).
const LUMA := Vector3(0.2126, 0.7152, 0.0722)


## The share of the tree height at picture height `uv_y` of an impostor quad (0 at the base, 1 at
## the top, clamped): the quad spans from `below_base` x the height under the base to
## `vertical_span` - `below_base` over it (tree_impostor_view.gdshaderinc impostor_corner).
static func height_share(uv_y: float, vertical_span: float, below_base: float) -> float:
	return clampf((1.0 - uv_y) * vertical_span - below_base, 0.0, 1.0)


## The albedo of a speck pixel of linear colour `color` at `share` of the item's height: lighter
## towards the top (`under` .. `top` x), at least `min_luma` luminance (a black pixel turns into a
## dark grey-green of that luminance: the colour's own hue where it has one).
static func albedo(color: Color, share: float, top: float, under: float, min_luma: float) -> Color:
	var shade := lerpf(under, top, clampf(share, 0.0, 1.0))
	var c := Vector3(color.r, color.g, color.b) * shade
	var luma := c.dot(LUMA)
	if luma < min_luma:
		if luma <= 1.0e-6:
			c = Vector3(0.8, 1.0, 0.7) * (min_luma / Vector3(0.8, 1.0, 0.7).dot(LUMA))
		else:
			c *= min_luma / luma
	return Color(c.x, c.y, c.z, color.a)


## The size floor of an item `size` world units big at `distance` (world units): Vector2(the scale
## that brings it to `min_angle` x distance, at least 1; the share of such items to keep: 1 /
## scale for items along a line (`dims` 1), 1 / scale^2 for scattered ones (`dims` 2)).
static func size_floor(size: float, distance: float, min_angle: float, dims: int) -> Vector2:
	var least := min_angle * distance
	var scale := maxf(1.0, least / maxf(size, 1.0e-6))
	return Vector2(scale, 1.0 / pow(scale, dims))


## Whether an item with its own `roll` (a unit hash) stays at a keep share `keep`.
static func kept(roll: float, keep: float) -> bool:
	return roll < keep


## The speck uniforms of the active look (speck_look.gdshaderinc) on `material`.
static func bind(material: ShaderMaterial) -> void:
	var values := LookPreset.vegetation()
	for name: StringName in [&"speck_top", &"speck_under", &"speck_min_luma", &"speck_min_angle"]:
		material.set_shader_parameter(name, float(values[String(name)]))
