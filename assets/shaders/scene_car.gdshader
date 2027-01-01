shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// The parked cars of the battle look (TASK-317f, SceneCars): one mesh for every type. `shapes`
// holds place and Part (row 2 t), normal and mark (row 2 t + 1) of each vertex of type t
// (SceneCarModels.table); INSTANCE_CUSTOM: x type, y the car's seed, z where this car ends (world
// units). The near and the far model are drawn from two nodes: each folds away beyond (or before)
// `reach`, measured per car.
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/far_shadow.gdshaderinc"

const int PART_GLASS = 1;
const int PART_DARK = 2;
const int PART_WHEEL = 3;
const int PART_FRONT = 4;
const int PART_REAR = 5;

uniform sampler2D shapes : filter_nearest, repeat_disable;
// Drawn from .x to .y (world units from the camera).
uniform vec2 reach = vec2(0.0, 1000.0);
// Per type: length, width, height, belt; cowl, roof front, pillar, roof rear (from the bumper).
uniform vec4 car_size[8];
uniform vec4 car_marks[8];
// Front wheel, rear wheel (from the bumper), radius of a wheel, end of the side windows.
uniform vec4 car_wheels[8];

varying vec3 v_world;
varying vec3 v_place;
varying float v_mark;
varying flat int v_part;
varying flat int v_type;
varying flat float v_seed;

