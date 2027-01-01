shader_type spatial;
render_mode specular_disabled;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// The GPU-placed road furniture (TASK-218a, ADR 0042): guardrails, median barriers, noise screens,
// signs, street lights, delineators and zebra stripes. A chunk and kind is a MultiMesh of identity
// instances without data; every instance is one item and finds its stretch (binary search over
// the stretch headers of `data`), its distance along the road (first + k * step + hashed jitter)
// and the road's point and direction there (binary search over the stretch's vertices) right
// here - road_furniture_items.gd (RoadFurnitureItems) is the GDScript twin. Items that do not stand
// were never counted: a stretch only holds items the planner placed. The node sits at the origin
// and the mesh is placed in world coordinates.
//
// Local frame of the mesh: +X along the road (the direction of travel on the right side, against it
// on the left side, so the frame stays right-handed), +Y up, +Z away from the road centre.

#include "res://assets/shaders/forest_hash.gdshaderinc"
#include "res://assets/shaders/building_mask.gdshaderinc"
#include "res://assets/shaders/scene_ground.gdshaderinc"

uniform sampler2D data : filter_nearest, repeat_disable;
uniform sampler2D sign_atlas : filter_linear_mipmap, repeat_disable;
uniform int slice_count = 0;
uniform int tile_columns = 4;
uniform float units_per_m = 1.0;
uniform uint seed_value = 0u;
uniform uint salt = 0u;
// 1: the mesh follows the slope of the road (rails, barriers, zebra), 0: stands upright.
uniform float pitch = 0.0;
// The zebra mesh spans -1..1 across the road: scaled by the stretch's param (half width, m).
uniform bool across_scaled = false;
uniform bool is_sign = false;
// The mesh holds several things, UV.x names each vertex's: an item draws the one its stretch's
// param names (TASK-274d).
uniform bool is_set = false;
uniform float roughness_value = 0.7;
uniform float metallic_value = 0.0;
uniform vec3 tint = vec3(1.0);

varying flat float v_tile;
varying flat float v_plate;
varying vec2 v_uv;

const int HEADER_TEXELS = 4;
const int WIDTH = 256;

vec4 fetch(int i) {
	return texelFetch(data, ivec2(i % WIDTH, i / WIDTH), 0);
}

// The sign id of the item: the (hash x set bits)-th set bit of the stretch's mask
// (RoadFurnitureItems.sign_type).
int pick_sign(int mask, uint h) {
	int count = 0;
	for (int b = 0; b < 16; b++) {
		count += (mask >> b) & 1;
	}
	if (count == 0) {
		return -1;
	}
	int pick = min(int(forest_unit(h, 1) * float(count)), count - 1);
	int seen = 0;
	for (int b = 0; b < 16; b++) {
		if (((mask >> b) & 1) == 1) {
			if (seen == pick) {
				return b;
			}
			seen++;
		}
	}
	return -1;
}

