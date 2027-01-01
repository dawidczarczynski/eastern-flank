#[compute]
#version 450

// The places and small plants of the towns (TASK-274c; TownPlacesField, CompactedScatterLayer).
// Without herb_pass one thread per slot of TownPlaces' pieces (window: x slot, y piece): graves,
// clipped hedges, sheds, props, flowers. With it one thread per metre round the camera: goldenrod
// and weeds; with lawn_pass one per 0.35 m: short grass (battle look). The rules are town_places.gdshaderinc (GDScript: TownPlaces.item, TownHerbs.cell_herb).
// Godot imports a .glsl again only when its own text changes: touch this header after a change of an
// include (last: lawns off the streets).

#include "res://assets/shaders/scatter_compute.gdshaderinc"
#include "res://assets/shaders/building_mask.gdshaderinc"

// TownPlacesField.List
const int LIST_STONE = 0;
const int LIST_CROSS = 1;
const int LIST_STONE_LITE = 2;
const int LIST_HEDGE = 3;
const int LIST_SHED = 4;
const int LIST_PROP = 5;
const int LIST_FLOWER = 6;
const int LIST_HERB = 7;
const int LIST_LAWN = 8;
// The tallest item (a shed, a climbing frame), metres.
const float TALLEST_M = 3.5;
// The last share of a range over which small plants sink away.
const float FADE_FROM = 0.75;

// TownPlacesField.BLOCK_FIELDS (Std430Block; tests/unit/test_town_places.gd checks the text).
layout(set = 0, binding = 3, std430) restrict readonly buffer TownPlacesBlock {
	uint place_seed;
	int place_piece_count;
	float metres_per_unit;
	float place_range;
	float grave_lite;
	float grave_share;
	float grave_cross_share;
	ivec2 grave_lap;
	vec2 hedge_size;
	vec2 bed_size;
	vec3 planter_size;
	float flower_range;
	vec2 flower_height;
	bool herb_pass;
	float herb_range;
	float herb_chance[6];
	float herb_patch;
	float herb_goldenrod;
	vec4 herb_heights;
	bool lawn_pass;
	float lawn_range;
	float lawn_chance;
	vec4 lawn_heights;
	bool worn_on;
	vec2 worn_corner_m;
	vec2 height_origin;
	float height_step;
	ivec2 height_cells;
	float water_surface;
	float min_ground;
	bool use_near;
	vec2 near_origin;
	float near_step;
	float damage_on;
	vec4 damage_rect;
	float damage_depth_max;
	bool town_on;
	vec2 town_origin;
	float town_per_unit;
	int town_habitat_by_zone[27];
	int town_habitat_by_place[7];
	int town_open_by_zone[9];
	float town_field_edge;
};

layout(set = 0, binding = 4) uniform sampler2D place_vertices;
layout(set = 0, binding = 5) uniform sampler2D place_pieces_map;
layout(set = 0, binding = 6) uniform sampler2D heights;
layout(set = 0, binding = 7) uniform sampler2D near_heights;
layout(set = 0, binding = 8) uniform sampler2D damage_map;
layout(set = 0, binding = 9) uniform sampler2D town_classes;
layout(set = 0, binding = 10) uniform sampler2D town_zones;
layout(set = 0, binding = 11) uniform sampler2D town_places;
layout(set = 0, binding = 12) uniform sampler2D town_keep_map;
layout(set = 0, binding = 13) uniform sampler2D town_houses;
layout(set = 0, binding = 14) uniform sampler2D worn_cells;
layout(set = 0, binding = 15) uniform sampler2D worn_list;

// Godot resolves no nested include in a .glsl.
#include "res://assets/shaders/forest_hash.gdshaderinc"
#include "res://assets/shaders/vegetation_hash.gdshaderinc"
#include "res://assets/shaders/damage_field.gdshaderinc"
#include "res://assets/shaders/near_height.gdshaderinc"
#include "res://assets/shaders/town_green.gdshaderinc"

vec4 scatter_line_vertex(int n) {
	return texelFetch(place_vertices, ivec2(n % 1024, n / 1024), 0);
}

#include "res://assets/shaders/scatter_polyline.gdshaderinc"
// WornPaths.inside (worn_paths.gdshaderinc without the noise of the edge).
float worn_inside(vec2 m) {
	float inside = -1e6;
	if (!worn_on) {
		return inside;
	}
	ivec2 cell = ivec2(floor((m - worn_corner_m) / 16.0));
	if (any(lessThan(cell, ivec2(0))) || any(greaterThanEqual(cell, textureSize(worn_cells, 0)))) {
		return inside;
	}
	int code = int(texelFetch(worn_cells, cell, 0).r + 0.5);
	for (int k = 0; k < code % 64; k++) {
		int at = (code / 64 + k) * 2;
		vec4 e = texelFetch(worn_list, ivec2(at & 2047, at >> 11), 0);
		float half_m = texelFetch(worn_list, ivec2((at + 1) & 2047, (at + 1) >> 11), 0).r;
		vec2 d = e.zw - e.xy;
		vec2 q = m - e.xy;
		inside = max(inside, half_m - length(q - d * clamp(dot(q, d) / max(dot(d, d), 1e-6), 0.0, 1.0)));
	}
	return inside;
}

#include "res://assets/shaders/town_places.gdshaderinc"

