#[compute]
#version 450

// The full trees of the tree lines and hedgerows (TASK-253b, ADR 0041; TreeLineField): a source
// of the forest's full-tree layer (CompactedScatterLayer.add_source), run in the same pass. One
// thread per slot of every piece of line (window: x slot, y piece) derives the slot's tree exactly
// as TreeLines.slot_tree / tree_line_impostor.gdshader do (tree_lines.gdshaderinc) and appends a
// tree inside its own point of the band around the forest's range to the forest's list of its
// model (species x variant), beyond its point of the lite band to its species' lite list - the
// forest_cells.glsl hand-over, judged by the distance of the impostor's base, so exactly one of
// the full tree and the impostor draws it. The GDScript reference: TreeLineField.full_trees_around.
// The same shader with impostor_pass set is the impostor pass of TreeLineField's own layer (one
// list: impostor() below).
// Godot imports a .glsl again only when its own text changes, not an include's: after a change of
// tree_lines.gdshaderinc, touch this header (last: crown factor, TASK-350).

#include "res://assets/shaders/scatter_compute.gdshaderinc"
#include "res://assets/shaders/building_mask.gdshaderinc"
// The building mask (TASK-195b): linear window layout; edit this line after changing the include.

// The forest's lists (forest_cells.glsl): MODELS near lists, then one lite list per species.
const int MODELS = 15;
const int LITE_FIRST = MODELS;

// TreeLineField.BLOCK_FIELDS (Std430Block; tests/unit/test_tree_lines.gd checks the text).
layout(set = 0, binding = 3, std430) restrict readonly buffer TreeLineBlock {
	uint line_seed;
	int line_piece_count;
	vec4 line_spacing[2];
	vec4 line_width[2];
	vec4 line_size_min[2];
	vec4 line_size_max[2];
	vec4 line_birch[2];
	vec4 line_oak[2];
	vec4 line_jitter[2];
	vec4 line_crown[2];
	float line_noise_wavelength;
	float line_noise_share;
	float line_autumn;
	float line_min_ground;
	vec2 height_origin;
	float height_step;
	ivec2 height_cells;
	float water_surface;
	bool use_near;
	vec2 near_origin;
	float near_step;
	float damage_on;
	vec4 damage_rect;
	float damage_depth_max;
	float full_cap;
	float band_share;
	float lite_from;
	float sink;
	float tree_sink;
	float top;
	vec2 line_scales[15];
	vec2 line_lite_scales[15];
	bool impostor_pass;
	float far_reach;
	float speck_min_angle;
	vec4 line_sizes[15];
};

layout(set = 0, binding = 4) uniform sampler2D line_vertices;
layout(set = 0, binding = 5) uniform sampler2D line_pieces;
layout(set = 0, binding = 6) uniform sampler2D heights;
layout(set = 0, binding = 7) uniform sampler2D near_heights;
layout(set = 0, binding = 8) uniform sampler2D damage_map;

// Godot resolves no nested include in a .glsl: tree_lines' own includes, in order.
#include "res://assets/shaders/forest_hash.gdshaderinc"
#include "res://assets/shaders/vegetation_hash.gdshaderinc"
#include "res://assets/shaders/damage_field.gdshaderinc"
#include "res://assets/shaders/near_height.gdshaderinc"

// Vertex n of the pieces (TreeLines.vertex_image: 1024 texels a row).
vec4 scatter_line_vertex(int n) {
	return texelFetch(line_vertices, ivec2(n % 1024, n / 1024), 0);
}

#include "res://assets/shaders/scatter_polyline.gdshaderinc"
#include "res://assets/shaders/tree_lines.gdshaderinc"
#include "res://assets/shaders/speck_look.gdshaderinc"

