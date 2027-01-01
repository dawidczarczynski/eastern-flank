// The buildings of the battle look (TASK-317d, SceneBuildings, data/visuals/scene_buildings.tres):
// the fragment and light stages building_body.gdshaderinc compiles instead of LOW's when SCENE_LOOK
// is defined (SceneGround.shader_of). A wall is a grid of columns and storeys; every field holds an
// opening of its column's kind: a window set back in the wall, a loggia 1.2 m deep, a stairwell
// window, a door. Near the camera the opening is looked into along the view ray and shaded along
// the sun ray (its own depth and shadow, no geometry); once a pixel is wider than an opening the
// exact share of the columns under it takes over, so LOD0 and LOD1 draw the same wall at every
// distance. GDScript twin of the grid: SceneFacade (SHADER_LAYOUT; a test evaluates it). CUSTOM1:
// see there.

// Per kind: a (width, height, sill, depth), b (style, panes, rail height, far tone), c (painted
// field, kind on the ground floor or -1).
#ifdef SCENE_WET
#include "res://assets/shaders/scene_ground.gdshaderinc"
#include "res://assets/shaders/scene_wet.gdshaderinc"
#endif
uniform vec4 scene_kind_a[24];
uniform vec4 scene_kind_b[24];
uniform vec4 scene_kind_c[24];
// Per pattern: a (first column, columns, wanted width, kind of the door), b (plinth, attic, 1
// blocks of flats, metres of wall from which on it has downpipes, 0 none), mean (share of opening,
// its tone, share of rail).
uniform vec4 scene_pattern_a[96];
uniform vec4 scene_pattern_b[96];
uniform vec4 scene_pattern_mean[96];
uniform vec4 scene_columns[64];
uniform vec4 scene_fields[8];
uniform vec4 scene_rails[8];
// Renovated blocks, lit windows, glazed loggias (shares), tone swing between panels.
uniform vec4 scene_shares;
// Shares of the loggias with washing, flowers, stored things (w: a dish), cloth colours
// (SceneLife).
uniform vec4 scene_homes = vec4(0.0);
uniform vec4 scene_cloth[8];
// Streaks, splashed dirt, smears, darkness of the joints.
uniform vec4 scene_wear;
// Camera distance (world units) up to which SceneParts builds the balconies.
uniform float scene_balcony_reach = 7.0;
uniform sampler2D scene_wear_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float scene_plaster_layer = 0.0;
uniform vec4 building_frame_colours[12];
uniform vec4 building_palettes[16];

const int SCENE_BLANK = 0;
const int SCENE_WINDOW = 1;
const int SCENE_LOGGIA = 2;
const int SCENE_BALCONY = 3;
const int SCENE_STAIRS = 4;
const int SCENE_DOOR = 5;
const int SCENE_SHOP = 6;
const int SCENE_GATE = 7;
const float SCENE_FRAME_M = 0.07;
const float SCENE_SLAB_M = 0.2;
const float SCENE_NO_DOOR = 62.5;
const vec3 SCENE_GLASS = vec3(0.016, 0.02, 0.023);
const vec3 SCENE_LAMP = vec3(1.0, 0.56, 0.22);

// What the fragment hands to light(): the share of the sun that reaches the point.
varying float v_sun;
varying float v_specular;

struct SceneSpot {
	vec3 albedo;
	vec3 normal;  // wall space: x along the wall, y up, z out of it
	vec3 glow;
	float rough;
	float specular;
	float sun;
	float ao;
	float flat_share;
};

float scene_pick(float seed, float k) {
	return building_facade_hash(vec2(seed * 413.0 + k * 1.37, k * 7.0 + 3.0));
}

// The share of the pixel `fw` around `p` inside the box |p| <= half_size.
float scene_box(vec2 p, vec2 half_size, vec2 fw) {
	vec2 lo = max(p - 0.5 * fw, -half_size);
	vec2 hi = min(p + 0.5 * fw, half_size);
	vec2 c = clamp((hi - lo) / fw, 0.0, 1.0);
	return c.x * c.y;
}

float scene_span(float x, float from, float to, float fw) {
	return clamp((min(x + 0.5 * fw, to) - max(x - 0.5 * fw, from)) / fw, 0.0, 1.0);
}

// The share of the pixel inside the bands [from, to] of the storeys (`storey` high, `count` of them
// from `base`).
float scene_bands(float v, float fw, float base, float storey, float count, float from, float to) {
	vec2 at = vec2(v - 0.5 * fw, v + 0.5 * fw) - base;
	vec2 row = clamp(floor(at / storey), vec2(0.0), vec2(count - 1.0));
	vec2 metres = row * (to - from) + clamp(at - row * storey - from, vec2(0.0), vec2(to - from));
	return clamp((metres.y - metres.x) / fw, 0.0, 1.0);
}

float scene_column(int at) {
	return scene_columns[at / 4][at % 4];
}

int scene_kind(vec4 pattern, float column, float shift, float door) {
	if (abs(column - door) < 0.5) {
		return int(pattern.w + 0.5);
	}
	return int(scene_column(int(pattern.x + mod(column + shift, pattern.y) + 0.5)) + 0.5);
}

