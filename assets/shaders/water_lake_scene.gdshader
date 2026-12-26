// The lakes of ULTRA (TASK-317e, ADR 0052; WaterSurfaces, SceneWater): dark water that mirrors the
// mood's clouds and the trees of its banks, a line of crowns from the forest's stand mask and the
// parks of the towns; with SceneWater.mirror_scale on, the lake nearest to the camera mirrors its
// banks, trees, island and houses instead (WaterMirror: a mirrored picture without light, its alpha
// is what stands before the sky). The mirror grows towards flat angles;
// wind patches wander over the water and leave a calm lee behind the trees. The bed shows through
// near the shore. HIGH draws its lakes with water_surface.gdshader.
// The mesh is the polygon grown past the shore; scene_shore_m clips it. It is pulled towards the
// camera, because coarse ground facets stand above the level near the shore.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://assets/shaders/mood_clouds.gdshaderinc"
#include "res://assets/shaders/scene_ground.gdshaderinc"
#include "res://assets/shaders/scene_shore.gdshaderinc"
#include "res://assets/shaders/scene_reeds.gdshaderinc"

uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float units_per_m = 0.0069;
uniform vec4 deep_color : source_color;
uniform vec4 shallow_color : source_color;
uniform vec4 pond_color : source_color;
uniform vec2 clear_m = vec2(2.0, 8.0);
uniform float mirror_base = 0.05;
uniform float mirror_power = 4.0;
uniform vec2 ripple = vec2(0.012, 0.07);
// How dark the cloud masses between the bright gaps are (0: none) and their size (metres).
uniform float sky_contrast = 0.0;
uniform float cloud_mass_m = 900.0;
uniform float gust_m = 140.0;
uniform float lee_m = 90.0;
uniform float sun_glint = 1.0;
uniform vec2 wind_dir = vec2(0.8, 0.6);

uniform bool outline_on = false;
uniform sampler2D outline_field : filter_linear, repeat_disable, hint_default_black;
uniform vec4 outline_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float outline_range = 8.0;

// The forest's stand mask (255 = trees) over forest_area (world x0, z0, x1, z1).
uniform bool forest_on = false;
uniform sampler2D forest_mask : filter_linear, repeat_disable;
uniform vec4 forest_area = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 tree_color : source_color;
uniform float tree_height_m = 20.0;
// The parks of the towns (TownGreenMap): the place of every cell, north-west corner and cells per
// unit, TownGreenRules.Place.PARK.
uniform bool parks_on = false;
uniform sampler2D town_places : filter_nearest, repeat_disable, hint_default_black;
uniform vec2 town_origin;
uniform float town_per_unit = 1.0;
uniform int town_park = -1;
// Steps along the mirrored ray to the trees and the width of a crown (metres).
const int TREE_STEPS = 20;
const float CROWN_M = 9.0;

// WaterMirror: its picture (upside down, sRGB, premultiplied), its strength, the level it is made
// for (world y) and how much wider than the screen it sees.
uniform sampler2D mirror_map : filter_linear, repeat_disable, hint_default_transparent;
uniform float mirror_on = 0.0;
uniform float mirror_level = 0.0;
uniform float mirror_wider = 1.0;
uniform vec3 mirror_light = vec3(0.6);

// The shore field (ShoreField: R = depth code) of the reed belts.
uniform bool scene_reeds_on = false;
uniform sampler2D shore_map : filter_nearest, repeat_disable, hint_default_black;
uniform vec4 shore_rect;
uniform float shore_texel;
uniform vec4 scene_reed_color : source_color = vec4(0.2, 0.19, 0.11, 1.0);
const float SHORE_RANGE_M = 4.0;

uniform float pull_base = 0.003;
uniform float pull_per_distance = 0.004;

varying vec3 world_pos;
varying float pond;
varying vec3 wave_normal;
varying float glint;
varying float glint_rough;

void vertex() {
	pond = CUSTOM0.x;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 pulled = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float dist = length(pulled.xyz);
	pulled.xyz -= pulled.xyz / max(dist, 0.001) * min(pull_base + pull_per_distance * dist, 0.2 * dist);
	POSITION = PROJECTION_MATRIX * pulled;
}

// Slope (x, z) of one ripple layer of `scale_m` metres that runs along `dir` at `speed` m/s, turned
// by `angle` radians so that no two layers share a lattice.
vec2 waves(vec2 p, vec2 dir, float speed, float scale_m, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	vec2 q = p - dir * speed * TIME;
	vec3 t = texture(normal_map, vec2(c * q.x + s * q.y, -s * q.x + c * q.y) / scale_m).rgb * 2.0 - 1.0;
	return vec2(c * t.x - s * t.y, s * t.x + c * t.y);
}

float stand(vec2 p_units) {
	vec2 uv = (p_units - forest_area.xy) / (forest_area.zw - forest_area.xy);
	vec2 in_area = step(vec2(0.0), uv) * step(uv, vec2(1.0));
	return texture(forest_mask, uv).r * in_area.x * in_area.y;
}