float hash1(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_type = int(INSTANCE_CUSTOM.x + 0.5);
	v_seed = INSTANCE_CUSTOM.y;
	int index = int(UV.x + 0.5);
	vec4 place = texelFetch(shapes, ivec2(index, v_type * 2), 0);
	vec4 turned = texelFetch(shapes, ivec2(index, v_type * 2 + 1), 0);
	v_place = place.xyz;
	v_part = int(place.w + 0.5);
	v_mark = turned.w;
	VERTEX = place.xyz;
	NORMAL = turned.xyz;
	float away = distance(MODEL_MATRIX[3].xyz, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	if (away < reach.x || away >= min(reach.y, INSTANCE_CUSTOM.z)) {
		VERTEX = vec3(0.0);
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// A line `wide` metres wide at distance `d`, fading out below a pixel `px`.
float line(float d, float wide, float px) {
	float w = max(wide * 0.5, px * 0.5);
	return (1.0 - smoothstep(w - px * 0.5, w + px * 0.5, abs(d))) * min(wide / max(px, 1e-4), 1.0);
}

// 1 inside the box of half size `half_size` round `middle`, soft over a pixel.
float in_box(vec2 p, vec2 middle, vec2 half_size, float px) {
	vec2 d = half_size - abs(p - middle);
	return clamp(min(d.x, d.y) / px + 0.5, 0.0, 1.0);
}

// The front (`front`) or the rear end at `beside` metres from the middle, `from_end` behind the
// bumper: lamps round the corners, grille or bumper, the number plate.
void car_end(bool front, vec4 size, float beside, float from_end, float px, inout vec3 albedo, inout float rough, inout float specular) {
	float half_wide = size.y * 0.5;
	float y = v_place.y;
	vec2 p = vec2(beside, y);
	float own = fract(float(v_type) * 0.37);
	float face = 1.0 - smoothstep(0.05, 0.08, from_end);
	if (front) {
		float top = size.w * 0.80;
		float lamp = in_box(p, vec2(half_wide * 0.86, top - 0.09), vec2(half_wide * mix(0.26, 0.20, own), 0.07), px);
		lamp *= 1.0 - smoothstep(0.30, 0.36, from_end);
		float eye = 1.0 - smoothstep(0.03, 0.045, distance(p, vec2(half_wide * 0.72, top - 0.09)));
		albedo = mix(albedo, mix(vec3(0.10, 0.105, 0.11), vec3(0.55), eye), lamp);
		rough = mix(rough, 0.08, lamp);
		specular = mix(specular, 0.7, lamp);
		// The grille between the lamps, the intake below, its bright rim.
		float grille = in_box(p, vec2(0.0, top - 0.10), vec2(half_wide * 0.50, 0.055), px) * face;
		float intake = in_box(p, vec2(0.0, 0.33), vec2(half_wide * 0.62, 0.06), px) * face;
		albedo = mix(albedo, vec3(0.30), in_box(p, vec2(0.0, top - 0.10), vec2(half_wide * 0.52, 0.07), px) * face * step(own, 0.7));
		albedo = mix(albedo, vec3(0.012), max(grille, intake));
		rough = mix(rough, 0.7, max(grille, intake));
	} else {
		float top = size.w - 0.08;
		float tall = mix(0.10, 0.20, step(0.45, own));
		float lamp = in_box(p, vec2(half_wide * 0.90, top - tall), vec2(half_wide * 0.20, tall), px);
		lamp *= 1.0 - smoothstep(0.18, 0.22, from_end);
		albedo = mix(albedo, vec3(0.20, 0.012, 0.010), lamp);
		rough = mix(rough, 0.1, lamp);
		specular = mix(specular, 0.7, lamp);
		// The lower half of the bumper is unpainted.
		albedo = mix(albedo, vec3(0.018), (1.0 - smoothstep(0.36, 0.37, y)) * (1.0 - smoothstep(0.35, 0.4, from_end)));
	}
	// A white plate, no text, its blue strip on the reader's left.
	float high = front ? 0.45 : 0.56;
	float plate = in_box(vec2(v_place.z, y), vec2(0.0, high), vec2(0.26, 0.057), px) * face;
	float strip = step(0.215, v_place.z * (front ? 1.0 : -1.0));
	albedo = mix(albedo, mix(vec3(0.50), vec3(0.02, 0.05, 0.22), strip), plate);
	rough = mix(rough, 0.5, plate);
}

void fragment() {
	vec4 size = car_size[v_type];
	vec4 marks = car_marks[v_type];
	vec4 wheels = car_wheels[v_type];
	float from_front = size.x * 0.5 - v_place.x;
	float to_rear = size.x - from_front;
	float beside = abs(v_place.z);
	float px = max(max(fwidth(v_place.x), max(fwidth(v_place.y), fwidth(v_place.z))), 0.001);
	float grime = hash1(vec2(v_seed * 31.0, 5.0));
	vec3 albedo = COLOR.rgb;
	// Clear coat over the paint: it mirrors a little, never so much that the colour is lost.
	float rough = 0.28;
	float specular = 0.4;
	if (v_part == PART_WHEEL) {
		float rim = 1.0 - smoothstep(0.64, 0.68, v_mark);
		vec2 hub = vec2(min(abs(from_front - wheels.x), abs(from_front - wheels.y)), v_place.y - wheels.z);
		float turn = atan(hub.y, hub.x) * (5.0 + 2.0 * floor(grime * 3.0)) / PI;
		float spokes = smoothstep(0.25, 0.45, abs(fract(turn) - 0.5) * 2.0);
		albedo = mix(vec3(0.014), vec3(0.20) * mix(1.0, 0.12 + 0.88 * spokes, step(0.18, v_mark)), rim);
		rough = mix(0.9, 0.45, rim);
		specular = 0.3;
	} else if (v_part == PART_DARK) {
		albedo = vec3(0.012);
		rough = 0.85;
		specular = 0.2;
	} else if (v_part == PART_GLASS) {
		// Dark inside with the seats a shade lighter; the pane mirrors the sky.
		albedo = vec3(0.010, 0.012, 0.013) + vec3(0.016) * step(v_place.y, size.w + 0.16);
		rough = 0.04;
		specular = 0.5;
		bool side = beside > size.y * 0.34 && from_front > marks.x + 0.1;
		if (side) {
			// Rubber round the panes, the pillars between them.
			float frame = max(line(from_front - marks.z, 0.10, px), line(from_front - marks.z - 0.98, 0.08, px));
			frame = max(frame, line(v_place.y - size.w, 0.035, px));
			albedo = mix(albedo, vec3(0.010), frame);
			rough = mix(rough, 0.6, frame);
			specular = mix(specular, 0.3, frame);
		}
	} else {
		if (from_front < 0.5 && v_place.y < size.w) {
			car_end(true, size, beside, from_front, px, albedo, rough, specular);
		} else if (to_rear < 0.5 && v_place.y < size.w) {
			car_end(false, size, beside, to_rear, px, albedo, rough, specular);
		}
		if (beside > size.y * 0.40 && v_part == 0) {
			// Doors: their gaps, the handles; the black lip of the arches and the sill.
			float gaps = line(from_front - marks.x - 0.12, 0.016, px);
			gaps = max(gaps, line(from_front - marks.z, 0.016, px));
			gaps = max(gaps, line(from_front - marks.z - 0.95, 0.016, px) * step(marks.z + 1.2, marks.w + 0.6) * step(marks.z + 1.0, wheels.w));
			gaps *= step(0.30, v_place.y) * step(v_place.y, size.w);
			albedo *= 1.0 - 0.85 * gaps;
			float handle = in_box(vec2(from_front, v_place.y), vec2(marks.z - 0.17, size.w - 0.13), vec2(0.09, 0.016), px);
			albedo *= 1.0 - 0.55 * handle;
			float hub = min(distance(vec2(from_front, v_place.y), vec2(wheels.x, wheels.z)), distance(vec2(from_front, v_place.y), vec2(wheels.y, wheels.z)));
			float lip = 1.0 - smoothstep(wheels.z + 0.075, wheels.z + 0.075 + max(px, 0.01), hub);
			lip = max(lip, 1.0 - smoothstep(0.29, 0.30, v_place.y));
			albedo = mix(albedo, vec3(0.016), lip);
			rough = mix(rough, 0.7, lip);
		} else if (v_part == 0 && v_place.y > size.z - 0.12) {
			// The roof gutters.
			albedo *= 1.0 - 0.5 * line(beside - size.y * 0.335, 0.02, px);
		} else if (v_part == 0 && from_front < marks.x) {
			// The edge of the bonnet and the cowl under the windscreen.
			float gap = max(line(beside - size.y * 0.40, 0.012, px), line(from_front - marks.x + 0.02, 0.07, px));
			albedo *= 1.0 - 0.8 * gap * step(0.42, from_front);
		}
		// Road dirt from below, more on some cars, and a film of dust over all of them.
		float dirt = (1.0 - smoothstep(0.25, 0.85, v_place.y)) * (0.15 + 0.5 * grime);
		albedo = mix(albedo, vec3(0.085, 0.074, 0.058), max(dirt, 0.08 * grime));
		rough = mix(rough + 0.2 * grime, 0.9, dirt);
		specular *= 1.0 - 0.6 * dirt;
	}
	albedo *= cloud_shadow_factor(v_world.xz);
	ALBEDO = albedo;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	SPECULAR = specular;
	EMISSION = far_shadow_emission(
			far_shadow_amount(v_world, -VERTEX.z), albedo, NORMAL, VIEW, VIEW_MATRIX, rough, vec3(0.0));
}