// Glass at `p` (metres from the middle of an opening `half_size`), `tint` and `kind_pick` the
// window's own numbers: dark room, curtains, frame and posts.
void scene_glass(vec2 p, vec2 half_size, float panes, vec2 fw, float tint, float kind_pick,
		vec3 frame_colour, float lit, inout SceneSpot spot) {
	float inner = scene_box(p, half_size - SCENE_FRAME_M, fw);
	float pane_w = 2.0 * half_size.x / panes;
	float post_x = p.x + half_size.x;
	post_x = post_x - pane_w * floor(post_x / pane_w + 0.5);
	float at_edge = step(half_size.x - 0.5 * pane_w, abs(p.x)) * step(abs(abs(p.x) - half_size.x), 0.5 * pane_w);
	float post = scene_box(vec2(post_x, 0.0), vec2(0.045, 100.0), fw) * (1.0 - step(abs(abs(p.x) - half_size.x), 0.06) * at_edge);
	float glass = inner * (1.0 - post);
	// Behind the pane: nets, drapes at the sides, a blind from the top, or the dark room.
	float side = smoothstep(0.42, 0.5, abs(p.x) / half_size.x);
	float down = p.y / half_size.y;
	float cloth = kind_pick < 0.34 ? 0.75 : (kind_pick < 0.56 ? side : (kind_pick < 0.7 ? step(0.1 + tint * 0.6, down) : 0.0));
	float folds = 0.8 + 0.2 * sin(p.x * (22.0 + 9.0 * tint)) * (1.0 - smoothstep(0.05, 0.14, fw.x));
	vec3 curtain = building_palettes[int(tint * 3.99)].rgb * (0.16 + 0.12 * tint) * folds;
	vec3 room = SCENE_GLASS * (0.6 + 0.9 * tint) * (1.15 - 0.35 * down);
	vec3 behind = mix(room, curtain, cloth);
	spot.albedo = mix(frame_colour, behind, glass);
	spot.rough = mix(0.5, 0.06, glass);
	spot.specular = mix(0.3, 0.75, glass);
	spot.flat_share = 1.0;
	// No two panes hang quite in one plane.
	spot.normal = normalize(vec3((tint - 0.5) * 0.05, (kind_pick - 0.5) * 0.04, 1.0));
	spot.glow = SCENE_LAMP * (lit * glass * (0.35 + 0.5 * tint) * (cloth > 0.5 ? 0.55 : 1.0));
}

// The sun's share at a point `depth` behind the wall at `p` in an opening: its ray must leave
// through the opening (above `foot`, the rail's top measured from the opening's middle).
float scene_sun_through(vec2 p, float depth, vec2 half_size, float foot, vec3 sun, vec2 soft) {
	if (sun.z <= 0.01) {
		return 1.0;
	}
	vec2 out_at = p + sun.xy * (depth / sun.z);
	vec2 s = max(soft, vec2(0.03));
	float x = smoothstep(-s.x, s.x, half_size.x - abs(out_at.x));
	float y = smoothstep(-s.y, s.y, half_size.y - out_at.y) * smoothstep(-s.y, s.y, out_at.y - foot);
	return x * y;
}

// Looks into a loggia through its opening at `p` along `ray` (z into the building).
void scene_loggia(vec2 p, vec2 half_size, float depth, float foot, vec3 ray, vec3 sun, vec2 fw,
		vec3 wall, vec3 frame_colour, float tint, float kind_pick, float lit, inout SceneSpot spot) {
	float inward = max(ray.z, 0.03);
	vec3 t = vec3((half_size - sign(ray.xy) * p) / max(abs(ray.xy), vec2(1e-3)), depth / inward);
	float hit = min(t.x, min(t.y, t.z));
	vec3 at = vec3(p, 0.0) + ray * hit;
	float deep = clamp(at.z / depth, 0.0, 1.0);
	spot.rough = 0.9;
	spot.specular = 0.25;
	spot.glow = vec3(0.0);
	spot.flat_share = 0.0;
	if (t.z <= hit + 1e-4) {
		// The back wall: a window and the balcony door beside it, hung either way round.
		float turn = tint < 0.5 ? 1.0 : -1.0;
		vec2 q = vec2(at.x * turn, at.y + half_size.y);
		float share = 2.0 * half_size.x / 2.7;
		vec2 window = q - vec2(-0.42 * share, 1.5);
		vec2 door = q - vec2(0.82 * share, 1.1);
		vec2 window_half = vec2(0.72 * share, 0.68);
		vec2 door_half = vec2(0.42 * share, 1.06);
		bool in_door = all(lessThan(abs(door), door_half));
		bool in_window = all(lessThan(abs(window), window_half));
		spot.normal = vec3(0.0, 0.0, 1.0);
		spot.albedo = wall * 0.8;
		if (in_door) {
			scene_glass(door, door_half, 1.0, fw, tint, kind_pick, frame_colour, lit, spot);
		} else if (in_window) {
			scene_glass(window, window_half, 2.0, fw, tint, kind_pick, frame_colour, lit, spot);
		}
	} else if (t.x <= hit + 1e-4) {
		spot.normal = vec3(-sign(ray.x), 0.0, 0.0);
		spot.albedo = wall * 0.85;
	} else {
		spot.normal = vec3(0.0, -sign(ray.y), 0.0);
		spot.albedo = mix(vec3(0.2, 0.19, 0.175), wall, 0.3);
	}
	spot.sun = scene_sun_through(at.xy, at.z, half_size, foot, sun, fw);
	spot.ao = mix(0.75, 0.3, deep) * mix(0.7, 1.0, clamp((at.y + half_size.y) / (2.0 * half_size.y), 0.0, 1.0));
}

