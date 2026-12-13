// The facade grammar of the buildings (TASK-196b, BuildingFacadeLayout - its GDScript twin in
// src/presentation/buildings/building_facade_layout.gd; SHADER_LAYOUT is the layout block below,
// a test evaluates it for random walls and compares with the twin). LOD0 only, in wall space: the
// wall vertices carry CUSTOM1 = (wall length m, eaves m, role * 64 + floors, style + 32 * wall id)
// and UV = metres along the wall x metres of height. Windows (dark glass, frame, posts, sill and
// its shadow), the door or gate, the darker plinth, stains under the sills and new plaster on
// walls; moss / dirt on roofs. Every feature is a box filtered over the pixel's footprint in metres
// (no aliasing up close) and falls back to its area average where the footprint nears the window
// size; the caller fades it all in with the material detail (100 -> 200 m). Variety per building
// (playtest 1), hashed from its seed: window size jitter (in the layout block), frame / glass /
// shutter / plinth colours from small palettes, curtains per window, shutters and lighter
// surrounds on old houses, transoms by era, a painted or darker plinth of jittered height, a tint
// per wall and a macro noise over it (mean 1: the walls do not get darker on average).

// Per style (type * 3 + era, BuildingFacadeLayout.style_rows): a (floor height, window width,
// window height, sill), b (bay spacing, window share, strip, plinth height), c (door width, door
// height), d (door colour, linear); per era the frame colour and the weathering (plinth darkening,
// stain, roof moss, new plaster lift); the stain length range; the plaster texture layer.
uniform vec4 building_facade_a[32];
uniform vec4 building_facade_b[32];
uniform vec4 building_facade_c[32];
uniform vec4 building_facade_d[32];
// Per style: window width / height jitter (share, +-), plinth jitter (m, +-), shutter share.
uniform vec4 building_facade_e[32];
// BuildingStyleData.FRAME_VARIANTS frame colours per era (era major).
uniform vec4 building_frame_colours[12];
uniform vec4 building_weathering[3];
// Per era: curtain share (windows), transom, painted plinth and surround share (buildings).
uniform vec4 building_era_variety[3];
// PALETTE_N linear colours each: curtains, shutters, painted plinths, glass.
uniform vec4 building_palettes[16];
uniform vec2 building_stain_m = vec2(0.5, 1.5);
// Per wall tint and macro noise (share of the albedo, +-).
uniform vec2 building_wall_variety = vec2(0.05, 0.08);
uniform float building_plaster_layer = 0.0;

// BuildingFacadeLayout constants (a test compares).
const float BUILDING_STRIP_END_M = 1.0;
const float BUILDING_EAVES_GAP_M = 0.3;
const float BUILDING_DOOR_END_M = 0.3;
const float BUILDING_DOOR_GAP_M = 0.1;
const float BUILDING_ROLE_STRIDE = 64.0;
const float BUILDING_STYLE_STRIDE = 32.0;
// Look constants: frame and post width, sill depth (metres), glass, sill and moss colours (linear).
const float BUILDING_FRAME_M = 0.07;
const float BUILDING_POST_M = 0.035;
const float BUILDING_SILL_M = 0.05;
const vec3 BUILDING_SILL_COLOUR = vec3(0.42, 0.41, 0.39);
const vec3 BUILDING_MOSS = vec3(0.075, 0.085, 0.035);
// A curtain seen through the glass (share of its colour), the width of a side curtain and the
// height of a blind (share of the window), the gap a pair of shutters needs between two windows
// (metres), the louvre pitch, the width of a window surround and its lift.
const float BUILDING_CURTAIN_SEEN = 0.4;
const float BUILDING_DRAPE_SHARE = 0.27;
const float BUILDING_BLIND_SHARE = 0.45;
const float BUILDING_SHUTTER_GAP_M = 0.3;
const float BUILDING_LOUVRE_M = 0.09;
const float BUILDING_SURROUND_M = 0.12;
const float BUILDING_SURROUND_LIFT = 0.14;

// A per-building number in 0..1 (`k` picks which).
float building_pick(float seed, float k) {
	return building_facade_hash(vec2(seed * 413.0 + k * 1.37, k * 7.0 + 3.0));
}

// Colour `pick` (0..1) of palette `first` (building_palettes, 4 entries).
vec3 building_palette(int first, float pick) {
	return building_palettes[first + int(min(pick * 4.0, 3.0))].rgb;
}

// Share of a pixel (centre `p`, footprint `fw`, metres) inside the box |p| <= half_size: the box
// filter per axis, exact for one box at any distance.
float building_box(vec2 p, vec2 half_size, vec2 fw) {
	vec2 lo = max(p - 0.5 * fw, -half_size);
	vec2 hi = min(p + 0.5 * fw, half_size);
	vec2 c = clamp((hi - lo) / fw, 0.0, 1.0);
	return c.x * c.y;
}

