// Shared by the boxes and the balconies of SceneParts (TASK-317d).
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/far_shadow.gdshaderinc"

uniform float units_per_m = 0.0069;
uniform sampler2D wear_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray albedo_rough : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float concrete_layer = 0.0;

varying vec3 v_world;
varying flat vec3 v_normal;
varying flat vec3 v_face;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Concrete over its own average, `p` in metres.
vec3 concrete(vec2 p) {
	vec3 average = textureLod(albedo_rough, vec3(0.5, 0.5, concrete_layer), 10.0).rgb;
	return clamp(texture(albedo_rough, vec3(p / 3.0, concrete_layer)).rgb / max(average, vec3(0.04)), 0.0, 3.0);
}

void finish(vec3 colour, float rough, vec3 vertex, vec3 normal, vec3 view, mat4 view_matrix,
		out vec3 albedo, out float roughness, out vec3 emission) {
	albedo = colour * cloud_shadow_factor(v_world.xz);
	roughness = rough;
	emission = far_shadow_emission(
			far_shadow_amount(v_world, -vertex.z), albedo, normal, view, view_matrix, rough, vec3(0.0));
}
