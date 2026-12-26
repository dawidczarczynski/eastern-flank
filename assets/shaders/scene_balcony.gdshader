shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// The balconies of one column of an ULTRA building (TASK-317d, SceneParts.stack_mesh): six above
// each other, the ones over the instance's count folded away. INSTANCE_CUSTOM: x storey height (m),
// y balconies, z how far they are drawn (world units; the wall paints them beyond:
// building_scene.gdshaderinc), w the building's seed.
#include "res://assets/shaders/scene_parts.gdshaderinc"

varying vec3 v_metres;
varying flat vec2 v_which;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), 1.0, length(MODEL_MATRIX[2].xyz) ) / vec3(units_per_m, 1.0, units_per_m);
	v_metres = VERTEX * size;
	v_which = vec2(UV2.y, hash(vec2(UV2.x + 0.5, dot(origin.xz, vec2(91.7, 53.3)))));
	v_face = NORMAL;
	v_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	VERTEX.y += UV2.x * INSTANCE_CUSTOM.x;
	if (UV2.x > INSTANCE_CUSTOM.y - 0.5 || distance(origin, MAIN_CAM_INV_VIEW_MATRIX[3].xyz) > INSTANCE_CUSTOM.z) {
		VERTEX = vec3(0.0);
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = vec2(abs(v_face.x) > 0.5 ? v_metres.z : v_metres.x, abs(v_face.y) > 0.5 ? v_metres.z : v_metres.y);
	vec2 fw = max(fwidth(p), vec2(1e-3));
	float smear = texture(wear_map, p / 3.7 + v_which.y * 5.0).b;
	vec3 albedo;
	if (v_which.x > 0.5) {
		albedo = COLOR.rgb * (0.85 + 0.3 * v_which.y);
		if (v_which.y > 0.84) {
			albedo = mix(albedo, vec3(0.3, 0.29, 0.26), 0.7);
		}
		float ribs = 0.5 + 0.5 * sin(p.x * 42.0);
		albedo *= 1.0 - 0.25 * ribs * (1.0 - smoothstep(0.04, 0.1, fw.x));
		albedo *= 1.0 + 0.4 * (smear - 0.43);
	} else {
		albedo = vec3(0.24, 0.235, 0.22) * concrete(p) * (1.0 + 0.6 * (smear - 0.43));
		if (v_face.y < -0.5) {
			albedo *= 0.8;
		}
	}
	finish(albedo, 0.85, VERTEX, NORMAL, VIEW, VIEW_MATRIX, ALBEDO, ROUGHNESS, EMISSION);
	SPECULAR = 0.3;
}
