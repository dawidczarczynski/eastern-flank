// Water surface of a WaterNetwork reach or lake (TASK-223e, ADR 0034 decision 4): a flat mesh at
// the water's own level, a calm sky-reflecting surface. One shader, two meshes:
//  - reach (`lake` false): a strip along the river. UV.x = metres along the flow, UV.y = across in
//    half widths (0 on the centre line, +-1 at the data water edge, beyond it the mesh margin),
//    CUSTOM0 = (outward XZ direction, half width in metres, fade at a source end). The shoreline is
//    the data outline (a river narrower than the terrain's vertex spacing is not cut by the ground
//    mesh) with small bank detail <= 10 % of the width that never moves the centre line; the strip
//    is pulled towards the camera along the view ray like the road ribbons, so the coarse terrain
//    mesh does not bury it.
//  - lake (`lake` true): the polygon grown past the shore; the terrain mesh cuts the shoreline: the
//    colour follows the depth below the surface (scene depth) and the alpha fades to 0 where the
//    ground meets it.
// Compatibility renderer safe (depth texture only, no screen reads of colour).

shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

uniform bool lake = false;
// World units per metre (horizontal) and per metre of height.
uniform float units_per_m = 0.0069;
uniform float y_per_m = 0.0104;

// Colours per water type (WaterLookSettings): the reach colours, the lake colours and the pond
// colours (a lake mesh vertex carries the pond share in CUSTOM0.x).
uniform vec4 shallow_color : source_color = vec4(0.36, 0.38, 0.22, 1.0);
uniform vec4 deep_color : source_color = vec4(0.17, 0.21, 0.13, 1.0);
// The other water's colours (the lake's on a reach strip, the reaches' on a lake) and, on a lake,
// the mouths of the reaches (WaterField.mouth_image, TASK-229: R = lake share x G, G = weight):
// along a mouth's funnel the colour, sky and glint turn from the reach's into the lake's.
uniform vec4 blend_shallow_color : source_color = vec4(0.2, 0.29, 0.27, 1.0);
uniform vec4 blend_deep_color : source_color = vec4(0.09, 0.16, 0.16, 1.0);
uniform sampler2D mouth_field : filter_linear, repeat_disable, hint_default_black;
uniform vec4 mouth_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 pond_shallow_color : source_color = vec4(0.2, 0.36, 0.17, 1.0);
uniform vec4 pond_deep_color : source_color = vec4(0.1, 0.22, 0.12, 1.0);
uniform vec4 sky_color : source_color = vec4(0.62, 0.76, 0.88, 1.0);
uniform float sky_strength = 0.4;
uniform float shallow_alpha = 0.86;
uniform float deep_alpha = 0.96;
// A lake is opaque from `deep_m` down: whatever the ground mesh paints under it (crop rows, detail)
// must not show through as faint stripes.
uniform float lake_deep_alpha = 1.0;
// Lake depth (metres) at which the colour is fully deep, and the depth over which the alpha rises
// from 0 at the shoreline.
uniform float deep_m = 1.0;
// A river is fully deep at this depth (metres) where the scene depth resolves its bed.
uniform float river_deep_m = 1.2;
// A thin crisp shoreline: the alpha rises over this depth, and the water is a darker wet edge
// (wet_color) over the first wet_edge_m metres of depth, no pale halo.
uniform float shore_soft_m = 0.02;
uniform vec4 wet_color : source_color = vec4(0.06, 0.14, 0.17, 1.0);
uniform float wet_edge_m = 0.1;
// Ripple detail fades where a pixel covers more than ripple_fade_m.x metres of water (up to
// ripple_fade_m.y: gone) - distance and grazing angle - so the surface does not alias into stripes.
uniform vec2 ripple_fade_m = vec2(0.04, 0.2);
// Highest share of the sky colour added by the fresnel term (a river at a grazing angle is not white).
uniform float fresnel_max = 0.3;
// A river mesh must match the ground shader's river paint (an unlit-looking albedo), so its sky
// emission and specular are scaled down: no colour seam where the mesh hands over to the paint.
uniform float reach_sky_share = 0.2; // WaterLookSettings
uniform float reach_specular = 0.1;