// Things people keep on a loggia (TASK-317f, SceneLife): washing on a line behind the rail, a
// cupboard or boxes in a corner. `pick` is the opening's own roll.
void scene_home(vec2 p, vec2 half_size, float depth, float foot, vec3 ray, float pick, vec2 fw, inout SceneSpot spot) {
	float seen = 1.0 - smoothstep(0.1, 0.3, max(fw.x, fw.y));
	if (seen <= 0.0) {
		return;
	}
	float inward = max(ray.z, 0.03);
	vec3 plain = spot.albedo;
	if (fract(pick * 193.7) < scene_homes.z) {
		vec2 at = p + ray.xy * (0.7 * depth / inward);
		float side = fract(pick * 47.1) < 0.5 ? -1.0 : 1.0;
		vec2 size = vec2(0.28 + 0.2 * fract(pick * 311.0), 0.35 + 0.45 * fract(pick * 523.0));
		vec2 q = at - vec2(side * (half_size.x - size.x - 0.05), size.y - half_size.y);
		if (all(lessThan(abs(q), size))) {
			spot.albedo = mix(plain, scene_cloth[int(fract(pick * 97.0) * 7.99)].rgb * 0.6, seen);
			spot.normal = vec3(0.0, 0.0, 1.0);
			spot.rough = 0.8;
			spot.glow *= 1.0 - seen;
		}
	}
	if (fract(pick * 71.3) < scene_homes.x) {
		vec2 at = p + ray.xy * (0.3 * depth / inward);
		float cell = floor((at.x + half_size.x) / 0.45);
		float own = building_facade_hash(vec2(cell + 0.5, pick * 91.0));
		float drop = half_size.y - 0.18 - at.y;
		float across = abs(fract((at.x + half_size.x) / 0.45) - 0.5);
		if (abs(at.x) < half_size.x - 0.12 && drop > 0.0 && drop < 0.45 + 0.6 * fract(own * 7.0) && own > 0.22 && across < 0.45) {
			spot.albedo = mix(plain, scene_cloth[int(fract(own * 23.0) * 7.99)].rgb * (0.85 + 0.15 * sin(at.x * 40.0)), seen);
			spot.normal = vec3(0.0, 0.0, 1.0);
			spot.rough = 0.95;
			spot.specular = mix(spot.specular, 0.1, seen);
			spot.glow *= 1.0 - seen;
			spot.ao = max(spot.ao, 0.8 * seen);
		}
	}
}

// The share of a flower box on a rail that ends at `top`: x the box, y its plants.
vec2 scene_flowers(vec2 p, float half_width, float top, float pick, vec2 fw) {
	float seen = 1.0 - smoothstep(0.08, 0.2, max(fw.x, fw.y));
	if (seen <= 0.0 || fract(pick * 137.9) >= scene_homes.y) {
		return vec2(0.0);
	}
	float half_box = half_width * (0.45 + 0.4 * fract(pick * 17.0));
	float x = p.x - (half_width - half_box) * (2.0 * fract(pick * 29.0) - 1.0);
	float ragged = 0.12 + 0.12 * building_facade_hash(vec2(floor(p.x / 0.09), pick * 57.0));
	return seen * vec2(
			scene_box(vec2(x, p.y - top + 0.1), vec2(half_box, 0.1), fw),
			scene_box(vec2(x, p.y - top - 0.5 * ragged), vec2(half_box, 0.5 * ragged), fw));
}

// The building's entry of scene_rails (SceneParts.rail_pick: the balconies built as geometry).
vec3 scene_rail_colour(float seed) {
	return scene_rails[int(fract(seed * 57.31 + 0.13) * 7.99)].rgb;
}

// Rail or blind panel of a loggia: concrete, corrugated sheet or boards in the building's colour,
// here and there one of its own.
vec3 scene_rail(float seed, float own, vec2 p, vec2 fw) {
	vec3 colour = own > 0.7 ? scene_rails[int(fract(own * 37.0) * 7.99)].rgb : scene_rail_colour(seed);
	float ribs = 0.5 + 0.5 * sin(p.x * 42.0);
	float seen = (1.0 - smoothstep(0.04, 0.1, fw.x)) * step(0.4, scene_pick(seed, 22.0));
	colour *= 1.0 - 0.3 * ribs * seen;
	return colour * (0.88 + 0.24 * fract(own * 11.0));
}

// Streaks below an edge `under` metres above the point, `u` metres along it.
float scene_streaks(float u, float under, float reach, float seed) {
	if (under <= 0.0 || under >= reach) {
		return 0.0;
	}
	return texture(scene_wear_map, vec2(u / 9.0 + seed * 7.0, under / reach)).r;
}