// tree_lines.gdshaderinc tree_line_lattice: the drawn lattice under p.
float place_lattice(vec2 p) {
	vec2 f = clamp((p - height_origin) / height_step, vec2(0.0), vec2(height_cells));
	ivec2 i = min(ivec2(floor(f)), height_cells - 1);
	vec2 t = f - vec2(i);
	float ha = texelFetch(heights, i, 0).r;
	float hb = texelFetch(heights, i + ivec2(1, 0), 0).r;
	float hc = texelFetch(heights, i + ivec2(0, 1), 0).r;
	float h = ha + t.x * (hb - ha) + t.y * (hc - ha);
	if (t.x + t.y > 1.0) {
		float hd = texelFetch(heights, i + ivec2(1, 1), 0).r;
		h = hd + (1.0 - t.x) * (hc - hd) + (1.0 - t.y) * (hb - hd);
	}
	return max(h, water_surface);
}

// The item at p into `list`; `size` metres per model unit, `lift` metres above the ground.
void put(int list, vec2 p, ivec2 id, float yaw, vec3 size, float lift, float height_m, vec4 custom) {
	float ground = place_lattice(p);
	if (ground < min_ground || building_blocked(p)) {
		return;
	}
	int state = damage_item_at(p, id);
	if (state == DAMAGE_REMOVED) {
		return;
	}
	if (state == DAMAGE_BURNT) {
		custom.y *= DAMAGE_BURNT_VALUE;
	}
	vec3 origin = vec3(p.x, near_drawn_ground(p, ground) + lift / metres_per_unit, p.y);
	if (!scatter_in_view(origin, height_m / metres_per_unit, max(max(size.x, size.z), 3.0) / metres_per_unit)) {
		return;
	}
	float c = cos(yaw);
	float s = sin(yaw);
	vec3 k = size / metres_per_unit;
	scatter_emit(list, mat3(vec3(c, 0.0, -s) * k.x, vec3(0.0, k.y, 0.0), vec3(s, 0.0, c) * k.z), origin, custom);
}

void herb(ivec2 cell, vec3 cam) {
	vec2 p = veg_point(veg_cell_hash(place_seed, cell, HERB_POINT_SALT), cell, scatter_camera.w, HERB_JITTER);
	float d = distance(p, cam.xz);
	if (d >= herb_range) {
		return;
	}
	int kind;
	float tall;
	float yaw;
	float tint;
	if (!herb_at(cell, p, kind, tall, yaw, tint)) {
		return;
	}
	tall *= 1.0 - smoothstep(herb_range * FADE_FROM, herb_range, d);
	put(LIST_HERB, p, cell, yaw, vec3(tall * 1.1, tall, tall * 1.1), 0.0, tall, vec4(float(kind), tint, 0.0, yaw));
}

void lawn(ivec2 cell, vec3 cam) {
	vec2 p = veg_point(veg_cell_hash(place_seed, cell, LAWN_POINT_SALT), cell, scatter_camera.w, LAWN_JITTER);
	float d = distance(p, cam.xz);
	if (d >= lawn_range) {
		return;
	}
	float rough;
	float tall;
	float yaw;
	float tint;
	if (!lawn_at(cell, p, rough, tall, yaw, tint)) {
		return;
	}
	float gone = smoothstep(lawn_range * 0.4, lawn_range, d);
	float wide = 0.34 + tall;
	tall *= 1.0 - 0.8 * gone;
	put(LIST_LAWN, p, cell, yaw, vec3(wide, tall, wide), -0.01, tall, vec4(rough, tint, gone, yaw));
}

void main() {
	ivec2 cell;
	if (!scatter_cell(cell)) {
		return;
	}
	vec3 cam = scatter_camera.xyz;
	if (lawn_pass) {
		lawn(cell, cam);
		return;
	}
	if (herb_pass) {
		herb(cell, cam);
		return;
	}
	int slot = cell.x;
	int piece = cell.y;
	if (piece >= place_piece_count) {
		return;
	}
	vec4 head = place_texel(piece);
	if (slot >= int(head.w)) {
		return;
	}
	int kind = int(head.z);
	float reach = kind == PLACE_FLOWER ? flower_range : place_range;
	vec4 around = place_texel(place_piece_count + piece);
	if (distance(around.xy, cam.xz) - around.z >= reach) {
		return;
	}
	vec2 p;
	float yaw;
	vec4 custom;
	vec3 size;
	float lift;
	if (!place_item(piece, slot, head, around, p, yaw, custom, size, lift)) {
		return;
	}
	float d = distance(p, cam.xz);
	if (d >= reach) {
		return;
	}
	ivec2 id = ivec2(slot, piece);
	if (kind == PLACE_STONE) {
		int list = d >= grave_lite ? LIST_STONE_LITE : (custom.r > 0.5 ? LIST_CROSS : LIST_STONE);
		put(list, p, id, yaw, size, 0.0, 1.6, custom);
	} else if (kind == PLACE_FLOWER) {
		size *= 1.0 - smoothstep(reach * FADE_FROM, reach, d);
		put(LIST_FLOWER, p, id, yaw, size, lift, size.y, custom);
	} else {
		int list = kind == PLACE_HEDGE ? LIST_HEDGE : (kind == PLACE_SHED ? LIST_SHED : LIST_PROP);
		put(list, p, id, yaw, size, 0.0, TALLEST_M, custom);
	}
}
