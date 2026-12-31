// The tree lines and hedgerows of the real-scale countryside (TASK-253b, ADR 0041): the GLSL twin
// of TreeLines (src/presentation/tree_lines.gd, the reference the tests use), shared by the full
// trees' compute pass (tree_line_cells.glsl: they go to the forest's full-tree lists) and the far
// impostors (tree_line_impostor.gdshader). A tree is a pure function of its slot along a piece of
// line (seed, (slot, piece), salt: ScatterPolyline's polyline cells) and of the lattice height;
// the pieces' vertices and table are two float textures (TreeLines.vertex_image / piece_image).
// tests/unit/test_tree_lines.gd checks the constants below against the GDScript ones. Change both
// together. A compute pass declares the uniforms below as members of its block itself, defines
// scatter_line_vertex and includes vegetation_hash and scatter_polyline before this file.

const uint LINE_POINT_SALT = 31233u; // 0x7A01
const uint LINE_VALUE_SALT = 31234u; // 0x7A02
const uint LINE_NOISE_SALT = 31235u; // 0x7A03
const int LINE_PART_ALONG = 0;
const int LINE_PART_ACROSS = 1;
const int LINE_PART_SIZE = 0;
const int LINE_PART_HEIGHT = 1;
const int LINE_PART_SPECIES = 2;
const int LINE_PART_VARIANT = 3;
const int LINE_PART_YAW = 4;
const int LINE_PART_HUE = 5;
const int LINE_PART_VALUE = 6;
const int LINE_PART_SATURATION = 7;
const int LINE_PART_PHASE = 8;
const int LINE_PART_AUTUMN = 9;
const int LINE_PART_AUTUMN_HUE = 10;
const int LINE_PART_SPECK = 11;
const float LINE_HEIGHT_JITTER_MIN = 0.9;
const float LINE_HEIGHT_JITTER_SPAN = 0.2;
const int LINE_PIECE_SLOTS = 64;
const int LINE_GONE_BITS = 16;
const int LINE_TEXTURE_WIDTH = 1024;
const int LINE_BIRCH = 2;
const int LINE_OAK = 3;
const int LINE_ALDER = 4;
const int LINE_VARIANTS = 3;
// TreeSpecies: hue shift, value and saturation factors, the odd yellower tree.
const float LINE_HUE_SHIFT = 0.03;
const float LINE_VALUE_MIN = 0.85;
const float LINE_VALUE_MAX = 1.1;
const float LINE_SATURATION_MIN = 0.9;
const float LINE_SATURATION_MAX = 1.05;
const float LINE_AUTUMN_HUE_MIN = 0.04;
const float LINE_AUTUMN_HUE_MAX = 0.07;

#ifndef SCATTER_COMPUTE
#include "res://assets/shaders/vegetation_hash.gdshaderinc"
#include "res://assets/shaders/building_mask.gdshaderinc"
// TreeLines.bind: the seed, the per-kind tables (TreeLines.Kind, four a row), the textures.
uniform uint line_seed;
uniform int line_piece_count;
uniform vec4 line_spacing[2];
uniform vec4 line_width[2];
uniform vec4 line_size_min[2];
uniform vec4 line_size_max[2];
uniform vec4 line_birch[2];
uniform vec4 line_oak[2];
uniform vec4 line_jitter[2];
uniform vec4 line_crown[2];
uniform float line_noise_wavelength;
uniform float line_noise_share;
uniform float line_autumn;
uniform float line_min_ground;
uniform sampler2D line_vertices : filter_nearest, repeat_disable;
uniform sampler2D line_pieces : filter_nearest, repeat_disable;
// The drawn lattice: heights of (height_cells + 1)^2 vertices from height_origin, height_step apart.
uniform sampler2D heights : filter_nearest, repeat_disable;
uniform vec2 height_origin;
uniform float height_step;
uniform ivec2 height_cells;
uniform float water_surface;

// Vertex n of the pieces (x, z, distance from the piece's first vertex, 0).
vec4 scatter_line_vertex(int n) {
	return texelFetch(line_vertices, ivec2(n % LINE_TEXTURE_WIDTH, n / LINE_TEXTURE_WIDTH), 0);
}
#include "res://assets/shaders/scatter_polyline.gdshaderinc"
#endif

// Entry k (TreeLines.Kind) of a per-kind table.
float line_pick(vec4 table[2], int k) {
	return table[k / 4][k % 4];
}

// TerrainLattice.mesh_height_at
float tree_line_lattice(vec2 p) {
	float fx = clamp((p.x - height_origin.x) / height_step, 0.0, float(height_cells.x));
	float fz = clamp((p.y - height_origin.y) / height_step, 0.0, float(height_cells.y));
	int i = min(int(floor(fx)), height_cells.x - 1);
	int j = min(int(floor(fz)), height_cells.y - 1);
	float u = fx - float(i);
	float v = fz - float(j);
	float ha = texelFetch(heights, ivec2(i, j), 0).r;
	float hb = texelFetch(heights, ivec2(i + 1, j), 0).r;
	float hc = texelFetch(heights, ivec2(i, j + 1), 0).r;
	float h;
	if (u + v <= 1.0) {
		h = ha + u * (hb - ha) + v * (hc - ha);
	} else {
		float hd = texelFetch(heights, ivec2(i + 1, j + 1), 0).r;
		h = hd + (1.0 - u) * (hc - hd) + (1.0 - v) * (hb - hd);
	}
	return max(h, water_surface);
}

// TreeLines.bounds: centre x, z, radius of the tree feet, lattice height midway, of piece `piece`.
vec4 tree_line_bounds(int piece) {
	int n = line_piece_count + piece;
	return texelFetch(line_pieces, ivec2(n % LINE_TEXTURE_WIDTH, n / LINE_TEXTURE_WIDTH), 0);
}

