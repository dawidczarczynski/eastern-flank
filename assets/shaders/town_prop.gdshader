shader_type spatial;
render_mode specular_disabled;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// The hard places of the towns (TASK-274c; TownPlacesField, meshes TownPlaceMeshes): graves,
// clipped hedges, sheds, playground pieces, goals, planters. A compacted instance: an unused slot
// has a zero basis. INSTANCE_CUSTOM: r the part of the merged prop model, g the tint, b the colour
// roll. Shadows only in the near cascade and as far as the shrubs'.

#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#define SHADOW_CASTER_LAYER shadow_caster_shrubs
#include "res://assets/shaders/shadow_caster.gdshaderinc"

uniform float metres_per_unit = 144.34;

varying flat vec3 tint;
varying flat float leaf;
varying vec3 at_m;

// Granite, dark granite, terrazzo, sandstone.
vec3 stone_tint(float roll) {
	return roll < 0.35 ? vec3(1.0, 0.98, 0.95) : (roll < 0.6 ? vec3(0.32, 0.32, 0.34) : (roll < 0.85 ? vec3(1.35, 1.32, 1.25) : vec3(1.1, 0.85, 0.7)));
}

// Bare wood, green, brown-red, grey, blue paint.
vec3 shed_tint(float roll) {
	return roll < 0.4 ? vec3(1.0) : (roll < 0.6 ? vec3(0.45, 0.95, 0.7) : (roll < 0.75 ? vec3(1.25, 0.6, 0.55) : (roll < 0.9 ? vec3(1.3, 1.75, 2.6) : vec3(0.6, 1.1, 2.2))));
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 n = vec4(0.0);
	for (int k = 0; k < 4; k++) {
		vec3 c = i + vec3(float(k & 1), float(k >> 1), 0.0);
		float a = fract(sin(dot(c, vec3(12.99, 78.23, 37.72))) * 43758.55);
		float b = fract(sin(dot(c + vec3(0.0, 0.0, 1.0), vec3(12.99, 78.23, 37.72))) * 43758.55);
		n[k] = mix(a, b, f.z);
	}
	return mix(mix(n.x, n.y, f.x), mix(n.z, n.w, f.x), f.y);
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	bool gone = UV2.x >= 0.0 && abs(UV2.x - INSTANCE_CUSTOM.r) > 0.5;
	gone = gone || shadow_caster_skipped(origin, 0.5, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
	// Never in a later cascade.
	gone = gone || (shadow_caster_cascade.y > 0.0 && PROJECTION_MATRIX[3][3] > 0.5 && 2.0 / PROJECTION_MATRIX[0][0] >= shadow_caster_cascade.y);
	int role = int(COLOR.a * 4.0 + 0.5);
	leaf = role == 3 ? 1.0 : 0.0;
	tint = COLOR.rgb * INSTANCE_CUSTOM.g;
	if (role == 1) {
		tint *= stone_tint(INSTANCE_CUSTOM.b);
	} else if (role == 2) {
		tint *= shed_tint(INSTANCE_CUSTOM.b);
	}
	if (leaf > 0.5) {
		at_m = (origin - floor(origin) + mat3(MODEL_MATRIX) * VERTEX) * metres_per_unit;
	} else {
		at_m = VERTEX;
	}
	if (gone) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec3 colour = tint;
	if (leaf > 0.5) {
		// Dense foliage: leaves a hand wide, darker gaps, fading to the mean with distance.
		float px = max(length(fwidth(at_m)), 0.0001);
		float fine = mix(value_noise(at_m * 14.0), 0.5, clamp(px * 14.0 - 0.5, 0.0, 1.0));
		float broad = value_noise(at_m * 2.3);
		colour *= (0.45 + 1.1 * fine) * (0.75 + 0.5 * broad);
	}
	ALBEDO = colour * cloud_shadow_factor((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz);
	ROUGHNESS = 0.9;
}
