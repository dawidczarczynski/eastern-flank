// The facade grammar of the buildings (TASK-196b, BuildingFacadeLayout - its GDScript twin in
// src/presentation/buildings/building_facade_layout.gd; SHADER_LAYOUT is the layout block below,
// a test evaluates it for random walls and compares with the twin). LOD0 and LOD1, in wall space: the
// wall vertices carry CUSTOM1 = (wall length m, eaves m, role * 64 + floors, style + 32 * wall id)
// and UV = metres along the wall x metres of height. Windows (dark glass, frame, posts, sill and
// its shadow), the door or gate, the darker plinth, stains under the sills and new plaster on
// walls; moss / dirt on roofs. Every feature is a box filtered over the pixel's footprint in metres
// (no aliasing up close). Variety per building (playtest 1), hashed from its seed: window size
// jitter (in the layout block), frame / glass / shutter / plinth colours from small palettes,
// curtains per window, shutters and lighter surrounds on old houses, transoms by era, a painted or
// darker plinth of jittered height, a tint per wall and a macro noise over it (mean 1: the walls do
// not get darker on average).
//
// Distances (TASK-316): moss, stains, plaster lift and wall noise fade with the wall material
// (`detail`, 100 -> 200 m); what tells one window from the next (curtains, shutters, sills, glass
// tint) fades to its mean at 200 -> 340 m (`small`), before the nearest LOD hand-over (360 m); so
// LOD1 draws the same picture with windows, doors, gates and plinth alone. The window grid keeps
// its share of the wall at every distance: once a pixel nears the window size, and beyond `small`,
// the exact box filter of the whole grid takes over (building_train, SHADER_COVER), and that filter eases into the even
// tone of the window band where the pixel nears the bay (no moire) and at 600 -> 1000 m
// (`pattern`). The silhouette's walls have that tone from the CPU (BuildingFacadeLayout.far_tone).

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
// Means of the above over many windows: glass covered by a curtain (share of the curtained windows;
// net 0.6, drapes 0.54, blind 0.45) and the brightness of a planked door.
const float BUILDING_CURTAIN_MEAN = 0.53;
const float BUILDING_PLANKS_MEAN = 0.97;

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

// Metres of window from the start of a row of `count` windows (`size` wide, centres from `first`
// every `pitch`, thinned to `share`) to `x`: its difference over a pixel is the exact box filter of
// the row (BuildingFacadeLayout.train is the twin, SHADER_TRAIN this body).
float building_train(float x, float first, float pitch, float size, float count, float share) {
	float bay = clamp(floor((x - first) / pitch + 0.5), 0.0, max(count - 1.0, 0.0));
	float before = floor(bay * share + 0.0001);
	float here = floor((bay + 1.0) * share + 0.0001) - before;
	float metres = size * before + here * clamp(x - first - bay * pitch + 0.5 * size, 0.0, size);
	return metres;
}

// The mean colour of a curtain seen through the glass (the four palette entries).
vec3 building_mean_curtain() {
	return 0.25 * BUILDING_CURTAIN_SEEN * (building_palettes[0].rgb + building_palettes[1].rgb
			+ building_palettes[2].rgb + building_palettes[3].rgb);
}