// The whole wall. `ray` the view ray in wall space (z into the wall), `sun` toward the sun (z out).
void scene_wall(vec4 info, vec2 uv, vec2 fw, vec3 ray, vec3 sun, float seed, float layer, float built,
		vec3 detail, inout SceneSpot spot) {
	float packed = info.z + 0.5;
	float role = floor(packed / 524288.0);
	packed -= role * 524288.0;
	float door = floor(packed / 8192.0);
	packed -= door * 8192.0;
	float number = floor(packed / 64.0);
	float floors = floor(packed - number * 64.0);
	float wall_id = floor((info.w + 0.5) / 32.0);
	int era = int(mod(info.w + 0.5, 32.0)) % 3;
	vec4 pattern = scene_pattern_a[int(number)];
	vec4 more = scene_pattern_b[int(number)];
	float wall_len = max(info.x, 0.1);
	float eaves = info.y;
	float wanted = pattern.z;
	float length_n = pattern.y;
	float base = more.x;
	float attic = more.y;
	float n = max(1.0, floor(wall_len / wanted + 0.5));
	float pitch = wall_len / n;
	float storey = max(eaves - base - attic, 1.0) / max(floors, 1.0);
	float shift = floor(0.5 * (length_n - mod(n, length_n)));
	float u = uv.x;
	float v = uv.y;
	float wide = max(fw.x, fw.y);
	bool panelled = abs(layer - scene_plaster_layer) > 0.5;
	bool renovated = more.z > 0.5 && (era == 2 || !panelled || scene_pick(seed, 11.0) < scene_shares.x);
	vec3 field_colour = scene_fields[int(scene_pick(seed, 12.0) * 7.99)].rgb;
	vec3 frame_colour = scene_pick(seed, 13.0) < 0.75 ? vec3(0.56, 0.55, 0.52) : building_frame_colours[era * 4 + int(scene_pick(seed, 7.0) * 3.99)].rgb;
	vec3 wall = spot.albedo;
	float column = clamp(floor(u / pitch), 0.0, n - 1.0);
	float row = clamp(floor((v - base) / storey), 0.0, max(floors - 1.0, 0.0));
	bool gable = v > eaves + 0.01;
	int kind = scene_kind(pattern, column, shift, door);
	float field = scene_kind_c[kind].x;
	int upper = kind;
	if (row < 0.5 && scene_kind_c[kind].y >= 0.0) {
		kind = int(scene_kind_c[kind].y + 0.5);
	}

	// The wall itself: panels of slightly different age with dark joints, or plaster in fields.
	float own = building_facade_hash(vec2(column + 31.0 * row, wall_id * 3.0 + seed * 97.0));
	float smear = texture(scene_wear_map, uv / vec2(7.3, 8.1) + seed * vec2(3.0, 5.0)).b;
	if (renovated) {
		float painted = field;
		if (scene_pick(seed, 14.0) < 0.3) {
			painted = step(row, 0.5);  // the ground floor instead of the loggia columns
		}
		if (scene_pattern_a[int(number)].y < 4.5 && scene_pick(seed, 15.0) < 0.5) {
			painted = max(painted, step(abs(u - 0.5 * wall_len), 0.24 * wall_len) * step(5.0, wall_len));
		}
		wall = mix(wall, field_colour * (0.55 + 0.45 * dot(wall, vec3(0.8)) / 0.35), painted * step(base, v));
	} else if (more.z > 0.5) {
		float across = abs(u - pitch * floor(u / pitch + 0.5));
		float along = abs(v - base - storey * floor((v - base) / storey + 0.5));
		float line = max(scene_box(vec2(across, 0.0), vec2(0.02, 9.0), fw), scene_box(vec2(0.0, along), vec2(9.0, 0.025), fw));
		float halo = max(scene_box(vec2(across, 0.0), vec2(0.11, 9.0), fw), scene_box(vec2(0.0, along), vec2(9.0, 0.14), fw));
		float mended = step(0.72, building_facade_hash(vec2(column * 7.0 + 3.0, row + wall_id + seed * 41.0)));
		wall *= 1.0 + scene_shares.w * (2.0 * own - 1.0);
		wall *= 1.0 - halo * mix(0.42 * scene_wear.w, -0.18, mended) * (0.5 + smear);
		wall *= 1.0 - line * scene_wear.w * 1.5;
	}
	wall *= detail;

	// Wear: smears everywhere, streaks from the roof's edge, dirt splashed up from the ground.
	float age = renovated ? 0.45 : 1.0;
	vec3 grime = vec3(0.42, 0.4, 0.35);
	float dirt = scene_wear.z * (smear - 0.43) * 1.6;
	dirt += scene_wear.x * scene_streaks(u, eaves - v, 5.5, seed);
	dirt += scene_wear.y * texture(scene_wear_map, vec2(u / 7.0 + seed, 1.0 - clamp(v / 2.6, 0.02, 0.98))).g * step(v, 2.6);
	// The plinth: raw concrete or dark plaster, its ledge, cellar windows under the blocks.
	float plinth = clamp((base - v) / fw.y + 0.5, 0.0, 1.0);
	vec3 plinth_colour = mix(vec3(0.17, 0.165, 0.155), building_palettes[8 + int(scene_pick(seed, 3.0) * 3.99)].rgb * 0.7, 0.5);
	wall = mix(wall, plinth_colour * detail, plinth);
	wall *= 1.0 - 0.35 * scene_span(v, base - 0.07, base, fw.y);
	spot.normal = vec3(0.0, 0.0, 1.0);
	spot.rough = 0.92;
	spot.specular = 0.3;
	spot.ao = 1.0;

	if (gable) {
		// The attic window under a gable.
		vec2 p = vec2(u - 0.5 * wall_len, v - eaves - 0.95);
		float room = step(1.9, spot.sun) * step(3.4, wall_len) * step(wall_len, 14.0);  // spot.sun: rise of the roof
		spot.sun = 1.0;
		float cover = scene_box(p, vec2(0.45, 0.55), fw) * room;
		spot.albedo = wall * mix(vec3(1.0), grime, clamp(dirt * age, 0.0, 0.8));
		if (cover > 0.0) {
			vec3 plain = spot.albedo;
			scene_glass(p, vec2(0.45, 0.55), 1.0, fw, own, fract(own * 7.0), frame_colour, 0.0, spot);
			spot.albedo = mix(plain, spot.albedo, cover);
		}
		return;
	}
	spot.sun = 1.0;

	// How much of the pixel its nearest opening fills alone; the rest is the filtered grid.
	float single = 1.0 - smoothstep(0.9, 1.5, wide);
	// Balconies built as geometry stand in front of the wall near the camera (SceneParts).
	SceneSpot open = spot;
	float cover = 0.0;
	if (single > 0.0) {
		vec4 a = scene_kind_a[kind];
		vec4 b = scene_kind_b[kind];
		int style = int(b.x + 0.5);
		if (style != SCENE_BLANK) {
			float w = min(a.x, pitch - 0.3);
			float h = min(a.y, storey - 0.05);
			float bottom = base + row * storey + (a.z >= 0.0 ? a.z : storey + a.z);
			float foot = min(b.z, h);
			bool ground = style == SCENE_DOOR || style == SCENE_GATE;
			if (ground) {
				bottom = 0.1;
			}
			bool drawn = style == SCENE_BALCONY && built < 0.5;
			if (drawn) {
				w = pitch - 0.3;
				h = storey - SCENE_SLAB_M;
				foot = 1.05;
			}
			vec2 half_size = 0.5 * vec2(w, h);
			vec2 p = vec2(u - (column + 0.5) * pitch, v - bottom - half_size.y);
			cover = scene_box(p, half_size, fw);
			float tint = building_facade_hash(vec2(column + 31.0 * row, wall_id) + seed * 13.0);
			float kind_pick = building_facade_hash(vec2(column + 7.0 * row + 0.5, wall_id + 0.25) + seed * 29.0);
			float lit = step(building_facade_hash(vec2(column + 13.0 * row + 0.25, wall_id + 0.5) + seed * 53.0), scene_shares.y);
			// Streaks under the sill or the slab.
			float under = v < bottom && !ground ? bottom - v : 0.0;
			dirt += 0.6 * scene_wear.x * scene_streaks(u, under, 1.3, seed + own) * step(abs(p.x), half_size.x + 0.05);
			if (cover > 0.0) {
				float shaded = 1.0;
				if (style == SCENE_LOGGIA || drawn) {
					float low = -half_size.y + foot;
					float rail = scene_span(p.y, -half_size.y, low, fw.y) / max(scene_span(p.y, -half_size.y, half_size.y, fw.y), 1e-3);
					bool glazed = style == SCENE_LOGGIA && own < scene_shares.z;
					if (glazed) {
						vec2 upper_half = vec2(half_size.x, 0.5 * (h - foot));
						scene_glass(p - vec2(0.0, half_size.y - upper_half.y), upper_half, 4.0, fw, tint, kind_pick, frame_colour, lit, open);
					} else {
						float depth = drawn ? 0.35 : a.w;
						scene_loggia(p, half_size, depth, low, ray, sun, fw, wall, frame_colour, tint, kind_pick, lit, open);
						scene_home(p, half_size, depth, low, ray, fract(own * 13.7 + tint), fw, open);
					}
					if (rail > 0.0) {
						open.albedo = mix(open.albedo, scene_rail(seed, own, p, fw) * mix(vec3(1.0), detail, 0.6), rail);
						open.normal = rail > 0.5 ? vec3(0.0, 0.0, 1.0) : open.normal;
						open.rough = mix(open.rough, 0.8, rail);
						open.specular = mix(open.specular, 0.3, rail);
						open.sun = mix(open.sun, 1.0, rail);
						open.ao = mix(open.ao, 1.0, rail);
						open.glow *= 1.0 - rail;
						if (!glazed) {
							vec2 box = scene_flowers(p, half_size.x, low, fract(own * 5.3 + kind_pick), fw);
							float bloom = building_facade_hash(floor(p / 0.07) + own * 31.0);
							vec3 plants = mix(vec3(0.045, 0.075, 0.025), scene_cloth[int(own * 7.99)].rgb, step(0.72, bloom));
							open.albedo = mix(open.albedo, vec3(0.10, 0.055, 0.035), box.x);
							open.albedo = mix(open.albedo, plants, box.y);
							open.glow *= 1.0 - max(box.x, box.y);
						}
					}
				} else {
					// Set back in the wall: the pane `a.w` behind, the reveal around it.
					float depth = a.w * (1.0 - smoothstep(0.3, 0.7, wide));
					vec2 at = p + ray.xy * (depth / max(ray.z, 0.12));
					vec2 past = abs(at) - half_size;
					if (max(past.x, past.y) > 0.0) {
						bool side = past.x * abs(ray.y) > past.y * abs(ray.x);
						open.albedo = wall * 0.9;
						open.normal = side ? vec3(-sign(ray.x), 0.0, 0.0) : vec3(0.0, -sign(ray.y), 0.0);
						open.ao = 0.7;
					} else if (style == SCENE_DOOR || style == SCENE_GATE) {
						vec3 leaf = scene_rails[int(scene_pick(seed, 16.0 + step(6.5, b.x) * column) * 7.99)].rgb * 0.55;
						float bar = style == SCENE_GATE ? at.y : at.x + half_size.x;
						float board = 2.0 * (style == SCENE_GATE ? half_size.y : half_size.x) / b.y;
						float gap = scene_box(vec2(bar - board * floor(bar / board + 0.5), 0.0), vec2(0.025, 9.0), fw);
						open.albedo = leaf * (1.0 - 0.6 * gap) * (0.9 + 0.2 * smear);
						open.rough = 0.55;
						open.specular = 0.4;
						if (style == SCENE_DOOR && at.y > -0.1 * half_size.y) {
							// Upper half glazed.
							float pane = scene_box(vec2(mod(at.x + half_size.x, board) - 0.5 * board, at.y - 0.42 * half_size.y), vec2(0.34 * board, 0.42 * half_size.y), fw);
							open.albedo = mix(open.albedo, SCENE_GLASS * 1.5, pane);
							open.rough = mix(open.rough, 0.1, pane);
							open.glow = SCENE_LAMP * pane * 0.25 * step(scene_pick(seed, 17.0 + column), 0.3);
						}
						shaded = scene_sun_through(at, depth, half_size, -half_size.y - 9.0, sun, fw);
						open.ao = 0.85;
					} else {
						scene_glass(at, half_size, b.y, fw, tint, kind_pick, frame_colour, style == SCENE_SHOP ? 0.0 : lit, open);
						if (style == SCENE_STAIRS) {
							// Landings behind the stairwell's glass.
							float slab = scene_box(vec2(0.0, at.y + 0.1), vec2(9.0, 0.09), fw);
							open.albedo = mix(open.albedo, frame_colour * 0.6, slab);
						}
						shaded = scene_sun_through(at, depth, half_size, -half_size.y - 9.0, sun, fw);
						open.ao = 0.85;
					}
					open.sun = shaded;
				}
			}
			// The sill: a strip of sheet metal and its shadow.
			if (style == SCENE_WINDOW || style == SCENE_STAIRS) {
				float sill = scene_box(p + vec2(0.0, half_size.y + 0.03), vec2(half_size.x + 0.06, 0.03), fw);
				float below = scene_box(p + vec2(0.0, half_size.y + 0.11), vec2(half_size.x + 0.06, 0.05), fw);
				wall = mix(wall * (1.0 - 0.4 * below), vec3(0.3, 0.295, 0.285), sill);
			}
			if (ground && style == SCENE_DOOR) {
				// A frame of tiles or darker plaster around the entrance.
				float around = scene_box(p, half_size + vec2(0.35, 0.3), fw);
				wall = mix(wall, plinth_colour * 1.1, 0.7 * around);
			}
			// Cellar windows.
			if (more.z > 0.5 && !ground) {
				float cellar = scene_box(vec2(p.x, v - 0.45), vec2(0.45, 0.17), fw) * step(v, base);
				wall = mix(wall, SCENE_GLASS * 1.6, cellar);
			}
		}
	}
	dirt = clamp(dirt * age, -0.12, 0.85);
	vec3 plain = wall * (dirt > 0.0 ? mix(vec3(1.0), grime, dirt) : vec3(1.0 - dirt));

	// Downpipes at the wall's ends.
	if (more.w > 0.5 && wall_len > more.w) {
		float pipe = scene_box(vec2(min(u, wall_len - u) - 0.22, 0.0), vec2(0.055, 99.0), fw);
		float cast = scene_box(vec2(min(u, wall_len - u) - 0.32, 0.0), vec2(0.05, 99.0), fw);
		plain = mix(plain * (1.0 - 0.3 * cast), vec3(0.2, 0.2, 0.195), pipe);
	}

	// The filtered grid: the columns under the pixel, each with its share.
	vec3 grid = plain;
	float far_dark = 0.0;
	if (single < 1.0) {
		float dark = 0.0;
		float tone = 0.0;
		float rail = 0.0;
		float seen = 0.0;
		for (int i = -1; i <= 1; i++) {
			float c = column + float(i);
			if (c < 0.0 || c > n - 1.0) {
				continue;
			}
			int k = i == 0 ? upper : scene_kind(pattern, c, shift, door);
			vec4 a = scene_kind_a[k];
			vec4 b = scene_kind_b[k];
			int style = int(b.x + 0.5);
			if (style == SCENE_BLANK) {
				continue;
			}
			float w = min(a.x, pitch - 0.3);
			float h = min(a.y, storey - 0.05);
			float bottom = a.z >= 0.0 ? a.z : storey + a.z;
			float foot = min(b.z, h);
			if (style == SCENE_BALCONY) {
				w = pitch - 0.3;
				h = storey - SCENE_SLAB_M;
				foot = 1.05;
			}
			float middle = (c + 0.5) * pitch;
			float x = scene_span(u, middle - 0.5 * w, middle + 0.5 * w, fw.x);
			float y = scene_bands(v, fw.y, base, storey, floors, bottom + foot, bottom + h);
			dark += x * y;
			tone += x * y * b.w;
			rail += foot > 0.0 ? x * scene_bands(v, fw.y, base, storey, floors, bottom, bottom + foot) : 0.0;
		}
		vec4 mean = scene_pattern_mean[int(number)];
		float inside = scene_span(v, base, eaves - attic, fw.y);
		float melt = smoothstep(0.9, 1.7, fw.x / pitch);
		tone = mix(tone / max(dark, 1e-3), mean.y, melt);
		dark = mix(dark, mean.x * inside, melt);
		rail = mix(rail, mean.z * inside, melt);
		vec3 rail_colour = scene_rail_colour(seed);
		grid = plain * (1.0 - clamp(dark + rail, 0.0, 1.0)) + vec3(tone) * vec3(0.95, 1.0, 1.04) * dark + rail_colour * rail;
		far_dark = dark;
	}
	// Join: the opening over the wall, then the grid.
	vec3 near_albedo = mix(plain, open.albedo, cover);
	spot.albedo = mix(grid, near_albedo, single);
	float c1 = cover * single;
	spot.normal = c1 > 0.5 ? open.normal : spot.normal;
	spot.rough = mix(mix(0.92, 0.6, far_dark), mix(0.92, open.rough, cover), single);
	spot.specular = mix(0.3, open.specular, c1);
	spot.sun = mix(1.0, open.sun, c1);
	spot.ao = mix(1.0, open.ao, c1);
	spot.glow = open.glow * c1;
	spot.flat_share = c1 * open.flat_share;
}

