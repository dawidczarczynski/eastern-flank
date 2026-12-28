class_name BackdropCanopy
extends RefCounted
## The crown material of the forest canopy shells (assets/shaders/canopy.gdshader, ForestShell):
## the species colours of the active look.

const SHADER := preload("res://assets/shaders/canopy.gdshader")
const SPECIES: Array[StringName] = [&"pine", &"spruce", &"birch", &"oak", &"alder"]


## The crown material in the species colours of the active look.
static func material() -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = SceneGround.shader_of(SHADER)
	for species in SPECIES:
		result.set_shader_parameter(
			StringName("%s_color" % species),
			LookPreset.leaf_color(species, TreeField.LEAF_COLORS[species])
		)
	return result