#ifndef SCATTER_COMPUTE
// Whether a sphere (world centre, radius) may be seen by a pass of `view_projection` (projection x
// view): its distance to each side plane of the clip volume (perspective or orthographic).
bool tree_line_sphere_seen(mat4 view_projection, vec3 centre, float radius) {
	vec4 r0 = vec4(view_projection[0][0], view_projection[1][0], view_projection[2][0], view_projection[3][0]);
	vec4 r1 = vec4(view_projection[0][1], view_projection[1][1], view_projection[2][1], view_projection[3][1]);
	vec4 r3 = vec4(view_projection[0][3], view_projection[1][3], view_projection[2][3], view_projection[3][3]);
	vec4 planes[4] = vec4[4](r3 + r0, r3 - r0, r3 + r1, r3 - r1);
	for (int k = 0; k < 4; k++) {
		vec4 plane = planes[k];
		if (dot(plane.xyz, centre) + plane.w < -radius * length(plane.xyz)) {
			return false;
		}
	}
	return true;
}
#endif

// TreeLines.slot_point: x, z of the tree of slot `slot` of piece `piece` and its kind (z; -1: none).
vec3 tree_line_point(int piece, int slot) {
	vec4 entry = texelFetch(
		line_pieces, ivec2(piece % LINE_TEXTURE_WIDTH, piece / LINE_TEXTURE_WIDTH), 0
	);
	int kind = int(entry.z + 0.5);
	if (slot >= int(entry.w + 0.5)) {
		return vec3(0.0, 0.0, -1.0);
	}
	// TreeLines.is_gone
	int g = 2 * line_piece_count + piece;
	vec4 gone = texelFetch(line_pieces, ivec2(g % LINE_TEXTURE_WIDTH, g / LINE_TEXTURE_WIDTH), 0);
	if (((int(gone[slot / LINE_GONE_BITS] + 0.5) >> (slot % LINE_GONE_BITS)) & 1) != 0) {
		return vec3(0.0, 0.0, -1.0);
	}
	int first = int(entry.x + 0.5);
	int count = int(entry.y + 0.5);
	uint h = veg_cell_hash(line_seed, ivec2(slot, piece), LINE_POINT_SALT);
	float s = (float(slot) + 0.5 + line_pick(line_jitter, kind) * (veg_unit(h, LINE_PART_ALONG) - 0.5))
		* line_pick(line_spacing, kind);
	if (s > scatter_line_vertex(first + count - 1).z) {
		return vec3(0.0, 0.0, -1.0);
	}
	vec4 at = scatter_polyline_at(first, count, s);
	float offset = (veg_unit(h, LINE_PART_ACROSS) - 0.5) * line_pick(line_width, kind);
	return vec3(at.x + at.w * offset, at.y - at.z * offset, float(kind));
}

// TreeLines.uneven_top
float tree_line_top(vec2 p) {
	float n = veg_value_noise(line_seed, p, line_noise_wavelength, LINE_NOISE_SALT);
	return 1.0 + line_noise_share * (2.0 * n - 1.0);
}

// TreeLines.slot_tree after the point (tree_line_point): false when the slot holds no tree. The
// species (TreeSpecies.all() index), variant, crown size and height shares, yaw, the forest's
// INSTANCE_CUSTOM (hue, value, saturation, phase) and the size floor's roll.
bool tree_line_tree(
	int piece, int slot, vec2 p, int kind, out float ground, out int species, out int variant,
	out float size, out float height, out float yaw, out vec4 custom, out float speck
) {
	ground = tree_line_lattice(p);
	species = LINE_ALDER;
	variant = 0;
	size = 0.0;
	height = 0.0;
	yaw = 0.0;
	custom = vec4(0.0);
	speck = 0.0;
	// Off the buildings (TASK-195b).
	if (ground < line_min_ground || building_blocked(p)) {
		return false;
	}
	uint h = veg_cell_hash(line_seed, ivec2(slot, piece), LINE_VALUE_SALT);
	float roll = veg_unit(h, LINE_PART_SPECIES);
	if (roll < line_pick(line_birch, kind)) {
		species = LINE_BIRCH;
	} else if (roll < line_pick(line_oak, kind)) {
		species = LINE_OAK;
	}
	variant = min(int(veg_unit(h, LINE_PART_VARIANT) * float(LINE_VARIANTS)), LINE_VARIANTS - 1);
	size = mix(line_pick(line_size_min, kind), line_pick(line_size_max, kind), veg_unit(h, LINE_PART_SIZE));
	height = size * tree_line_top(p)
		* (LINE_HEIGHT_JITTER_MIN + LINE_HEIGHT_JITTER_SPAN * veg_unit(h, LINE_PART_HEIGHT));
	size *= line_pick(line_crown, kind);
	float hue = (veg_unit(h, LINE_PART_HUE) * 2.0 - 1.0) * LINE_HUE_SHIFT;
	if (veg_unit(h, LINE_PART_AUTUMN) < line_autumn) {
		hue = mix(LINE_AUTUMN_HUE_MIN, LINE_AUTUMN_HUE_MAX, veg_unit(h, LINE_PART_AUTUMN_HUE));
	}
	custom = vec4(
		hue,
		mix(LINE_VALUE_MIN, LINE_VALUE_MAX, veg_unit(h, LINE_PART_VALUE)),
		mix(LINE_SATURATION_MIN, LINE_SATURATION_MAX, veg_unit(h, LINE_PART_SATURATION)),
		veg_unit(h, LINE_PART_PHASE)
	);
	yaw = veg_unit(h, LINE_PART_YAW) * 6.2831853;
	speck = veg_unit(h, LINE_PART_SPECK);
	return true;
}