// Bank detail: the edge wanders by up to this share of the half width (<= 0.1), along `detail_m`.
uniform float detail_share = 0.1;
uniform float detail_m = 9.0;
uniform float min_px = 1.5;
// Pull towards the camera along the view ray (world units): just enough to keep the strip off the
// z-fighting ground, not enough to draw it over a bank (the terrain mesh is carved into a trough at
// the water level, WaterTerrain.drawn_height_at).
uniform float pull_base = 0.0008;
uniform float pull_per_distance = 0.0006;
// A reach is hidden where the scene depth shows the ground above its surface by more than
// ground_tol.x metres + ground_tol.y per metre one pixel covers: water never climbs a bank.
uniform vec2 ground_tol = vec2(0.3, 3.0);
// Lake outline (WaterField lake plane, signed distance in +-outline_range metres around 0.5, over
// outline_rect = x, z, w, d in world units): the lake mesh is clipped to the smooth outline.
uniform bool clip_to_outline = false;
uniform sampler2D outline_field : filter_linear, repeat_disable, hint_default_white;
uniform vec4 outline_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float outline_range = 8.0;

uniform vec2 ripple_m = vec2(11.0, 6.5);
// 1 = ripples flow at the reach's own speed (UV2.x, m/s), 0 = still (GraphicsQuality river_flow).
uniform float flow_scale = 1.0;
// The two ripple layers cycle every flow_cycle_s seconds (two phases cross-faded), so reaches of
// different speeds never shear the pattern.
uniform float flow_cycle_s = 6.0;

// Bank reflection fake (TASK-223i): the stand mask of the forest (L8, 255 = trees, over
// forest_area = world x0, z0, x1, z1) darkens the sky reflection near a shore. Trees of
// tree_height_m are reflected up to reflect_reach heights away from the pixel, along the view
// ray mirrored on the water; a steeper view reaches less far.
uniform bool bank_reflection = false;
uniform sampler2D forest_mask : filter_linear, repeat_disable;
uniform vec4 forest_area = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 tree_color : source_color = vec4(0.02, 0.045, 0.03, 1.0);
uniform float tree_height_m = 18.0;
uniform float reflect_reach = 1.5;
uniform float reflect_strength = 0.85;
uniform float normal_scale = 0.3;
uniform float roughness = 0.04;
// Roughness where the ripples have faded: kept low so the sun glint stays a tight path, not a white sheet.
uniform float roughness_far = 0.07;
uniform vec2 wind_direction = vec2(0.8, 0.6);

varying vec3 world_pos;
varying vec3 reach; // along (m), across (half widths), half width (m)
varying float source_fade;
varying float flow_mps;
varying float pond;
varying float mouth_lake; // the lake's share of a reach vertex (UV2.y)

void vertex() {
	if (!lake) {
		vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
		float pixels_per_unit = PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y * 0.5 / max(-view.z, 0.01);
		float wanted = 0.5 * min_px / pixels_per_unit;
		float half_u = CUSTOM0.z * units_per_m;
		float widen = max(1.0, wanted / max(half_u, 1e-5));
		VERTEX.xz += CUSTOM0.xy * abs(UV.y) * half_u * (widen - 1.0);
		reach = vec3(UV.x, UV.y, CUSTOM0.z);
		source_fade = CUSTOM0.w;
		flow_mps = UV2.x * flow_scale;
		mouth_lake = UV2.y;
	} else {
		pond = CUSTOM0.x;
		mouth_lake = 1.0;
	}
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Writing POSITION anywhere replaces the default projection on every path: always write it.
	vec4 pulled = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (!lake) {
		float dist = length(pulled.xyz);
		pulled.xyz -= pulled.xyz / max(dist, 0.001) * (pull_base + pull_per_distance * dist);
	}
	POSITION = PROJECTION_MATRIX * pulled;
}

float scene_world_y(vec2 screen_uv, mat4 inv_proj, mat4 inv_view) {
	float d = textureLod(depth_texture, screen_uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, d * 2.0 - 1.0);
#else
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, d);
#endif
	vec4 view = inv_proj * vec4(ndc, 1.0);
	view.xyz /= view.w;
	return (inv_view * vec4(view.xyz, 1.0)).y;
}