// The impostor pass (impostor_pass; TreeLineField's own layer, one list): every slot tree from its
// own point of the band around the full trees' range (full_cap; 0: no full trees) to its point of
// the band around far_reach, in view, grown to the speck floor (SpeckLook.size_floor, dims 1: the
// line keeps 1 / growth of its trees), as one quad of tree_line_impostor.gdshader: basis column x
// (quad width, quad height, yaw), y (atlas row, the lattice's rise over one height step in x and
// z), z (phase, species + 8 when burnt); custom (hue shift, value, saturation, 0).
void impostor(int piece, int slot, vec3 cam) {
	float band = band_share;
	float reach = far_reach * (1.0 + band);
	vec4 bounds = tree_line_bounds(piece);
	float nearest = max(distance(bounds.xy, cam.xz) - bounds.z - top, 0.0);
	if (nearest >= reach) {
		return;
	}
	// Every tree of the piece surely under the size floor's keep share: no polyline walk.
	uint value_hash = veg_cell_hash(line_seed, ivec2(slot, piece), LINE_VALUE_SALT);
	float speck = veg_unit(value_hash, LINE_PART_SPECK);
	if (speck >= speck_size_floor(top, nearest, speck_min_angle, 1).y) {
		return;
	}
	vec3 at = tree_line_point(piece, slot);
	if (at.z < 0.0) {
		return;
	}
	vec2 p = at.xy;
	if (distance(p, cam.xz) >= reach) {
		return;
	}
	float ground;
	int species;
	int variant;
	float size;
	float height;
	float yaw;
	vec4 custom;
	if (!tree_line_tree(piece, slot, p, int(at.z + 0.5), ground, species, variant, size, height, yaw, custom, speck)) {
		return;
	}
	float phase = custom.w;
	vec3 origin = vec3(p.x, ground - sink, p.y);
	float camera_distance = distance(origin, cam);
	// tree_impostor_view.gdshaderinc impostor_in_band (the full trees' end is full_cap).
	float lod_from = mix(full_cap * (1.0 - band), full_cap * (1.0 + band), phase);
	float lod_to = mix(far_reach * (1.0 - band), far_reach * (1.0 + band), phase);
	if (camera_distance < lod_from || camera_distance >= lod_to) {
		return;
	}
	int model = species * LINE_VARIANTS + variant;
	vec4 shape = line_sizes[model];
	float quad_width = shape.x * size;
	float quad_height = shape.y * height;
	vec2 grow = speck_size_floor(max(quad_width, quad_height), camera_distance, speck_min_angle, 1);
	if (speck >= grow.y) {
		return;
	}
	int damage_state = damage_item_at(p, ivec2(slot, piece));
	if (damage_state == DAMAGE_REMOVED) {
		return;
	}
	quad_width *= grow.x;
	quad_height *= grow.x;
	if (!scatter_in_view(origin, quad_height, quad_width * 0.5)) {
		return;
	}
	float rise_x = tree_line_lattice(p + vec2(height_step, 0.0)) - ground;
	float rise_z = tree_line_lattice(p + vec2(0.0, height_step)) - ground;
	float code = float(species) + (damage_state == DAMAGE_BURNT ? 8.0 : 0.0);
	mat3 m = mat3(
		vec3(quad_width, quad_height, yaw), vec3(shape.z, rise_x, rise_z), vec3(phase, code, 0.0)
	);
	scatter_emit(0, m, origin, vec4(custom.xyz, 0.0));
}

void main() {
	ivec2 cell;
	if (!scatter_cell(cell)) {
		return;
	}
	int slot = cell.x;
	int piece = cell.y;
	if (piece >= line_piece_count) {
		return;
	}
	vec3 cam = scatter_camera.xyz;
	if (impostor_pass) {
		impostor(piece, slot, cam);
		return;
	}
	// The whole piece beyond the full band (TreeLines.bounds): no polyline walk.
	vec4 bounds = tree_line_bounds(piece);
	if (distance(bounds.xy, cam.xz) - bounds.z >= full_cap * (1.0 + band_share)) {
		return;
	}
	vec3 at = tree_line_point(piece, slot);
	if (at.z < 0.0) {
		return;
	}
	vec2 p = at.xy;
	float band = band_share;
	// Beyond the full band on the ground plane already: no lattice lookups.
	if (distance(p, cam.xz) >= full_cap * (1.0 + band)) {
		return;
	}
	float ground;
	int species;
	int variant;
	float size;
	float height;
	float yaw;
	vec4 custom;
	float speck;
	if (!tree_line_tree(piece, slot, p, int(at.z + 0.5), ground, species, variant, size, height, yaw, custom, speck)) {
		return;
	}
	float phase = custom.w;
	// The hand-over to the impostors (forest_cells.glsl, impostor_in_band): this tree up to its own
	// point of the band, by the distance of the impostor's base.
	float lod_to = mix(full_cap * (1.0 - band), full_cap * (1.0 + band), phase);
	float judged = distance(vec3(p.x, ground - sink, p.y), cam);
	if (judged >= lod_to) {
		return;
	}
	bool lite = judged >= mix(lite_from * (1.0 - band), lite_from * (1.0 + band), phase);
	// The damage field (TASK-238): felled or charred by the tree's own threshold.
	int damage_state = damage_item_at(p, ivec2(slot, piece));
	if (damage_state == DAMAGE_REMOVED) {
		return;
	}
	vec3 origin = vec3(p.x, near_drawn_ground(p, ground) - tree_sink, p.y);
	// Out of the picture and its shadow too (the tallest line tree's bounds).
	if (!scatter_in_view(origin, top, top * 0.5)) {
		return;
	}
	int model = species * LINE_VARIANTS + variant;
	vec2 scale = lite ? line_lite_scales[model] : line_scales[model];
	if (damage_state == DAMAGE_BURNT) {
		custom.y *= DAMAGE_BURNT_VALUE;
		custom.z *= 0.25;
	}
	scatter_emit(
		lite ? LITE_FIRST + species : model, scatter_upright(yaw, size * scale.x, height * scale.y),
		origin, custom
	);
}
