// The facade grammar of the buildings (TASK-196b, BuildingFacadeLayout - its GDScript twin in
// src/presentation/buildings/building_facade_layout.gd; SHADER_LAYOUT is the layout block below,
// a test evaluates it for random walls and compares with the twin). LOD0 only, in wall space: the
// wall vertices carry CUSTOM1 = (wall length m, eaves m, role * 64 + floors, style + 32 * wall id)
// and UV = metres along the wall x metres of height. Windows (dark glass, frame, posts, sill and
// its shadow), the door or gate, the darker plinth, stains under the sills and new plaster on
// walls; moss / dirt on roofs. Every feature is a box filtered over the pixel's footprint in metres
// (no aliasing up close) and falls back to its area average where the footprint nears the window
// size; the caller fades it all in with the material detail (60 -> 120 m).

// Per style (type * 3 + era, BuildingFacadeLayout.style_rows): a (floor height, window width,
// window height, sill), b (bay spacing, window share, strip, plinth height), c (door width, door
// height), d (door colour, linear); per era the frame colour and the weathering (plinth darkening,
// stain, roof moss, new plaster lift); the stain length range; the plaster texture layer.
uniform vec4 building_facade_a[32];
uniform vec4 building_facade_b[32];
uniform vec4 building_facade_c[32];
uniform vec4 building_facade_d[32];
uniform vec4 building_frame_colours[3];
uniform vec4 building_weathering[3];
uniform vec2 building_stain_m = vec2(0.5, 1.5);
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
const vec3 BUILDING_GLASS = vec3(0.022, 0.027, 0.033);
const vec3 BUILDING_SILL_COLOUR = vec3(0.42, 0.41, 0.39);
const vec3 BUILDING_MOSS = vec3(0.075, 0.085, 0.035);

float building_facade_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float building_value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = building_facade_hash(i);
	float b = building_facade_hash(i + vec2(1.0, 0.0));
	float c = building_facade_hash(i + vec2(0.0, 1.0));
	float d = building_facade_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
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
	float floor_h = facade_a.x;
	float win_w = facade_a.y;
	float win_h = facade_a.z;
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
	// New plaster is lighter; the plinth darker.
	if (abs(layer - building_plaster_layer) < 0.5) {
		albedo *= 1.0 + weather.w * amount;
	}
	float plinth = clamp((facade_b.w - v) / fw.y + 0.5, 0.0, 1.0);
	albedo *= 1.0 - weather.x * plinth * amount;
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
	has *= 1.0 - door_on * step(apart.x, half_win.x + door_half.x + BUILDING_DOOR_GAP_M)
			* step(apart.y, half_win.y + door_half.y + BUILDING_DOOR_GAP_M);
	vec2 p = uv - centre;
	float outer = building_box(p, half_win, fw);
	float glass = building_box(p, half_win - BUILDING_FRAME_M, fw);
	// Posts: one in the middle of a wide window (a cross on pre-war ones), every 1.5 m on a strip.
	float post_x = strip > 0.5 ? p.x - 1.5 * floor(p.x / 1.5 + 0.5) : p.x;
	float posts = building_box(vec2(post_x, 0.0), vec2(BUILDING_POST_M, 100.0), fw)
			* max(step(1.1, width), strip);
	float transom = building_box(vec2(0.0, p.y - 0.2 * win_h), vec2(100.0, BUILDING_POST_M), fw)
			* step(float(era), 0.5) * step(1.1, win_h) * (1.0 - strip);
	glass *= 1.0 - max(posts, transom);
	float frame = max(outer - glass, 0.0);
	vec2 sill_half = vec2(half_win.x + BUILDING_SILL_M, 0.5 * BUILDING_SILL_M);
	float sill_lit = building_box(p + vec2(0.0, half_win.y + sill_half.y), sill_half, fw);
	float sill_shadow = building_box(p + vec2(0.0, half_win.y + 3.0 * sill_half.y), sill_half, fw);
	// Stains run down from the sill, hashed length, streaky.
	float h = building_facade_hash(vec2(col + 17.0 * row, wall_id) + seed * 97.0);
	float stain_len = mix(building_stain_m.x, building_stain_m.y, h);
	float below = (y0 - 2.0 * BUILDING_SILL_M - v) / stain_len;
	float streak = 0.55 + 0.45 * building_facade_hash(vec2(floor(u * 9.0), wall_id + seed));
	float stain = weather.y * streak * step(0.0, below) * clamp(1.0 - below, 0.0, 1.0)
			* building_box(vec2(p.x, 0.0), vec2(0.8 * half_win.x, 100.0), fw);
	// Beyond the window size the footprint averages the pattern (no moire).
	float blur = smoothstep(0.4, 1.2, max(fw.x, fw.y) / max(min(win_h, width), 0.1));
	float average = clamp(width * win_h * mix(share, 1.0, strip) / (spacing * floor_h), 0.0, 0.6)
			* step(0.5, count) * step(sill, v) * step(v, (rows - 1.0) * floor_h + sill + win_h);
	glass = mix(glass * has, 0.75 * average, blur);
	frame = mix(frame * has, 0.25 * average, blur);
	sill_lit *= has * (1.0 - blur);
	sill_shadow *= has * (1.0 - blur);
	stain *= has * (1.0 - blur);
	float door_cov = building_box(uv - door_centre, door_half, fw) * door_on;
	float door_leaf = building_box(uv - door_centre, door_half - BUILDING_FRAME_M, fw) * door_on;
	float planks = building_box(vec2(u - 0.2 * floor(u / 0.2 + 0.5), 0.0), vec2(0.012, 100.0), fw)
			* step(2.0, door_w);
	vec3 frame_colour = building_frame_colours[era].rgb;
	vec3 door_colour = building_facade_d[style].rgb;
	float tint = building_facade_hash(vec2(col + 31.0 * row, wall_id) + seed * 13.0);
	// Glass: dark, a few windows lighter behind (curtains).
	vec3 glass_colour = BUILDING_GLASS * (0.8 + 0.5 * tint) + step(0.78, tint) * vec3(0.05, 0.045, 0.035);
	albedo *= 1.0 - stain * amount;
	albedo *= 1.0 - 0.35 * sill_shadow * amount;
	albedo = mix(albedo, BUILDING_SILL_COLOUR, sill_lit * amount);
	albedo = mix(albedo, frame_colour, frame * amount);
	albedo = mix(albedo, glass_colour, glass * amount);
	vec3 leaf = door_colour * (1.0 - 0.25 * planks);
	albedo = mix(albedo, mix(door_colour * 0.6, leaf, door_leaf / max(door_cov, 1e-4)), door_cov * amount);
	roughness = mix(roughness, 0.08, glass * amount);
	roughness = mix(roughness, 0.55, (frame + door_cov) * amount);
	flat_share = clamp(glass + frame + door_cov, 0.0, 1.0) * amount;
}