// One ripple layer scrolled along `dir` at `speed` (m/s): two phases of a `cycle` s sawtooth,
// cross-faded with a triangle weight, so the offset stays bounded whatever the speed.
vec3 flowing(vec2 uv, vec2 dir, float speed, float cycle, float scale_m) {
	vec3 sum = vec3(0.0);
	for (int k = 0; k < 2; k++) {
		float f = fract(TIME / cycle + 0.5 * float(k));
		float w = 1.0 - abs(2.0 * f - 1.0);
		sum += w * texture(normal_map, (uv - dir * speed * cycle * f) / scale_m).rgb;
	}
	return sum;
}

// Share 0..1 of the reflection that is a tree line: trees of the stand mask `p` (world units)
// away along `away` (unit XZ), at the distances the view elevation lets reach the surface.
float forest_reflection(vec2 p_units, vec2 away, float tan_elev, vec2 jitter) {
	float tree_m = tree_height_m;
	float reach_m = min(tree_m / max(tan_elev, 0.02), tree_m * reflect_reach);
	float sum = 0.0;
	float weights = 0.0;
	for (int i = 1; i <= 4; i++) {
		float u = float(i) * 0.25;
		vec2 q = p_units + (away * (u * reach_m) + jitter * u * reach_m) * units_per_m;
		vec2 uv = (q - forest_area.xy) / (forest_area.zw - forest_area.xy);
		float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
		float w = 1.0 - 0.5 * u;
		sum += texture(forest_mask, uv).r * inside * w;
		weights += w;
	}
	return clamp(sum / weights * 1.6, 0.0, 1.0);
}