// Roofs: rolls of tar paper with patches and damp spots on flat ones (`info.xy` the building's long
// axis); streaks, moss, paler mended patches and a few roof windows on pitched ones. `slope` world
// normal's y, `below` metres under the ridge.
void scene_roof(vec4 info, vec2 uv, vec2 fw, float slope, float below, float seed, float layer, vec3 detail, inout SceneSpot spot) {
	int era = int(mod(info.w + 0.5, 32.0)) % 3;
	float age = era == 2 ? 0.45 : 1.0;
	vec3 roof = spot.albedo * detail;
	spot.rough = 0.94;
	spot.specular = 0.25;
	spot.normal = vec3(0.0, 0.0, 1.0);
	float wide = max(fw.x, fw.y);
	float blotch = building_value_noise(uv * 0.11 + seed * 31.0);
	float smear = texture(scene_wear_map, uv / 9.7 + seed * vec2(2.0, 3.0)).b;
	if (slope > 0.985) {
		vec2 axis = dot(info.xy, info.xy) > 0.5 ? info.xy : vec2(1.0, 0.0);
		vec2 p = vec2(dot(uv, axis), dot(uv, vec2(-axis.y, axis.x)));
		// Rolls a metre wide, their lapped seams, repairs laid over them.
		float roll = floor(p.y);
		float tone = building_facade_hash(vec2(roll, floor(p.x / 9.0 + building_facade_hash(vec2(roll, 5.0)) * 9.0)) + seed * 17.0);
		float seam = scene_box(vec2(0.0, p.y - floor(p.y + 0.5)), vec2(9.0, 0.035), fw);
		vec2 cell = floor(p / vec2(7.0, 5.0));
		vec2 h = vec2(building_facade_hash(cell + seed * 71.0), building_facade_hash(cell + 9.0 + seed * 37.0));
		// Mended with one to four lengths of a roll, 1 to 4 m long.
		vec2 patch_half = vec2(0.5 + 1.5 * h.x, 0.5 + 0.5 * floor(2.99 * h.y * h.y));
		vec2 q = p - vec2((cell.x + 0.5) * 7.0 + (h.y - 0.5) * 2.0, cell.y * 5.0 + 2.0 + patch_half.y);
		float mend = scene_box(q, patch_half, fw) * step(0.55, fract(h.x * 13.0));
		roof *= 0.88 + 0.24 * tone * (1.0 - smoothstep(1.0, 2.5, wide));
		roof = mix(roof, vec3(dot(roof, vec3(0.33))) * mix(0.68, 1.4, step(0.5, fract(h.y * 7.0))), 0.7 * mend);
		roof *= 1.0 - 0.45 * seam;
		// Puddles half a metre to four metres wide with a pale rim; soot and moss. Over the whole
		// roof only the faintest change.
		float puddle = building_value_noise(p * 0.45 + seed * 23.0) * 0.8 + 0.2 * building_value_noise(p * 1.9 + seed * 11.0);
		float seen = 1.0 - smoothstep(1.5, 4.0, wide);
		float damp = smoothstep(0.7, 0.78, puddle) * seen;
		float rim = smoothstep(0.64, 0.7, puddle) * seen * (1.0 - damp);
		roof *= 1.0 - 0.22 * damp;
		roof = mix(roof, vec3(0.13, 0.125, 0.11), 0.1 * rim);
		roof *= 1.0 + 0.45 * (smear - 0.43);
		roof *= 0.96 + 0.08 * blotch;
	} else {
		float down = below;
		float stain = scene_streaks(uv.x, max(down, 0.01), 9.0, seed);
		float moss = smoothstep(0.5, 0.8, 0.6 * blotch + 0.4 * building_value_noise(uv * 0.9 + 3.0)) * age;
		roof *= 1.0 + 0.5 * (smear - 0.43) - 0.35 * stain * age;
		roof = mix(roof, vec3(0.055, 0.06, 0.03), 0.5 * moss);
		vec2 cell = floor(uv / vec2(3.1, 2.3));
		float h = building_facade_hash(cell + seed * 23.0);
		roof *= h > 0.86 ? 1.25 : (h < 0.12 ? 0.8 : 1.0);
		roof *= 1.0 - 0.3 * scene_span(down, 0.0, 0.2, fw.y);
		// Roof windows on some houses.
		if (abs(info.w - floor(info.w / 32.0) * 32.0 - 1.0) < 1.6 && scene_pick(seed, 31.0) < 0.2) {
			vec2 r = vec2(uv.x - (floor(uv.x / 3.6) + 0.5) * 3.6, down - 1.9);
			float cover = scene_box(r, vec2(0.42, 0.62), fw) * step(0.45, building_facade_hash(vec2(floor(uv.x / 3.6), seed * 7.0)));
			float pane = scene_box(r, vec2(0.34, 0.54), fw);
			roof = mix(roof, mix(vec3(0.16), SCENE_GLASS, pane), cover);
			spot.rough = mix(spot.rough, 0.1, pane * cover);
		}
	}
	spot.albedo = roof;
}