// Trees at a point: a forest or a park, not its water; they rise from the shore inland.
float trees_at(vec2 p_units) {
	float inland = 1.0;
	if (outline_on) {
		inland = smoothstep(0.0, 0.8, texture(outline_field, (p_units - outline_rect.xy) / outline_rect.zw).r * 2.0 - 1.0);
		if (inland <= 0.0) {
			return 0.0;
		}
	}
	float seen = forest_on ? stand(p_units) : 0.0;
	if (parks_on) {
		ivec2 c = ivec2(floor((p_units - town_origin) * town_per_unit));
		ivec2 cells = textureSize(town_places, 0);
		if (c.x >= 0 && c.y >= 0 && c.x < cells.x && c.y < cells.y) {
			seen = max(seen, int(round(texelFetch(town_places, c, 0).r * 255.0)) == town_park ? 1.0 : 0.0);
		}
	}
	return smoothstep(0.2, 0.7, seen) * inland;
}

// Share of the mirror image that is a tree line `away` from the point, for the elevation's tangent:
// the ray climbs over the trees it passes, whose crowns are of uneven height.
float tree_line(vec2 p_units, vec2 away, float tan_up) {
	float step_m = tree_height_m / max(tan_up, 0.04) / float(TREE_STEPS);
	float over = -100.0;
	for (int i = 1; i <= TREE_STEPS; i++) {
		float at_m = float(i) * step_m;
		vec2 hit = p_units + away * (at_m * units_per_m);
		float trees = trees_at(hit);
		if (trees > 0.0) {
			vec2 q = hit / (units_per_m * CROWN_M);
			float crown = tree_height_m * (0.72 + 0.32 * scene_noise(q) + 0.2 * scene_noise(q * 2.9 + 4.0));
			over = max(over, crown * sqrt(trees) - at_m * tan_up);
		}
	}
	return smoothstep(-1.5, 1.5, over);
}

// How much of the water at a point is a reed belt's floor of stems and old leaves.
float reed_floor(vec2 p_units, vec2 p_m) {
	vec2 f = (p_units - shore_rect.xy) / shore_texel - vec2(0.5);
	ivec2 i = ivec2(floor(f));
	ivec2 last = textureSize(shore_map, 0) - ivec2(1);
	if (i.x < 0 || i.y < 0 || i.x >= last.x || i.y >= last.y) {
		return 0.0;
	}
	vec4 c = vec4(texelFetch(shore_map, i, 0).r, texelFetch(shore_map, i + ivec2(1, 0), 0).r, texelFetch(shore_map, i + ivec2(0, 1), 0).r, texelFetch(shore_map, i + ivec2(1), 0).r) * 255.0;
	if (min(min(c.x, c.y), min(c.z, c.w)) < 0.5) {
		return 0.0;
	}
	vec4 depths = (c - 1.0) * 2.0 * SHORE_RANGE_M / 254.0 - SHORE_RANGE_M;
	vec2 u = f - vec2(i);
	float depth = mix(mix(depths.x, depths.y, u.x), mix(depths.z, depths.w, u.x), u.y);
	return smoothstep(0.1, 0.7, scene_reed_at(depth, 0.0, p_m));
}