void fragment() {
	vec3 colour;
	float alpha;
	vec2 dir_a;
	vec2 dir_b;
	vec2 uv_a;
	vec2 uv_b;
	float speed_a = 0.0;
	float speed_b = 0.0;
	float scale_a = ripple_m.x;
	float scale_b = ripple_m.y;
	float lake_k = 1.0;
	if (lake) {
		float depth_m = max(world_pos.y - scene_world_y(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX), 0.0) / y_per_m;
		float t = clamp(depth_m / deep_m, 0.0, 1.0);
		// A lake is dark blue-green, a pond green. The deep colour needs to be reached within a
		// metre: the far bed (coarse ground mesh, depth precision) must not draw bands.
		vec3 shallow = mix(shallow_color.rgb, pond_shallow_color.rgb, pond);
		vec3 deep = mix(deep_color.rgb, pond_deep_color.rgb, pond);
		colour = mix(shallow, deep, smoothstep(0.0, 1.0, t));
		vec4 mouth = texture(mouth_field, (world_pos.xz - mouth_rect.xy) / mouth_rect.zw);
		if (mouth.g > 0.002) {
			lake_k = mix(1.0, clamp(mouth.r / mouth.g, 0.0, 1.0), clamp(mouth.g, 0.0, 1.0));
			vec3 river = mix(blend_shallow_color.rgb, blend_deep_color.rgb, clamp(depth_m / river_deep_m, 0.0, 1.0));
			colour = mix(river, colour, lake_k);
		}
		colour = mix(wet_color.rgb, colour, smoothstep(0.0, wet_edge_m, depth_m));
		alpha = mix(shallow_alpha, lake_deep_alpha, t) * smoothstep(0.0, shore_soft_m, depth_m);
		if (clip_to_outline) {
			float d_outline = (texture(outline_field, (world_pos.xz - outline_rect.xy) / outline_rect.zw).r - 0.5) * 2.0 * outline_range;
			float px_m = max(length(dFdx(world_pos)), length(dFdy(world_pos))) / units_per_m;
			float soft = max(0.5 * px_m, 0.1);
			alpha *= 1.0 - smoothstep(-soft, soft, d_outline);
		}
		vec2 wind = normalize(wind_direction);
		dir_a = -wind;
		dir_b = wind * 0.8 - vec2(-wind.y, wind.x) * 0.6;
		speed_a = 0.5;
		speed_b = 0.4;
		vec2 p = world_pos.xz / units_per_m;
		uv_a = p;
		uv_b = p;
	} else {
		float a = abs(reach.y);
		// Bank detail: the water edge wanders along the bank, at most detail_share of the half width.
		float n = texture(normal_map, vec2(reach.x / detail_m, 0.37)).r * 2.0 - 1.0;
		float edge = 1.0 + detail_share * n;
		float t = clamp(a / max(edge, 0.01), 0.0, 1.0);
		colour = mix(deep_color.rgb, shallow_color.rgb, smoothstep(0.2, 1.0, t));
		// Where the scene depth resolves the bed (the ground mesh leaves it below the surface) the
		// colour follows the depth instead of the distance from the centre line.
		float scene_y = scene_world_y(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
		float depth_m = max(world_pos.y - scene_y, 0.0) / y_per_m;
		float resolved = smoothstep(0.03, 0.2, depth_m);
		vec3 by_depth = mix(shallow_color.rgb, deep_color.rgb, clamp(depth_m / river_deep_m, 0.0, 1.0));
		colour = mix(colour, by_depth, resolved);
		lake_k = mouth_lake;
		vec3 lake_colour = mix(blend_shallow_color.rgb, blend_deep_color.rgb, smoothstep(0.0, 1.0, clamp(depth_m / deep_m, 0.0, 1.0)));
		colour = mix(colour, lake_colour, lake_k);
		alpha = mix(deep_alpha, shallow_alpha, t) * (1.0 - smoothstep(edge - 0.06, edge + 0.03, a));
		alpha *= smoothstep(0.0, 1.0, source_fade);
		// No water over a bank: the ground drawn above the surface hides the strip.
		float px_here = max(length(dFdx(world_pos)), length(dFdy(world_pos))) / units_per_m;
		float rise_m = max(scene_y - world_pos.y, 0.0) / y_per_m;
		float tol_m = ground_tol.x + ground_tol.y * px_here;
		alpha *= 1.0 - smoothstep(tol_m, tol_m + 0.25, rise_m);
		dir_a = vec2(1.0, 0.0);
		dir_b = vec2(1.0, 0.0);
		speed_a = flow_mps;
		speed_b = flow_mps * 0.7;
		scale_a = ripple_m.x;
		scale_b = ripple_m.y;
		uv_a = vec2(reach.x, reach.y * reach.z);
		uv_b = vec2(reach.x, reach.y * reach.z * 0.8);
	}
	float footprint_m = max(length(dFdx(world_pos)), length(dFdy(world_pos))) / units_per_m;
	float ripples = 1.0 - smoothstep(ripple_fade_m.x, ripple_fade_m.y, footprint_m);
	// The pattern moves along dir at speed m/s (reach: downstream, +x of the strip; lake: with the wind).
	vec3 na = flowing(uv_a, dir_a, speed_a, flow_cycle_s, scale_a);
	vec3 nb = flowing(uv_b, dir_b, speed_b, flow_cycle_s, scale_b);
	NORMAL_MAP = (na + nb) * 0.5;
	NORMAL_MAP_DEPTH = normal_scale * ripples;
	float fresnel = min(pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0), fresnel_max);
	vec3 sky = sky_color.rgb * (0.12 + fresnel) * sky_strength;
	float specular = 0.354;
	sky *= mix(reach_sky_share, 1.0, lake_k);
	specular = mix(reach_specular, specular, lake_k);
	if (bank_reflection) {
		vec3 view_w = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
		float horizontal = max(length(view_w.xz), 1e-4);
		float tan_elev = view_w.y / horizontal;
		// The ripples break the mirror image a little (more with the distance).
		vec2 jitter = (na.xy - 0.5) * 0.24 * ripples;
		float refl = forest_reflection(world_pos.xz, -view_w.xz / horizontal, tan_elev, jitter);
		float k = refl * reflect_strength;
		sky = mix(sky, tree_color.rgb * sky_strength, k);
		specular *= 1.0 - 0.85 * k;
		colour = mix(colour, colour * 0.6, k);
	}
	ALBEDO = colour;
	EMISSION = sky;
	ALPHA = alpha;
	ROUGHNESS = mix(roughness_far, roughness, ripples);
	METALLIC = 0.0;
	SPECULAR = specular;
}
