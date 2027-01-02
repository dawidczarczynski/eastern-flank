shader_type spatial;
render_mode world_vertex_coords, cull_disabled, specular_disabled;
// The far trees of the tree lines and hedgerows (TASK-253b, ADR 0041; TreeLineField): the quads
// the impostor pass of tree_line_cells.glsl appended (each tree once a pass, in its band, in view,
// grown to the speck floor), with their data in the instance transform: column x (quad width,
// height, yaw), column y (atlas row, the lattice's rise over one height step in x and z), column z
// (phase, species + 8 when burnt); INSTANCE_CUSTOM (hue shift, value, saturation). An unused slot
// has a zero column x and collapses to a point. The picture and its lighting: as the forest
// impostors (tree_impostor_view.gdshaderinc), with the speck look's lit top (speck_look).

#include "res://assets/shaders/forest_hash.gdshaderinc"
#include "res://assets/shaders/damage_field.gdshaderinc"
#include "res://assets/shaders/tree_impostor_view.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/far_shadow.gdshaderinc"
#include "res://assets/shaders/speck_look.gdshaderinc"
#define SHADOW_CASTER_LAYER shadow_caster_forest_impostors
#include "res://assets/shaders/shadow_caster.gdshaderinc"

// TreeSpecies.all(): pine, spruce, birch, oak, alder.
const int LINE_SPECIES = 5;

// Set by TreeLineField: the linear leaf colour per species; the lattice's height step (the ground
// normal from the pass's rises); the far end of the impostors (camera distance, world units: the
// pass reads it from this material).
uniform vec3 leaf_colors[LINE_SPECIES];
uniform float height_step = 1.0;
uniform float far_reach = 100.0;

vec3 rgb_to_hsv(vec3 c) {
	vec4 k = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, k.wz), vec4(c.gb, k.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1.0e-10)), d / (q.x + 1.0e-10), q.x);
}

vec3 hsv_to_rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

// TreeImpostors.tint (forest_impostor.gdshader tree_tint).
vec3 tree_tint(vec3 leaf, float hue, float value, float saturation) {
	vec3 hsv = rgb_to_hsv(leaf);
	vec3 shifted = hsv_to_rgb(
		vec3(fract(hsv.x - hue), clamp(hsv.y * saturation, 0.0, 1.0), hsv.z * value)
	);
	return clamp(shifted / max(leaf, vec3(0.02)), vec3(0.4), vec3(1.8));
}

void vertex() {
	tint = vec3(1.0);
	row = 0.0;
	view_position = 0.0;
	cut = 0.0;
	basis_x = vec3(1.0, 0.0, 0.0);
	basis_y = vec3(0.0, 1.0, 0.0);
	basis_z = vec3(0.0, 0.0, 1.0);
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 shape = MODEL_MATRIX[0].xyz;
	VERTEX = origin;
	float phase = MODEL_MATRIX[2].x;
	// A shadow cascade this tree's shadow cannot reach, or beyond the layer's reach (TASK-241).
	bool alive = dot(shape, shape) > 1.0e-12
		&& !shadow_caster_skipped(origin, phase, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
	if (alive) {
		row = MODEL_MATRIX[1].x;
		// The sun's shadow pass (orthographic) needs the card and its coverage only (TASK-241).
		bool shadow_pass = PROJECTION_MATRIX[3][3] > 0.5;
		if (!shadow_pass) {
			float code = MODEL_MATRIX[2].y;
			bool burnt = code >= 7.5;
			int species = clamp(int((burnt ? code - 8.0 : code) + 0.5), 0, LINE_SPECIES - 1);
			tint = tree_tint(leaf_colors[species], INSTANCE_CUSTOM.r, INSTANCE_CUSTOM.g, INSTANCE_CUSTOM.b);
			if (burnt) {
				tint = mix(vec3(dot(tint, vec3(0.333))), tint, 0.25) * DAMAGE_BURNT_VALUE * 2.0;
			}
		}
		float view;
		vec3 face = impostor_facing(origin, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX);
		VERTEX = impostor_corner(origin, face, shape.x, shape.y, shape.z, UV, view);
		view_position = view;
		cut = tree_cutaway(origin, shape.y, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
		if (cut >= 1.0) {
			VERTEX = origin;
		}
		if (!shadow_pass) {
			vec3 ground_normal = normalize(vec3(-MODEL_MATRIX[1].y, height_step, -MODEL_MATRIX[1].z));
			vec3 bx;
			vec3 by;
			vec3 bz;
			impostor_basis(origin, MAIN_CAM_INV_VIEW_MATRIX[3].xyz, ground_normal, bx, by, bz);
			basis_x = bx;
			basis_y = by;
			basis_z = bz;
			NORMAL = bz;
		}
	}
}

void fragment() {
	if (PROJECTION_MATRIX[3][3] > 0.5) {
		// The sun's shadow pass (orthographic): the card's coverage only (TASK-241).
		if (impostor_coverage(UV) < 0.5) {
			discard;
		}
	} else {
		vec4 color = impostor_color(UV);
		if (color.a < 0.5 || tree_cutaway_hides(cut, FRAGCOORD.xy, TIME)) {
			discard;
		}
		vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		// The speck look (TASK-253b): a lighter crown top, never black.
		float share = speck_height_share(UV.y, vertical_span, below_base);
		vec3 albedo = speck_albedo(color.rgb, share) * cloud_shadow_factor(world.xz);
		vec3 normal = normalize((VIEW_MATRIX * vec4(impostor_world_normal(UV), 0.0)).xyz);
		vec3 backlight = color.rgb * backlight_strength;
		ALBEDO = albedo;
		NORMAL = normal;
		ROUGHNESS = 0.85;
		BACKLIGHT = backlight;
		SPECULAR = scene_leaf_specular;
		// Baked far sun shadow beyond the real cascades (TASK-234, far_shadow.gdshaderinc).
		vec3 far_receiver = world + vec3(0.0, far_shadow_canopy_rise, 0.0);
		float far_amount = far_shadow_amount(far_receiver, -VERTEX.z);
		EMISSION = far_shadow_emission(far_amount, albedo, normal, VIEW, VIEW_MATRIX, 0.85, backlight);
	}
}