// Shades the facade of one fragment: `info` CUSTOM1, `uv` metres, `fw` its footprint, `layer` the
// material layer, `seed` the building's hash (CUSTOM0.w), `amount` the detail fade. `flat_share`
// is how much of the pixel is glass, frame or door (the caller flattens the normal map there).
void building_facade(vec4 info, vec2 uv, vec2 fw, float layer, float seed, float amount,
		inout vec3 albedo, inout float roughness, out float flat_share) {
	flat_share = 0.0;
	float role = floor(info.z / BUILDING_ROLE_STRIDE + 0.001);
	int style = int(mod(info.w + 0.5, BUILDING_STYLE_STRIDE));
	float wall_id = floor((info.w + 0.5) / BUILDING_STYLE_STRIDE);
	int era = style % 3;
	vec4 weather = building_weathering[era];
	if (role > 3.5) {
		return;
	}
	if (role > 2.5) {
		// Roofs: moss / dirt in patches, stronger the older the building.
		float n = 0.65 * building_value_noise(uv * 0.35 + seed * 41.0)
				+ 0.35 * building_value_noise(uv * 1.3 + 7.0);
		float moss = weather.z * smoothstep(0.45, 0.85, n) * amount;
		vec3 tint = BUILDING_MOSS * (0.7 + 0.6 * building_value_noise(uv * 4.0));
		albedo = mix(albedo, tint, moss);
		roughness = mix(roughness, 1.0, moss);
		return;
	}
	float wall_len = info.x;
	float eaves = info.y;
	float floors = info.z - role * BUILDING_ROLE_STRIDE;
	float blank = step(1.5, role);
	float door = step(0.5, role) * (1.0 - blank);
	vec4 facade_a = building_facade_a[style];
	vec4 facade_b = building_facade_b[style];
	vec4 facade_c = building_facade_c[style];
	vec4 facade_e = building_facade_e[style];
	float facade_seed = seed;
	float floor_h = facade_a.x;
	float jit_w = facade_seed * 7.37 + 0.5;
	jit_w = jit_w - floor(jit_w);
	float jit_h = facade_seed * 11.13 + 0.5;
	jit_h = jit_h - floor(jit_h);
	float win_w = facade_a.y * (1.0 + facade_e.x * (2.0 * jit_w - 1.0));
	float win_h = facade_a.z * (1.0 + facade_e.y * (2.0 * jit_h - 1.0));
	float sill = facade_a.w;
	float spacing = facade_b.x;
	float strip = facade_b.z;
	float door_w = facade_c.x;
	float door_h = facade_c.y;
	float open = 1.0 - blank;
	float bays = floor(wall_len / spacing + 0.0001) * open;
	float strip_n = clamp(floor(wall_len - 2.0 * BUILDING_STRIP_END_M - win_w) + 1.0, 0.0, 1.0) * open;
	float count = bays + strip * (strip_n - bays);
	float first_x = 0.5 * (wall_len - (bays - 1.0) * spacing);
	first_x = first_x + strip * (0.5 * wall_len - first_x);
	float width = win_w + strip * (wall_len - 2.0 * BUILDING_STRIP_END_M - win_w);
	float rows_fit = floor((eaves - sill - win_h - BUILDING_EAVES_GAP_M) / floor_h + 0.0001);
	float rows = clamp(rows_fit + 1.0, 0.0, floors);
	float door_fits = clamp(floor(wall_len - door_w - 2.0 * BUILDING_DOOR_END_M) + 1.0, 0.0, 1.0);
	float door_on = door * door_fits * clamp(floor(eaves - door_h) + 1.0, 0.0, 1.0);
	float door_x = 0.5 * wall_len + (floor(0.5 * bays) + 0.5 - 0.5 * bays) * spacing * min(bays, 1.0);
	float u = uv.x;
	float v = uv.y;
	vec4 variety = building_era_variety[era];
	// A tint per wall and a macro noise over it, both around 1 (no darker walls on average).
	float wall_pick = building_facade_hash(vec2(wall_id * 3.7 + 1.0, seed * 211.0));
	float macro = 0.6 * building_value_noise(uv * 0.23 + seed * 53.0 + wall_id * 5.1)
			+ 0.4 * building_value_noise(uv * 0.71 + 11.0);
	albedo *= 1.0 + (building_wall_variety.x * (2.0 * wall_pick - 1.0)
			+ building_wall_variety.y * (2.0 * macro - 1.0)) * amount;
	// New plaster is lighter; the plinth (jittered height) darker or painted.
	if (abs(layer - building_plaster_layer) < 0.5) {
		albedo *= 1.0 + weather.w * amount;
	}
	float plinth_h = facade_b.w + facade_e.z * (2.0 * building_pick(seed, 1.0) - 1.0);
	float plinth = clamp((plinth_h - v) / fw.y + 0.5, 0.0, 1.0) * amount;
	float painted = step(building_pick(seed, 2.0), variety.z);
	albedo *= 1.0 - weather.x * plinth * (1.0 - painted);
	albedo = mix(albedo, building_palette(8, building_pick(seed, 3.0)), 0.85 * plinth * painted);
	// Nothing above the eaves: the gable pieces share the wall's data, not its u.
	if (v > eaves) {
		return;
	}
	float share = facade_b.y;
	// The nearest window: its bay and row.
	float col = clamp(floor((u - first_x) / spacing + 0.5), 0.0, max(count - 1.0, 0.0));
	float cx = first_x + col * spacing;
	float row = clamp(floor((v - sill - 0.5 * win_h) / floor_h + 0.5), 0.0, max(rows - 1.0, 0.0));
	float y0 = row * floor_h + sill;
	float keep = strip > 0.5 ? 1.0
			: step(floor(col * share + 0.0001) + 0.5, floor((col + 1.0) * share + 0.0001));
	float has = step(0.5, count) * step(0.5, rows) * keep;
	vec2 half_win = vec2(0.5 * width, 0.5 * win_h);
	vec2 centre = vec2(cx, y0 + half_win.y);
	vec2 door_half = vec2(0.5 * door_w, 0.5 * door_h);
	vec2 door_centre = vec2(door_x, door_half.y);
	vec2 apart = abs(centre - door_centre);
	float near_door = door_on * step(apart.y, half_win.y + door_half.y + BUILDING_DOOR_GAP_M);
	has *= 1.0 - near_door * step(apart.x, half_win.x + door_half.x + BUILDING_DOOR_GAP_M);
	// Shutters (old houses): a pair beside each window where the bay leaves room for them.
	float shutters = step(building_pick(seed, 4.0), facade_e.w) * (1.0 - strip)
			* step(2.0 * width + BUILDING_SHUTTER_GAP_M, spacing)
			* (1.0 - near_door * step(apart.x, 2.0 * half_win.x + door_half.x + BUILDING_DOOR_GAP_M));
	float surround = step(building_pick(seed, 5.0), variety.w) * (1.0 - strip);
	vec2 p = uv - centre;
	float outer = building_box(p, half_win, fw);
	float glass = building_box(p, half_win - BUILDING_FRAME_M, fw);
	// Posts: one in the middle of a wide window, every 1.5 m on a strip; a transom on the
	// buildings of the era's transom share.
	float post_x = strip > 0.5 ? p.x - 1.5 * floor(p.x / 1.5 + 0.5) : p.x;
	float posts = building_box(vec2(post_x, 0.0), vec2(BUILDING_POST_M, 100.0), fw)
			* max(step(1.1, width), strip);
	float transom = building_box(vec2(0.0, p.y - 0.2 * win_h), vec2(100.0, BUILDING_POST_M), fw)
			* step(building_pick(seed, 6.0), variety.y) * step(1.0, win_h) * (1.0 - strip);
	glass *= 1.0 - max(posts, transom);
	float frame = max(outer - glass, 0.0);
	vec2 sill_half = vec2(half_win.x + BUILDING_SILL_M, 0.5 * BUILDING_SILL_M);
	float sill_lit = building_box(p + vec2(0.0, half_win.y + sill_half.y), sill_half, fw);
	float sill_shadow = building_box(p + vec2(0.0, half_win.y + 3.0 * sill_half.y), sill_half, fw);
	float ring = max(building_box(p, half_win + BUILDING_SURROUND_M, fw) - outer, 0.0) * surround;
	vec2 shutter_half = vec2(0.25 * width, half_win.y);
	float shutter = (building_box(p - vec2(half_win.x + shutter_half.x, 0.0), shutter_half, fw)
			+ building_box(p + vec2(half_win.x + shutter_half.x, 0.0), shutter_half, fw)) * shutters;
	float louvre = building_box(vec2(0.0, p.y - BUILDING_LOUVRE_M * floor(p.y / BUILDING_LOUVRE_M + 0.5)),
			vec2(100.0, 0.012), fw);
	// Stains run down from the sill, hashed length, streaky.
	float h = building_facade_hash(vec2(col + 17.0 * row, wall_id) + seed * 97.0);
	float stain_len = mix(building_stain_m.x, building_stain_m.y, h);
	float below = (y0 - 2.0 * BUILDING_SILL_M - v) / stain_len;
	float streak = 0.55 + 0.45 * building_facade_hash(vec2(floor(u * 9.0), wall_id + seed));
	float stain = weather.y * streak * step(0.0, below) * clamp(1.0 - below, 0.0, 1.0)
			* building_box(vec2(p.x, 0.0), vec2(0.8 * half_win.x, 100.0), fw);
	// Curtains per window: a net over the glass, a pair of side curtains or a blind at the top.
	float tint = building_facade_hash(vec2(col + 31.0 * row, wall_id) + seed * 13.0);
	float curtain_pick = building_facade_hash(vec2(col + 7.0 * row + 0.5, wall_id + 0.25) + seed * 29.0);
	float curtain_on = step(curtain_pick, variety.x);
	float kind = floor(fract(curtain_pick * 7.13) * 3.0);
	vec2 drape_half = vec2(0.5 * BUILDING_DRAPE_SHARE * width, half_win.y);
	float drapes = building_box(p - vec2(half_win.x - drape_half.x, 0.0), drape_half, fw)
			+ building_box(p + vec2(half_win.x - drape_half.x, 0.0), drape_half, fw);
	vec2 blind_half = vec2(half_win.x, 0.5 * BUILDING_BLIND_SHARE * win_h);
	float blind = building_box(p - vec2(0.0, half_win.y - blind_half.y), blind_half, fw);
	float curtain = curtain_on * (kind < 0.5 ? 0.6 : (kind < 1.5 ? drapes : blind));
	// Beyond the window size the footprint averages the pattern (no moire).
	float blur = smoothstep(0.4, 1.2, max(fw.x, fw.y) / max(min(win_h, width), 0.1));
	float average = clamp(width * win_h * mix(share, 1.0, strip) / (spacing * floor_h), 0.0, 0.6)
			* step(0.5, count) * step(sill, v) * step(v, (rows - 1.0) * floor_h + sill + win_h);
	curtain = mix(curtain, 0.3 * variety.x, blur);
	glass = mix(glass * has, 0.75 * average, blur);
	frame = mix(frame * has, 0.25 * average, blur);
	sill_lit *= has * (1.0 - blur);
	sill_shadow *= has * (1.0 - blur);
	stain *= has * (1.0 - blur);
	ring *= has * (1.0 - blur);
	shutter *= has * (1.0 - blur);
	float door_cov = building_box(uv - door_centre, door_half, fw) * door_on;
	float door_leaf = building_box(uv - door_centre, door_half - BUILDING_FRAME_M, fw) * door_on;
	float planks = building_box(vec2(u - 0.2 * floor(u / 0.2 + 0.5), 0.0), vec2(0.012, 100.0), fw)
			* step(2.0, door_w);
	vec3 frame_colour = building_frame_colours[era * 4 + int(min(building_pick(seed, 7.0) * 4.0, 3.0))].rgb;
	vec3 door_colour = building_facade_d[style].rgb;
	// Glass: the building's tint, a little lighter or darker per window, the curtain behind it.
	vec3 glass_colour = building_palette(12, building_pick(seed, 8.0)) * (0.8 + 0.5 * tint);
	vec3 curtain_colour = building_palette(0, fract(curtain_pick * 3.71)) * BUILDING_CURTAIN_SEEN;
	glass_colour = mix(glass_colour, curtain_colour, curtain);
	vec3 shutter_colour = building_palette(4, building_pick(seed, 9.0)) * (1.0 - 0.3 * louvre);
	albedo *= 1.0 + BUILDING_SURROUND_LIFT * ring * amount;
	albedo *= 1.0 - stain * amount;
	albedo *= 1.0 - 0.35 * sill_shadow * amount;
	albedo = mix(albedo, BUILDING_SILL_COLOUR, sill_lit * amount);
	albedo = mix(albedo, shutter_colour, shutter * amount);
	albedo = mix(albedo, frame_colour, frame * amount);
	albedo = mix(albedo, glass_colour, glass * amount);
	vec3 leaf = door_colour * (1.0 - 0.25 * planks);
	albedo = mix(albedo, mix(door_colour * 0.6, leaf, door_leaf / max(door_cov, 1e-4)), door_cov * amount);
	// Glass reflects more or less sharply per window.
	roughness = mix(roughness, mix(0.04, 0.2, fract(tint * 5.3)), glass * amount);
	roughness = mix(roughness, 0.55, (frame + door_cov + shutter) * amount);
	flat_share = clamp(glass + frame + door_cov + shutter, 0.0, 1.0) * amount;
}