void vertex() {
	v_tile = -1.0;
	v_plate = 0.0;
	v_uv = UV;
	bool alive = slice_count > 0;
	int lo = 0;
	int hi = max(slice_count - 1, 0);
	while (lo < hi) {
		int mid = (lo + hi + 1) >> 1;
		if (int(fetch(HEADER_TEXELS * mid).z) <= INSTANCE_ID) {
			lo = mid;
		} else {
			hi = mid - 1;
		}
	}
	vec4 h0 = fetch(HEADER_TEXELS * lo);
	vec4 h1 = fetch(HEADER_TEXELS * lo + 1);
	vec4 h2 = fetch(HEADER_TEXELS * lo + 2);
	float side = fetch(HEADER_TEXELS * lo + 3).x;
	int k = INSTANCE_ID - int(h0.z);
	alive = alive && k >= 0 && k < int(h0.w);
	if (alive) {
		uint cell0 = uint(h2.z);
		uint h = forest_tile_seed(seed_value, ivec2(int(h2.y), int(cell0) + k), salt);
		float s = h1.x + float(k) * h1.y;
		if (h1.w > 0.0) {
			s += (forest_unit(h, 0) - 0.5) * h1.w;
		}
		int base = HEADER_TEXELS * slice_count + int(h0.x);
		int n = int(h0.y);
		float d = clamp(s, fetch(base).z, fetch(base + n - 1).z);
		int a_i = 0;
		int b_i = max(n - 2, 0);
		while (a_i < b_i) {
			int mid = (a_i + b_i + 1) >> 1;
			if (fetch(base + mid).z <= d) {
				a_i = mid;
			} else {
				b_i = mid - 1;
			}
		}
		vec4 a = fetch(base + a_i);
		vec4 b = fetch(base + min(a_i + 1, n - 1));
		float len = max(b.z - a.z, 1.0e-4);
		float t = clamp((d - a.z) / len, 0.0, 1.0);
		vec2 dir = b.xy - a.xy;
		dir = dir / max(length(dir), 1.0e-9);
		vec3 road = vec3(mix(a.x, b.x, t), mix(a.w, b.w, t), mix(a.y, b.y, t));
		// Left of the direction of travel (tx, tz) is (tz, -tx), as ScatterPolyline.
		vec3 left = vec3(dir.y, 0.0, -dir.x);
		vec3 out_h = left * side;
		vec3 along = side < 0.0 ? vec3(dir.x, 0.0, dir.y) : vec3(-dir.x, 0.0, -dir.y);
		float slope = (b.w - a.w) / (len * units_per_m);
		vec3 x_axis = normalize(along + vec3(0.0, slope * pitch * (side < 0.0 ? 1.0 : -1.0), 0.0));
		vec3 y_axis = normalize(cross(out_h, x_axis));
		vec3 local = VERTEX;
		if (across_scaled) {
			local.z *= h2.x;
		}
		vec3 origin = road + out_h * (h1.z * units_per_m) + vec3(0.0, h2.w * units_per_m, 0.0);
		// Off the buildings (TASK-195b): an item by a wall is dropped.
		VERTEX = building_blocked(origin.xz) || (is_set && int(UV.x + 0.5) != int(h2.x))
			? vec3(0.0, -1000.0, 0.0)
			: origin + (x_axis * local.x + y_axis * local.y + out_h * local.z) * units_per_m;
		NORMAL = normalize(x_axis * NORMAL.x + y_axis * NORMAL.y + out_h * NORMAL.z);
		if (is_sign) {
			v_tile = float(pick_sign(int(h2.x), h));
			v_plate = COLOR.a;
		}
	} else {
		VERTEX = vec3(0.0, -1000.0, 0.0);
	}
}

void fragment() {
	vec3 colour = COLOR.rgb * tint;
	if (v_plate > 0.5 && v_tile >= 0.0) {
		float col = mod(v_tile, float(tile_columns));
		float row = floor(v_tile / float(tile_columns));
		vec4 pic = texture(sign_atlas, (vec2(col, row) + clamp(v_uv, 0.02, 0.98)) / vec2(float(tile_columns), 3.0));
		colour = mix(vec3(0.55), pic.rgb, pic.a);
		if (pic.a < 0.5) {
			colour = vec3(0.6);
		}
	}
	if (scene_street.z > 0.0) {
		// the battle look (TASK-317g): weathered concrete, steel and paint, about as light as in
		// the open. The shipped tones shone brighter than a sunlit wall: a white band along the
		// expressway. Only what is brighter than that is held back; dark posts keep their tone,
		// plates stay brighter so that their pictures can be read.
		float light = dot(colour, vec3(0.2126, 0.7152, 0.0722));
		float held = 0.15 + (light - 0.15) * (v_plate > 0.5 ? 0.6 : 0.3);
		colour *= min(1.0, held / max(light, 0.001));
	}
	ALBEDO = colour;
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
}