void fragment() {
	vec2 uv_dx = dFdx(v_uv);
	vec2 uv_dy = dFdy(v_uv);
	vec2 uv_fw = max(abs(uv_dx) + abs(uv_dy), vec2(1e-4));
	vec3 world_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	SceneSpot spot;
	spot.albedo = COLOR.rgb;
	spot.normal = vec3(0.0, 0.0, 1.0);
	spot.glow = vec3(0.0);
	spot.rough = building_roughness;
	spot.specular = 0.3;
	spot.sun = 1.0;
	spot.ao = 1.0;
	spot.flat_share = 0.0;
#if BUILDING_LOD == 2
	vec3 flat_normal = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = dot(flat_normal, VIEW) < 0.0 ? -flat_normal : flat_normal;
#else
	float layer = floor(v_layer + 0.5);
	float role = floor((v_facade.z + 0.5) / 524288.0);
	float dist_m = length(VERTEX) / building_units_per_m;
	// The material: its texture over its own average; the mip maps end it, no fade.
	vec3 detail = vec3(1.0);
	float repeat_m = 1.0;
	vec2 material_uv = vec2(0.0);
	vec2 gx = vec2(0.0);
	vec2 gy = vec2(0.0);
	if (layer < BUILDING_NO_LAYER) {
		int li = int(layer);
		repeat_m = building_layer_metres[li];
		vec2 uv = v_uv / repeat_m;
		gx = uv_dx / repeat_m;
		gy = uv_dy / repeat_m;
		float level = building_value_noise(uv * BUILDING_TILE_NOISE + v_seed * vec2(57.0, 23.0)) * BUILDING_TILE_LEVELS;
		vec3 lattice = building_layer_lattice[li];
		material_uv = uv + building_tile_shift(floor(level), lattice);
		vec4 sampled = textureGrad(building_albedo_rough, vec3(material_uv, layer), gx, gy);
		float to_next = smoothstep(0.3, 0.7, fract(level));
		if (to_next > 0.0) {
			sampled = mix(sampled, textureGrad(building_albedo_rough, vec3(uv + building_tile_shift(floor(level) + 1.0, lattice), layer), gx, gy), to_next);
		}
		vec3 average = textureLod(building_albedo_rough, vec3(0.5, 0.5, layer), 10.0).rgb;
		detail = clamp(sampled.rgb / max(average, vec3(0.04)), 0.0, 3.0);
	}
	vec3 along = vec3(world_normal.z, 0.0, -world_normal.x);
	float flat_len = length(along);
	along = flat_len > 1e-3 ? along / flat_len : vec3(1.0, 0.0, 0.0);
	if (role < 2.5 && layer < BUILDING_NO_LAYER) {
		vec3 view_dir = -(INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
		vec3 ray = vec3(dot(view_dir, along), view_dir.y, -dot(view_dir, world_normal));
		vec3 sun = vec3(dot(far_shadow_sun_dir, along), far_shadow_sun_dir.y, dot(far_shadow_sun_dir, world_normal));
		float built = 1.0 - step(scene_balcony_reach * (0.9 + 0.2 * v_seed), v_camera);
		spot.sun = (v_top - v_world.y) / building_units_per_m + v_uv.y - v_facade.y;
		scene_wall(v_facade, v_uv, uv_fw, ray, sun, v_seed, layer, built, detail, spot);
	} else if (role < 3.5) {
		scene_roof(v_facade, v_uv, uv_fw, world_normal.y, (v_top - v_world.y) / building_units_per_m, v_seed, layer, detail, spot);
	} else {
		spot.albedo *= detail;
	}
#ifdef SCENE_WET
	if (world_normal.y > 0.3) {
		// Rain on the roofs: it stands on flat ones and has run off the pitched ones.
		float pool = world_normal.y > 0.985 ? scene_puddle(v_uv * 1.7 + v_seed * 91.0, 1.7 * max(uv_fw.x, uv_fw.y)) : 0.0;
		float film = scene_wet.z * (world_normal.y > 0.985 ? 1.0 : 0.75);
		spot.albedo *= mix(1.0, 0.55, film) * mix(1.0, 0.7, pool);
		spot.rough = mix(mix(spot.rough, 0.4, film), 0.08, pool);
		spot.specular = mix(0.2, 0.5, pool);
	}
#endif
	vec3 wall_normal = NORMAL;
	if (spot.normal.z < 0.9999) {
		vec3 world = along * spot.normal.x + vec3(0.0, spot.normal.y, 0.0) + world_normal * spot.normal.z;
		NORMAL = normalize((VIEW_MATRIX * vec4(world, 0.0)).xyz);
	}
#if BUILDING_LOD == 0
	float relief = (1.0 - smoothstep(BUILDING_RELIEF_FADE_M.x, BUILDING_RELIEF_FADE_M.y, dist_m)) * (1.0 - spot.flat_share);
	if (relief > 0.0 && layer < BUILDING_NO_LAYER && spot.normal.z > 0.5) {
		vec2 packed_normal = textureGrad(building_normal, vec3(material_uv, layer), gx, gy).rg * 2.0 - 1.0;
		vec3 map = vec3(packed_normal, sqrt(max(1.0 - dot(packed_normal, packed_normal), 0.0)));
		map = normalize(mix(vec3(0.0, 0.0, 1.0), map, relief * BUILDING_NORMAL_STRENGTH));
		vec3 dp1 = dFdx(VERTEX);
		vec3 dp2 = dFdy(VERTEX);
		vec3 dp2perp = cross(dp2, wall_normal);
		vec3 dp1perp = cross(wall_normal, dp1);
		vec3 tangent = dp2perp * gx.x + dp1perp * gy.x;
		vec3 bitangent = dp2perp * gx.y + dp1perp * gy.y;
		float inv_max = inversesqrt(max(max(dot(tangent, tangent), dot(bitangent, bitangent)), 1e-20));
		NORMAL = normalize(mat3(tangent * inv_max, bitangent * inv_max, wall_normal) * map);
	}
#endif
#endif
	vec3 albedo = spot.albedo * cloud_shadow_factor(v_world.xz);
	ALBEDO = albedo;
	ROUGHNESS = spot.rough;
	SPECULAR = spot.specular;
	AO = spot.ao;
	v_sun = spot.sun;
	v_specular = spot.specular;
	vec3 receiver = vec3(v_world.x, max(v_world.y, v_top), v_world.z);
	float far_amount = far_shadow_amount(receiver, -VERTEX.z) * spot.sun;
	EMISSION = spot.glow + far_shadow_emission(
			far_amount, albedo, NORMAL, VIEW, VIEW_MATRIX, spot.rough, vec3(0.0));
}

#include "res://assets/shaders/scene_light.gdshaderinc"
