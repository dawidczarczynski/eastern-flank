// The body of the shrub impostor shaders (TASK-217a; TASK-236): shrub_impostor.gdshader derives
// the shrub of every cell of its chunk in the vertex shader, shrub_impostor_compacted.gdshader
// (COMPACTED_IMPOSTORS) draws the shrubs the compute pass appended. Same picture, tint and light.

#include "res://assets/shaders/shrub_rules.gdshaderinc"
#include "res://assets/shaders/tree_impostor_view.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/speck_look.gdshaderinc"

// First cell (x, z) and cell counts (x, z) of the chunk.
instance uniform vec4 cells;

// Set by ShrubField: the source of every kind; per source x variant (crown width and height at
// scale 1, atlas row, quad width per unit of crown width); the linear leaf colour each source's
// picture was baked in; the hand-over and far ends (camera distances, world units); the sink;
// burnt / gone shrubs come from the damage field (TASK-238).
uniform int kind_source[6];
uniform vec4 source_sizes[12];
uniform vec3 source_leaf[4];
uniform float mesh_reach = 1.0;
uniform float impostor_reach = 10.0;
uniform float sink = 0.0;

vec3 shrub_rgb_to_hsv(vec3 c) {
	vec4 k = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, k.wz), vec4(c.gb, k.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1.0e-10)), d / (q.x + 1.0e-10), q.x);
}

vec3 shrub_hsv_to_rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

// The kind colour shifted by the shrub's variation (as foliage_body.gdshaderinc does for the
// mesh), over the colour the source's picture was baked in.
vec3 shrub_tint(vec3 kind_color, vec3 leaf, float hue, float value) {
	vec3 hsv = shrub_rgb_to_hsv(kind_color);
	vec3 shifted = shrub_hsv_to_rgb(vec3(fract(hsv.x - hue), hsv.y, hsv.z * value));
	// A charred shrub (value x DAMAGE_BURNT_VALUE, damage field) goes below the clamp's floor.
	return clamp(shifted / max(leaf, vec3(0.02)), vec3(0.3), vec3(2.5)) * min(1.0, value * 4.0);
}

#ifdef COMPACTED_IMPOSTORS
// The compacted impostors (TASK-236, shrub_impostor_compacted.gdshader): an instance is a shrub
// appended by shrub_cells.glsl (impostor pass) with its data in the instance transform: column x
// (quad width, height, yaw), column y (atlas row, the lattice's rise over one height step in x
// and z), the origin; INSTANCE_CUSTOM (hue shift, value factor, kind, source). An unused slot has
// a zero column x and collapses to a point. The pass decided the hand-over band and the view.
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
	if (dot(shape, shape) > 1.0e-12) {
		vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
		float height = shape.y;
		row = MODEL_MATRIX[1].x;
		int kind = clamp(int(INSTANCE_CUSTOM.b + 0.5), 0, 5);
		int source = clamp(int(INSTANCE_CUSTOM.a + 0.5), 0, 3);
		tint = shrub_tint(kind_colors[kind], source_leaf[source], INSTANCE_CUSTOM.r, INSTANCE_CUSTOM.g);
		float view;
		vec3 face = impostor_facing(origin, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX);
		VERTEX = impostor_corner(origin, face, shape.x, height, shape.z, UV, view);
		view_position = view;
		cut = tree_cutaway(origin, height, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
		if (cut >= 1.0) {
			VERTEX = origin;
		}
		vec3 ground_normal = normalize(vec3(-MODEL_MATRIX[1].y, height_step, -MODEL_MATRIX[1].z));
		vec3 bx;
		vec3 by;
		vec3 bz;
		impostor_basis(origin, cam, ground_normal, bx, by, bz);
		basis_x = bx;
		basis_y = by;
		basis_z = bz;
		NORMAL = bz;
	}
}
#else
void vertex() {
	ivec2 cell;
	bool alive = veg_instance_cell(INSTANCE_ID, cells, cell);
	vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	vec2 p = shrub_point(cell);
	float far_end = impostor_reach * (1.0 + band_share);
	// Outside both bands on the ground plane already: no texture reads.
	float flat_distance = distance(p, cam.xz);
	alive = alive && flat_distance < far_end;
	float ground = 0.0;
	int kind = 0;
	float height = 0.0;
	float width = 0.0;
	float yaw = 0.0;
	float hue = 0.0;
	float value = 1.0;
	float phase = 0.0;
	if (alive) {
		alive = shrub_at(cell, p, ground, kind, height, width, yaw, hue, value, phase);
	}
	// The damage field (TASK-238): gone or charred by the shrub's own threshold.
	int damage_state = alive ? damage_item_at(p, cell) : DAMAGE_INTACT;
	alive = alive && damage_state != DAMAGE_REMOVED;
	if (damage_state == DAMAGE_BURNT) {
		value *= DAMAGE_BURNT_VALUE;
	}
	vec3 origin = vec3(p.x, alive ? shrub_drawn_ground(p, ground) - sink : 0.0, p.y);
	tint = vec3(1.0);
	row = 0.0;
	view_position = 0.0;
	cut = 0.0;
	basis_x = vec3(1.0, 0.0, 0.0);
	basis_y = vec3(0.0, 1.0, 0.0);
	basis_z = vec3(0.0, 0.0, 1.0);
	VERTEX = origin;
	float camera_distance = distance(origin, cam);
	// The size floor (TASK-253b, SpeckLook.size_floor): grows to speck_min_angle, thins by area.
	vec2 grow = speck_size_floor(max(height, width), camera_distance, speck_min_angle, 2);
	alive = alive
		&& veg_unit(veg_cell_hash(shrub_seed, cell, SHRUB_VALUE_SALT), SHRUB_PART_SPECK) < grow.y;
	height *= grow.x;
	width *= grow.x;
	if (alive && impostor_in_band(camera_distance, mesh_reach, impostor_reach, phase)) {
		int source = kind_source[kind];
		vec4 size = source_sizes[source * SHRUB_VARIANTS + shrub_variant(cell)];
		row = size.z;
		tint = shrub_tint(kind_colors[kind], source_leaf[source], hue, value);
		float view;
		vec3 face = impostor_facing(origin, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX);
		VERTEX = impostor_corner(origin, face, width * size.w, height, yaw, UV, view);
		view_position = view;
		cut = tree_cutaway(origin, height, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
		if (cut >= 1.0) {
			VERTEX = origin;
		}
		float dx = shrub_lattice_height(p + vec2(height_step, 0.0)) - ground;
		float dz = shrub_lattice_height(p + vec2(0.0, height_step)) - ground;
		vec3 ground_normal = normalize(vec3(-dx, height_step, -dz));
		vec3 bx;
		vec3 by;
		vec3 bz;
		impostor_basis(origin, cam, ground_normal, bx, by, bz);
		basis_x = bx;
		basis_y = by;
		basis_z = bz;
		NORMAL = bz;
	}
}
#endif

void fragment() {
	vec4 color = impostor_color(UV);
	if (color.a < 0.5 || tree_cutaway_hides(cut, FRAGCOORD.xy, TIME)) {
		discard;
	}
	// The speck look (TASK-253b): a lit top over a shaded base, never black.
	vec3 albedo = speck_albedo(color.rgb, speck_height_share(UV.y, vertical_span, below_base));
	ALBEDO = albedo * cloud_shadow_factor((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz);
	NORMAL = normalize((VIEW_MATRIX * vec4(impostor_world_normal(UV), 0.0)).xyz);
	ROUGHNESS = 0.85;
	SPECULAR = scene_leaf_specular;
	BACKLIGHT = albedo * backlight_strength;
}
