shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// The balconies of one column of a building of the battle look (TASK-317d, SceneParts.stack_mesh):
// six above each other, the ones over the instance's count folded away. INSTANCE_CUSTOM: x storey
// height (m), y balconies, z how far they are drawn (world units; the wall paints them beyond:
// building_scene.gdshaderinc), w the building's seed.
#include "res://assets/shaders/scene_parts.gdshaderinc"

// Washing, flower boxes, cupboards and dishes on some of them (TASK-317f, SceneParts.home_mesh,
// UV2.y from 2 on, drawn to home_reach): shares by kind, colours.
uniform vec4 scene_homes = vec4(0.0);
uniform vec4 scene_cloth[8];
uniform float home_reach = 2.0;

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
	if (UV2.y > 1.5) {
		// UV2.y: 2 + kind (washing, box, plants, cupboard, dish) + a part's number / 10.
		int kind = int(UV2.y) - 2;
		float place = dot(origin.xz, vec2(37.7, 81.9)) + UV2.x * 3.7;
		vec4 rolls = vec4(hash(vec2(place, 1.5)), hash(vec2(place, 2.5)), hash(vec2(place, 3.5)), hash(vec2(place, 4.5)));
		int by = kind == 0 ? 0 : (kind < 3 ? 1 : kind - 1);
		float piece = hash(vec2(place, UV2.y * 10.0));
		if (rolls[by] >= scene_homes[by] || (kind == 0 && piece < 0.25)
				|| distance(origin, MAIN_CAM_INV_VIEW_MATRIX[3].xyz) > home_reach) {
			VERTEX = vec3(0.0);
		} else if (kind == 0 && v_metres.y < 1.5) {
			VERTEX.y += 0.55 * piece - 0.15;
		}
		v_which.y = piece;
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = vec2(abs(v_face.x) > 0.5 ? v_metres.z : v_metres.x, abs(v_face.y) > 0.5 ? v_metres.z : v_metres.y);
	vec2 fw = max(fwidth(p), vec2(1e-3));
	float smear = texture(wear_map, p / 3.7 + v_which.y * 5.0).b;
	vec3 albedo;
	if (v_which.x > 1.5) {
		int kind = int(v_which.x) - 2;
		albedo = scene_cloth[int(v_which.y * 7.99)].rgb;
		if (kind == 1) {
			albedo = vec3(0.10, 0.055, 0.035);
		} else if (kind == 2) {
			float bloom = hash(floor(p / 0.07) + v_which.y * 31.0);
			albedo = mix(vec3(0.045, 0.075, 0.025), albedo, step(0.72, bloom));
		} else if (kind == 3) {
			albedo *= 0.6 * (1.0 - 0.5 * step(abs(p.x - 0.02), 0.012));
		} else if (kind == 4) {
			albedo = vec3(0.32, 0.32, 0.31);
		}
	} else if (v_which.x > 0.5) {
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
