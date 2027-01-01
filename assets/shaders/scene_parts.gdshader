shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// The boxes of SceneParts (TASK-317d): parapets, roof houses, vents, chimneys, aerials, canopies,
// steps, gutters and the paved strip along the walls. INSTANCE_CUSTOM: x SceneParts.Kind, y how far
// the box is drawn (world units), z the building's seed.
#include "res://assets/shaders/scene_parts.gdshaderinc"

varying vec3 v_metres;
varying flat vec3 v_size;
varying flat vec2 v_kind;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	v_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)) / units_per_m;
	v_metres = VERTEX * v_size;
	v_kind = vec2(INSTANCE_CUSTOM.x, INSTANCE_CUSTOM.z);
	if (distance(origin, MAIN_CAM_INV_VIEW_MATRIX[3].xyz) > INSTANCE_CUSTOM.y) {
		VERTEX = vec3(0.0);
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_face = NORMAL;
}

void fragment() {
	int kind = int(v_kind.x + 0.5);
	vec3 albedo = COLOR.rgb;
	bool top = v_face.y > 0.5;
	// Metres on the face: along it and up (or across).
	vec2 p = top ? v_metres.xz : vec2(abs(v_face.x) > 0.5 ? v_metres.z : v_metres.x, v_metres.y);
	vec2 fw = max(fwidth(p), vec2(1e-3));
	float rough = 0.9;
	float seed = v_kind.y;
	float smear = texture(wear_map, p / 5.3 + seed * vec2(7.0, 3.0) + v_world.xz * 0.37).b;
	float streaks = texture(wear_map, vec2(p.x / 7.0 + seed, clamp((v_size.y - p.y) / 3.0, 0.0, 1.0))).r;
	if (kind == 3) {
		rough = 0.5;
		albedo *= 0.85 + 0.35 * smear;
	} else {
		albedo *= mix(vec3(1.0), concrete(p), kind == 5 ? 0.35 : 0.8) * (1.0 + 0.45 * (smear - 0.43));
		if (!top) {
			albedo *= 1.0 - 0.45 * streaks;
		}
	}
	if (kind == 0 && top) {
		// The sheet metal cap.
		albedo = vec3(0.21, 0.208, 0.2) * (0.8 + 0.45 * smear);
		rough = 0.55;
	} else if (kind == 1) {
		if (top) {
			albedo = vec3(0.045, 0.044, 0.042) * (0.7 + 0.8 * smear);
		} else {
			// A door or louvres on every face, a roof edge.
			vec2 q = p - vec2(0.18 * v_size.x * (seed - 0.5), 0.95);
			vec2 inside = step(abs(q), vec2(0.42, 0.9));
			float slats = 0.7 + 0.3 * step(0.5, fract(p.y * 9.0)) * (1.0 - smoothstep(0.04, 0.09, fw.y));
			albedo = mix(albedo, vec3(0.09, 0.092, 0.09) * slats, inside.x * inside.y * step(1.9, v_size.y));
			albedo *= 1.0 - 0.4 * step(v_size.y - 0.18, p.y);
		}
	} else if (kind == 2 && top) {
		// Flues.
		float hole = step(abs(fract(p.x / 0.45) - 0.5), 0.3) * step(abs(p.y), 0.32 * v_size.z);
		albedo = mix(albedo * 0.8, vec3(0.012), hole);
	} else if (kind == 5) {
		if (top) {
			// Slabs half a metre wide with a kerb on the outer side (z away from the wall).
			float from_edge = min(v_metres.z + 0.5 * v_size.z, 9.0);
			vec2 slab = abs(fract(p * vec2(2.0, 2.0)) - 0.5) * 0.5;
			float seen = 1.0 - smoothstep(0.03, 0.12, max(fw.x, fw.y));
			float joint = max(step(0.238, slab.x), step(0.238, slab.y)) * seen;
			float tone = hash(floor(p * 2.0) + seed * 9.0);
			albedo *= 1.0 + 0.3 * (tone - 0.5) * seen;
			albedo *= 1.0 - 0.5 * joint;
			albedo = mix(albedo, vec3(0.27, 0.262, 0.245) * (0.8 + 0.4 * smear), step(from_edge, 0.13));
			albedo *= 1.0 - 0.45 * smoothstep(v_size.z - 0.5, v_size.z, from_edge);
			rough = 0.95;
		} else {
			albedo = vec3(0.2, 0.195, 0.18) * (0.8 + 0.4 * smear);
		}
	}
	finish(albedo, rough, VERTEX, NORMAL, VIEW, VIEW_MATRIX, ALBEDO, ROUGHNESS, EMISSION);
	SPECULAR = 0.3;
}
