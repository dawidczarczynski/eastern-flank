class_name GroundOverlay
extends RefCounted
## What everything drawn on the battle ground shares (unit marks, reach, ranges, targets, objective
## rings, the deployment area; TASK-057, TASK-355): it lies on the terrain without a lift, units and
## buildings cover it, grass and trees do not (assets/shaders/overlay_depth.gdshaderinc). `material`
## is the plain coloured one of the objective rings.

const SHADER := preload("res://assets/shaders/ground_overlay.gdshader")
## Overlays show through what rises at most this far above them: the tallest trees, not a hill.
const SEE_THROUGH_M := 40.0


## A new overlay material with `color` (alpha included).
static func material(color: Color) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = SHADER
	prepare(result)
	result.set_shader_parameter(&"albedo", color)
	return result


## Sets what every overlay shader needs on `overlay`.
static func prepare(overlay: ShaderMaterial) -> void:
	BuildingGround.ensure_globals()
	overlay.set_shader_parameter(&"see_through", MapScale.to_units(SEE_THROUGH_M))


static func set_color(overlay: ShaderMaterial, color: Color) -> void:
	overlay.set_shader_parameter(&"albedo", color)


static func color_of(overlay: ShaderMaterial) -> Color:
	return overlay.get_shader_parameter(&"albedo")