vec3 to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void fragment() {
	vec2 p = world_pos.xz / units_per_m;
	float px_m = max(length(dFdx(world_pos)), length(dFdy(world_pos))) / units_per_m;
	float d = -outline_range;
	float cover = 1.0;
	if (outline_on) {
		vec2 uv = (world_pos.xz - outline_rect.xy) / outline_rect.zw;
		d = scene_shore_m(outline_field, uv, units_per_m / outline_rect.zw, outline_range, p, px_m);
		float edge = max(0.5 * px_m, 0.12);
		cover = 1.0 - smoothstep(-edge, edge, d);
		if (cover <= 0.0) {
			discard;
		}
	}
	vec3 to_eye = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
	to_eye.y = abs(to_eye.y);
	vec2 away = -to_eye.xz / max(length(to_eye.xz), 1e-4);

	// Wind: long patches that travel down-wind, none in the lee of trees.
	vec2 side = vec2(-wind_dir.y, wind_dir.x);
	vec2 g = vec2(dot(p, wind_dir) * 0.45 - TIME * 1.6, dot(p, side)) / gust_m;
	float gust = smoothstep(-0.35, 0.55, 0.65 * scene_noise(g) + 0.35 * scene_noise(g * 2.7 + 9.0));
	if (forest_on) {
		float shelter = max(stand(world_pos.xz - wind_dir * lee_m * 0.25 * units_per_m), max(0.8 * stand(world_pos.xz - wind_dir * lee_m * 0.6 * units_per_m), 0.5 * stand(world_pos.xz - wind_dir * lee_m * units_per_m)));
		gust *= 1.0 - 0.85 * smoothstep(0.1, 0.8, shelter);
	}
	// Short ripples end at the shore.
	float open = smoothstep(0.0, 6.0, -d);
	gust *= mix(0.35, 1.0, open);
	float tilt = mix(ripple.x, ripple.y, gust);
	vec2 slope = 0.5 * waves(p, wind_dir, 0.7, 9.7, 0.35) + 0.45 * waves(p, normalize(wind_dir + 0.5 * side), 0.9, 23.0, 1.27) + 0.5 * waves(p, normalize(wind_dir - 0.6 * side), 0.45, 3.9, 2.33);
	slope *= tilt;
	// Ripples smaller than a pixel only blur the mirror.
	float lost = smoothstep(0.1, 2.5, px_m);
	float rough = tilt * mix(0.5, 1.0, lost);

	vec3 n = normalize(vec3(-slope.x, 1.0, -slope.y));
	float facing = clamp(dot(n, to_eye), 0.0, 1.0);
	// Facets turned towards the eye count more: a rough surface mirrors less at flat angles.
	float fresnel = mirror_base + (1.0 - mirror_base) * pow(1.0 - max(facing, rough * 1.5), mirror_power);

	vec3 ray = reflect(-to_eye, n);
	ray.y = max(abs(ray.y), 0.015) + rough * 0.6;
	vec3 mirrored = mood_sky_colour(normalize(ray));
	// Dark cloud masses overhead with bright gaps, on the cloud layer the ray meets: finer than the
	// panorama, whose upper part is even.
	vec2 over = (world_pos.xz + ray.xz / (ray.y + 0.08) * cloud_height - mood_cloud_shift) / units_per_m;
	float mass = 0.6 * scene_noise(over / cloud_mass_m) + 0.4 * scene_noise(over / (cloud_mass_m * 0.37) + 5.0);
	float gap = smoothstep(-0.45, 0.6, mass);
	mirrored = mix(cloud_dark.rgb * energy * 0.6, mirrored, mix(1.0, gap, sky_contrast));
	float tan_up = ray.y / max(length(ray.xz), 1e-3);
	float here = mirror_on * (1.0 - step(2.0 * units_per_m, abs(world_pos.y - mirror_level)));
	if (here < 1.0 && (forest_on || parks_on)) {
		mirrored = mix(mirrored, tree_color.rgb * 0.45, 0.97 * (1.0 - here) * tree_line(world_pos.xz, away, tan_up));
	}
	if (here > 0.0) {
		// The ripple's tilt moves the picture up and down twice as far as sideways.
		vec2 right = normalize(vec2(-away.y, away.x));
		vec2 bend = slope * (1.0 - 0.75 * lost);
		vec2 shift = vec2(dot(bend, right), dot(bend, away) * 2.0) * PROJECTION_MATRIX[1][1] * 0.5;
		shift.x *= VIEWPORT_SIZE.y / VIEWPORT_SIZE.x;
		vec2 uv = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y) - 0.5;
		uv = (uv + vec2(shift.x, -shift.y)) / mirror_wider + 0.5;
		float blur = rough * 0.35 * PROJECTION_MATRIX[1][1] * 0.5;
		vec4 seen = 0.3 * texture(mirror_map, uv);
		seen += 0.22 * (texture(mirror_map, uv + vec2(0.0, blur * 0.5)) + texture(mirror_map, uv - vec2(0.0, blur * 0.5)));
		seen += 0.13 * (texture(mirror_map, uv + vec2(0.0, blur)) + texture(mirror_map, uv - vec2(0.0, blur)));
		mirrored = mirrored * (1.0 - seen.a * here) + to_linear(seen.rgb) * mirror_light * here;
	}

	// The body: dark, the bed shows through within clear_m of the shore.
	float clear = mix(clear_m.x, clear_m.y, 0.5 + 0.5 * scene_noise(p / 31.0 + 3.0));
	float depth = clamp(-d / clear, 0.0, 1.0);
	float body = 1.0 - (1.0 - depth) * (1.0 - depth);
	body = mix(0.25, 1.0, body);
	vec3 colour = mix(shallow_color.rgb, mix(deep_color.rgb, pond_color.rgb, pond), smoothstep(0.3, 1.0, depth));
	float reeds = scene_reeds_on ? reed_floor(world_pos.xz, p) : 0.0;
	colour = mix(colour, scene_reed_color.rgb, reeds);
	body = max(body, reeds);
	fresnel *= 1.0 - 0.85 * reeds;

	// Mirror over body over bed.
	float alpha = body + fresnel * (1.0 - body);
	ALBEDO = colour * (body * (1.0 - fresnel) / alpha);
	EMISSION = mirrored * (fresnel / alpha);
	ALPHA = alpha * cover;
	SPECULAR = 0.0;
	ROUGHNESS = 1.0;
	wave_normal = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	glint = sun_glint * fresnel * (1.0 - reeds);
	glint_rough = clamp(0.05 + rough * 1.6, 0.05, 0.3);
}

void light() {
	DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION * LIGHT_COLOR / PI;
	vec3 h = normalize(LIGHT + VIEW);
	float a2 = glint_rough * glint_rough;
	a2 *= a2;
	float nh = clamp(dot(wave_normal, h), 0.0, 1.0);
	float k = nh * nh * (a2 - 1.0) + 1.0;
	SPECULAR_LIGHT += min(a2 / (PI * k * k), 40.0) * 0.25 * glint * ATTENUATION * LIGHT_COLOR / PI;
}