// Shades the facade of one fragment: `info` CUSTOM1, `uv` metres, `fw` its footprint, `layer` the
// material layer, `seed` the building's hash (CUSTOM0.w), `detail`, `small` and `pattern` the fades
// above (LOD1 uses `pattern` only). `flat_share` is how much of the pixel is glass, frame or door
// (the caller flattens the normal map there).
void building_facade(vec4 info, vec2 uv, vec2 fw, float layer, float seed, float detail,
		float small, float pattern, inout vec3 albedo, inout float roughness, out float flat_share) {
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
#if BUILDING_LOD == 0
		// Roofs: moss / dirt in patches, stronger the older the building.
		float n = 0.65 * building_value_noise(uv * 0.35 + seed * 41.0)
				+ 0.35 * building_value_noise(uv * 1.3 + 7.0);
		float moss = weather.z * smoothstep(0.45, 0.85, n) * detail;
		vec3 tint = BUILDING_MOSS * (0.7 + 0.6 * building_value_noise(uv * 4.0));
		albedo = mix(albedo, tint, moss);
		roughness = mix(roughness, 1.0, moss);
#endif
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
#if BUILDING_LOD == 0
	if (detail > 0.0) {
		// A tint per wall and a macro noise over it, both around 1 (no darker walls on average).
		float wall_pick = building_facade_hash(vec2(wall_id * 3.7 + 1.0, seed * 211.0));
		float macro = 0.6 * building_value_noise(uv * 0.23 + seed * 53.0 + wall_id * 5.1)
				+ 0.4 * building_value_noise(uv * 0.71 + 11.0);
		albedo *= 1.0 + (building_wall_variety.x * (2.0 * wall_pick - 1.0)
				+ building_wall_variety.y * (2.0 * macro - 1.0)) * detail;
		// New plaster is lighter.
		if (abs(layer - building_plaster_layer) < 0.5) {
			albedo *= 1.0 + weather.w * detail;
		}
	}
#endif
	// The plinth (jittered height) is darker or painted.
	float plinth_h = facade_b.w + facade_e.z * (2.0 * building_pick(seed, 1.0) - 1.0);
	float plinth = clamp((plinth_h - v) / fw.y + 0.5, 0.0, 1.0);
	float painted = step(building_pick(seed, 2.0), variety.z);
	albedo *= 1.0 - weather.x * plinth * (1.0 - painted);
	albedo = mix(albedo, building_palette(8, building_pick(seed, 3.0)), 0.85 * plinth * painted);
	// Nothing above the eaves: the gable pieces share the wall's data, not its u.
	if (v > eaves) {
		return;
	}
	float share = facade_b.y;
	vec2 door_half = vec2(0.5 * door_w, 0.5 * door_h);
	vec2 door_centre = vec2(door_x, door_half.y);
	float door_cov = 0.0;
	float door_leaf = 0.0;
	if (door_on > 0.5) {
		door_cov = building_box(uv - door_centre, door_half, fw);
		door_leaf = building_box(uv - door_centre, door_half - BUILDING_FRAME_M, fw);
	}
	vec3 frame_colour = building_frame_colours[era * 4 + int(min(building_pick(seed, 7.0) * 4.0, 3.0))].rgb;
	vec3 door_colour = building_facade_d[style].rgb;
	// How much of the pixel shows its nearest window alone: LOD0, near, a pixel far smaller than the
	// window. The rest is the filtered grid, the whole of LOD1 (so the two LODs meet pixel for pixel).
	float single = 0.0;
#if BUILDING_LOD == 0
	float blur = smoothstep(0.4, 1.2, max(fw.x, fw.y) / max(min(win_h, width), 0.1));
	single = small * (1.0 - blur);
#endif
	// The whole grid's share of the pixel: the even tone of its band, the exact filter while the
	// grid can be seen, less the windows a door takes.
	float cover = 0.0;
	float fw_x = fw.x;
	float fw_y = fw.y;
	float band = (rows - 1.0) * floor_h + win_h;
	if (single < 1.0 && count * rows > 0.5 && v > sill - fw_y && v < sill + band + fw_y) {
		float keep_x = pattern * (1.0 - smoothstep(0.6, 1.1, fw_x / spacing));
		float keep_y = pattern * (1.0 - smoothstep(0.6, 1.1, fw_y / floor_h));
		float kept = share + strip * (1.0 - share);
		float length_m = max(wall_len, 0.1);
		float first_y = sill + 0.5 * win_h;
		float x0 = u - 0.5 * fw_x;
		float x1 = u + 0.5 * fw_x;
		float y0 = v - 0.5 * fw_y;
		float y1 = v + 0.5 * fw_y;
		float cover_x = width * floor(count * kept + 0.0001) / length_m;
		float in_band = clamp(min(y1, sill + band) - max(y0, sill), 0.0, fw_y) / fw_y;
		float cover_y = in_band * rows * win_h / max(band, 0.1);
		cover = cover_x * cover_y;
		if (pattern > 0.0 || door_on > 0.5) {
			float at_x0 = building_train(x0, first_x, spacing, width, count, kept);
			float at_x1 = building_train(x1, first_x, spacing, width, count, kept);
			float at_y0 = building_train(y0, first_y, floor_h, win_h, rows, 1.0);
			float at_y1 = building_train(y1, first_y, floor_h, win_h, rows, 1.0);
			cover_x += keep_x * ((at_x1 - at_x0) / fw_x - cover_x);
			cover_y += keep_y * ((at_y1 - at_y0) / fw_y - cover_y);
			cover = cover_x * cover_y;
			if (door_on > 0.5) {
				float reach_x = 0.5 * (width + door_w) + BUILDING_DOOR_GAP_M;
				float block_x = (floor(reach_x / spacing) + 0.5) * spacing + strip * wall_len;
				float block_rows = floor((door_h + BUILDING_DOOR_GAP_M - sill) / floor_h) + 0.5;
				float block_y = first_y + block_rows * floor_h;
				float from_x = door_x - block_x;
				float to_x = door_x + block_x;
				float at_from = building_train(from_x, first_x, spacing, width, count, kept);
				float at_to = building_train(to_x, first_x, spacing, width, count, kept);
				float at_block = building_train(block_y, first_y, floor_h, win_h, rows, 1.0);
				float lost_x = (at_to - at_from) / length_m;
				float lost_in = clamp(at_x1, at_from, at_to) - clamp(at_x0, at_from, at_to);
				lost_x += keep_x * (lost_in / fw_x - lost_x);
				float lost_rows = clamp(block_rows + 0.5, 0.0, rows);
				float lost_y = in_band * lost_rows * win_h / max(band, 0.1);
				float lost_up = (min(at_y1, at_block) - min(at_y0, at_block)) / fw_y;
				lost_y += keep_y * (lost_up - lost_y);
				cover = clamp(cover - door_on * lost_x * lost_y, 0.0, 1.0);
			}
		}
	}
	// How much of a window is glass (the rest is frame).
	float posted = max(step(1.1, width), strip);
	float transomed = step(building_pick(seed, 6.0), variety.y) * step(1.0, win_h) * (1.0 - strip);
	float pane = (1.0 - 2.0 * BUILDING_FRAME_M / max(width, 0.2)) * (1.0 - 2.0 * BUILDING_FRAME_M / win_h)
			* (1.0 - posted * 2.0 * BUILDING_POST_M / mix(max(width, 0.2), 1.5, strip))
			* (1.0 - transomed * 2.0 * BUILDING_POST_M / win_h);
	// The building's glass with the mean of its curtains behind it.
	vec3 pane_colour = building_palette(12, building_pick(seed, 8.0));
	float mean_curtain = BUILDING_CURTAIN_MEAN * variety.x;
	vec3 glass_colour = mix(1.05 * pane_colour, building_mean_curtain(), mean_curtain);
	if (single <= 0.0) {
		float seen = cover * pane;
		albedo = mix(albedo, mix(frame_colour, glass_colour, pane), cover);
		if (door_cov > 0.0) {
			albedo = mix(albedo, mix(door_colour * 0.6, door_colour * BUILDING_PLANKS_MEAN,
					door_leaf / door_cov), door_cov);
		}
		roughness = mix(roughness, 0.12, seen);
		roughness = mix(roughness, 0.55, cover - seen + door_cov);
		return;
	}
#if BUILDING_LOD == 0
	// The nearest window: its bay and row.
	float col = clamp(floor((u - first_x) / spacing + 0.5), 0.0, max(count - 1.0, 0.0));
	float cx = first_x + col * spacing;
	float row = clamp(floor((v - sill - 0.5 * win_h) / floor_h + 0.5), 0.0, max(rows - 1.0, 0.0));
	float win_y = row * floor_h + sill;
	float keep = strip > 0.5 ? 1.0
			: step(floor(col * share + 0.0001) + 0.5, floor((col + 1.0) * share + 0.0001));
	float has = step(0.5, count) * step(0.5, rows) * keep;
	vec2 half_win = vec2(0.5 * width, 0.5 * win_h);
	vec2 centre = vec2(cx, win_y + half_win.y);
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
			* posted;
	float transom = building_box(vec2(0.0, p.y - 0.2 * win_h), vec2(100.0, BUILDING_POST_M), fw)
			* transomed;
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
	float below = (win_y - 2.0 * BUILDING_SILL_M - v) / stain_len;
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
	// Farther away the filtered grid takes over.
	glass = mix(cover * pane, glass * has, single);
	frame = mix(cover * (1.0 - pane), frame * has, single);
	sill_lit *= has * single;
	sill_shadow *= has * single;
	stain *= has * (1.0 - blur) * detail;
	ring *= has * single;
	shutter *= has * single;
	float planks = building_box(vec2(u - 0.2 * floor(u / 0.2 + 0.5), 0.0), vec2(0.012, 100.0), fw)
			* step(2.0, door_w);
	// Glass: the building's tint, a little lighter or darker per window, the curtain behind it.
	vec3 curtain_colour = building_palette(0, fract(curtain_pick * 3.71)) * BUILDING_CURTAIN_SEEN;
	glass_colour = mix(glass_colour, mix(pane_colour * (0.8 + 0.5 * tint), curtain_colour, curtain),
			single);
	vec3 shutter_colour = building_palette(4, building_pick(seed, 9.0)) * (1.0 - 0.3 * louvre);
	albedo *= 1.0 + BUILDING_SURROUND_LIFT * ring;
	albedo *= 1.0 - stain;
	albedo *= 1.0 - 0.35 * sill_shadow;
	albedo = mix(albedo, BUILDING_SILL_COLOUR, sill_lit);
	albedo = mix(albedo, shutter_colour, shutter);
	albedo = mix(albedo, frame_colour, clamp(frame / max(1.0 - glass, 1e-3), 0.0, 1.0));
	albedo = mix(albedo, glass_colour, glass);
	vec3 leaf = door_colour * (1.0 - 0.25 * planks);
	albedo = mix(albedo, mix(door_colour * 0.6, leaf, door_leaf / max(door_cov, 1e-4)), door_cov);
	// Glass reflects more or less sharply per window.
	roughness = mix(roughness, mix(0.12, mix(0.04, 0.2, fract(tint * 5.3)), single), glass);
	roughness = mix(roughness, 0.55, (frame + door_cov + shutter));
	flat_share = clamp(glass + frame + door_cov + shutter, 0.0, 1.0);
#endif
}
