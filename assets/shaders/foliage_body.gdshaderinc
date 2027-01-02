// Body of the tree shaders (TASK-060): foliage.gdshader (LOD0: bark + alpha-scissor leaf cards).
// One material per species on the one surface of a TreeMeshes mesh (bark and
// leaves merged, TASK-108 performance). Vertex colour b = 1 marks leaves, 0 the bark; r is the
// baked ambient occlusion, g the per-card flutter phase. The card texture is a neutral grey: the
// hue is the species leaf colour shifted by the per-instance variation (INSTANCE_CUSTOM: r hue
// shift, g value factor, b saturation factor, a wind phase).

#include "res://assets/shaders/wind.gdshaderinc"
#include "res://assets/shaders/scene_leaf.gdshaderinc"
#ifndef IMPOSTOR_BAKE
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/tree_cutaway.gdshaderinc"
#endif
// The including shader names its shadow caster layer (TASK-241, shadow_caster.gdshaderinc).
#ifdef SHADOW_CASTER_LAYER
#include "res://assets/shaders/shadow_caster.gdshaderinc"
#endif

uniform sampler2D leaf_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 leaf_color : source_color = vec3(0.3, 0.42, 0.2);
uniform vec3 bark_color : source_color = vec3(0.29, 0.23, 0.16);
// Bark detail (assets/textures/bark, CC0 ambientCG Bark012): a tileable luminance map (mipmapped,
// TreeField.bark_texture) and its mean; the albedo is bark_color times the map over its mean.
uniform sampler2D bark_texture : filter_linear_mipmap, repeat_enable;
uniform float bark_texture_mean = 0.5;
// How many times the map tiles around the trunk (whole numbers: u closes the circle) and along it.
uniform vec2 bark_tiling = vec2(1.0, 0.6);
// Contrast of the map (1 = as painted): the trunks are thin, so the pattern is exaggerated.
uniform float bark_contrast = 2.6;
// Birch bark: light with dark horizontal marks.
uniform bool birch_bark = false;
// Model-space reference height (TreeMeshes.TREE_HEIGHT): the sway grows with y / tree_height.
uniform float tree_height = 0.3;
uniform float backlight_strength = 0.35;
// Share of the global wind (wind.gdshaderinc) the trees take: the sway of the trunk and the crown
// and the flutter of the leaf cards. The grass keeps the full wind.
uniform float tree_wind_scale = 0.4;
// Wind only moves trees near the camera: full strength up to wind_distance - wind_fade, none from
// wind_distance on (the sway is a fraction of a tile, invisible from afar).
uniform float wind_distance = 24.0;
uniform float wind_fade = 8.0;
// LOD switch per tree (TreeField): the tree is drawn from a distance inside lod_in (begin, end:
// distance of its base from the camera) up to one inside lod_out. Where exactly inside the band is
// the tree's own random value (INSTANCE_CUSTOM.a), the same in every LOD, so neighbouring LODs
// hand over tree by tree across the band and exactly one of them draws each tree. Done here, in
// the vertex shader, and not with VISIBILITY_RANGE_FADE_SELF: Godot draws a fading instance
// alpha-blended, without the depth prepass, which shaded every layer of every tree in the band
// (~5 ms on the target GPU); a dithered discard keeps the prepass but costs the early depth test.
uniform vec2 lod_in = vec2(-2.0, -1.0);
uniform vec2 lod_out = vec2(1.0e8, 1.0e9);
// Real-scale forest (TASK-135, ForestField): the full-tree budget's reach – no tree is drawn by
// this LOD from that camera distance on (the impostors take the same cap as their lod_in).
uniform float lod_cap = 1.0e9;
#ifdef IMPOSTOR_BAKE
// The bake pass: false the unlit albedo, true the encoded view-space normal.
uniform bool bake_normal = false;
#endif

// Dead leaves under a crown (TASK-317c, SceneTreeMeshes.LITTER_MARK: leaf 0.75; no other mesh has it).
const float LITTER_LEAF = 0.9;
uniform vec3 litter_color : source_color = vec3(0.29, 0.21, 0.125);
// World height of the litter over the foot of the tree: the trunk's sink and a little more.
uniform float litter_lift = 0.0;

varying vec3 tint;
// One varying, as each costs the vertex shader: x baked AO, y the leaf mark, z how much of this plant
// is dissolved in front of a unit (tree_cutaway.gdshaderinc), w the height over its foot (world units).
varying vec4 plant;
#ifndef IMPOSTOR_BAKE
// Trees leave a stump; shrubs do not.
#if !defined(PLACED_VEGETATION) && !defined(COMPACTED_KIND_COLOR)
#define TREE_STUMPS
#endif
#endif

vec3 rgb_to_hsv(vec3 c) {
	vec4 k = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, k.wz), vec4(c.gb, k.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv_to_rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

void vertex() {
	float leaf = COLOR.b;
	plant = vec4(COLOR.r, leaf, 0.0, 0.0);
	bool litter = leaf > 0.5 && leaf < LITTER_LEAF;
#ifdef PLACED_VEGETATION
	// GPU-placed plants (TASK-217a, shrub_mesh.gdshader; TASK-221, forest_tree.gdshader): the
	// including shader derives the plant of this instance's cell (placed_instance) – its variation
	// (as INSTANCE_CUSTOM), base colour, world origin and the model-to-world basis (and its normal
	// basis); `tag` is the vertex colour's alpha (a mesh made of several models says which one a
	// vertex belongs to). The MultiMesh holds identity instances, so the vertices are placed here.
	vec4 custom;
	vec3 base_color;
	vec3 origin;
	mat3 placed;
	mat3 placed_normal;
	bool placed_alive = placed_instance(
		INSTANCE_ID, MAIN_CAM_INV_VIEW_MATRIX, COLOR.a, custom, base_color, origin, placed, placed_normal
	);
	if (placed_alive) {
#ifdef PLACED_LEAF_COLOR
		// The species' own colour (the material's), shifted by the tree's variation.
		base_color = leaf_color;
#endif
		vec3 hsv = rgb_to_hsv(base_color);
		hsv.x = fract(hsv.x - custom.r);
		hsv.y = clamp(hsv.y * custom.b, 0.0, 1.0);
		hsv.z *= custom.g;
		tint = hsv_to_rgb(hsv);
		float camera_distance = distance(origin, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
		float h = clamp(VERTEX.y / tree_height, 0.0, 1.2);
		vec3 world = origin + placed * VERTEX;
		float wind_mask = clamp((wind_distance - camera_distance) / wind_fade, 0.0, 1.0);
		if (wind_mask > 0.0) {
			vec3 offset = wind_offset(origin, h, custom.a * 6.2831853);
			offset += wind_flutter(origin, COLOR.g + custom.a) * leaf;
			world += offset * (wind_mask * tree_wind_scale);
		}
		NORMAL = normalize(placed_normal * NORMAL);
		VERTEX = world - NODE_POSITION_WORLD;
#ifndef IMPOSTOR_BAKE
		plant.z = tree_cutaway(origin, tree_height * length(placed[1]), MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
		if (plant.z >= 1.0) {
			VERTEX = vec3(0.0);
		}
#endif
	} else {
		// A cell without a plant (or drawn by another LOD or surface) collapses to a point (no
		// pixels), without the colour and wind work.
		tint = vec3(0.0);
		VERTEX = vec3(0.0);
	}
#else
	bool collapsed = false;
#ifdef COMPACTED_TREES
	// An unused slot of a compacted list (ForestFullTrees) has a zero basis: collapse it to a point
	// before any colour or wind work.
	collapsed = dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz) < 1.0e-12;
#endif
#ifdef SHADOW_CASTER_LAYER
	// A shadow cascade this tree's shadow cannot reach, or beyond its layer's reach at its own point
	// of the band (INSTANCE_CUSTOM.a: the LOD phase; TASK-241).
	collapsed = collapsed
		|| shadow_caster_skipped(MODEL_MATRIX[3].xyz, INSTANCE_CUSTOM.a, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
#endif
	if (collapsed) {
		tint = vec3(0.0);
		VERTEX = vec3(0.0);
	} else {
#ifdef COMPACTED_KIND_COLOR
	// Compacted shrubs (shrub_compacted.gdshader): the kind's colour (INSTANCE_CUSTOM.b is the
	// kind), hue shift and value factor as the placed shrubs; no saturation change.
	vec3 hsv = rgb_to_hsv(kind_colors[clamp(int(INSTANCE_CUSTOM.b + 0.5), 0, 5)]);
	hsv.x = fract(hsv.x - INSTANCE_CUSTOM.r);
	hsv.z *= INSTANCE_CUSTOM.g;
#else
	// Hue shift / value / saturation in sRGB-like HSV of the (linear) species colour.
	vec3 hsv = rgb_to_hsv(leaf_color);
	hsv.x = fract(hsv.x - INSTANCE_CUSTOM.r);
	hsv.y = clamp(hsv.y * INSTANCE_CUSTOM.b, 0.0, 1.0);
	hsv.z *= INSTANCE_CUSTOM.g;
#endif
	tint = litter ? litter_color * INSTANCE_CUSTOM.g : hsv_to_rgb(hsv);
	vec3 origin = MODEL_MATRIX[3].xyz;
	if (litter) {
		VERTEX.y += litter_lift / length(MODEL_MATRIX[1].xyz);
	}
	// The viewport's camera also in the shadow passes (CAMERA_POSITION_WORLD is the light there).
	float camera_distance = distance(origin, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	float h = clamp(VERTEX.y / tree_height, 0.0, 1.2);
	float wind_mask = clamp((wind_distance - camera_distance) / wind_fade, 0.0, 1.0);
	if (wind_mask > 0.0 && !litter) {
		vec3 offset = wind_offset(origin, h, INSTANCE_CUSTOM.a * 6.2831853);
		offset += wind_flutter(origin, COLOR.g + INSTANCE_CUSTOM.a) * leaf;
		VERTEX += inverse(mat3(MODEL_MATRIX)) * offset * (wind_mask * tree_wind_scale);
	}
	float lod_from = mix(lod_in.x, lod_in.y, INSTANCE_CUSTOM.a);
	float lod_to = min(mix(lod_out.x, lod_out.y, INSTANCE_CUSTOM.a), lod_cap);
	if (camera_distance < lod_from || camera_distance >= lod_to) {
		// Another LOD draws this tree: collapse it to a point (no pixels).
		VERTEX = vec3(0.0);
	}
#ifdef IMPOSTOR_BAKE
	if (litter) {
		VERTEX = vec3(0.0);
	}
#else
	// The dead leaves on the ground stay.
	if (!litter) {
		plant.z = tree_cutaway(origin, tree_height * length(MODEL_MATRIX[1].xyz), MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
		bool kept = false;
#ifdef TREE_STUMPS
		kept = leaf < 0.5 && PROJECTION_MATRIX[3][3] < 0.5;
		plant.w = VERTEX.y * length(MODEL_MATRIX[1].xyz);
#endif
		if (plant.z >= 1.0 && !kept) {
			VERTEX = vec3(0.0);
		}
	}
#endif
	}
#endif
}

float hash12(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Bark (u around, v along the height): the bark map, tinted by the species colour. Birch: light
// bark with dark horizontal marks (lenticels).
vec3 bark_albedo(vec2 uv) {
	float detail = texture(bark_texture, uv * bark_tiling).r / bark_texture_mean;
	vec3 bark = bark_color * clamp(pow(detail, bark_contrast), 0.15, 2.6);
	if (birch_bark) {
		// Dark lenticels: thin horizontal lens-shaped slashes (never a cell's square outline), their
		// edges broken up by the bark map.
		vec2 cell = vec2(uv.x * 3.0, uv.y * 26.0);
		vec2 local = abs(fract(cell) - 0.5) * 2.0;
		float gate = step(0.62, hash12(floor(cell)));
		float lens = (1.0 - smoothstep(0.25, 0.7, local.y)) * (1.0 - smoothstep(0.35, 0.95, local.x));
		bark = mix(bark, vec3(0.05, 0.045, 0.04), gate * lens * smoothstep(0.1, 0.5, 1.5 - detail));
	}
	return bark;
}

void fragment() {
	// The bent normals hold for both faces of a card (no flip on back faces).
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
#ifndef IMPOSTOR_BAKE
	float hidden = plant.z;
#ifdef TREE_STUMPS
	if (plant.y < 0.5) {
		hidden = plant.w > TREE_CUTAWAY_STUMP * tree_cutaway_shape.y ? plant.z : 0.0;
	}
#endif
	if (tree_cutaway_hides(hidden, FRAGCOORD.xy)) {
		discard;
	}
#endif
	if (plant.y > 0.5) {
		vec4 texel = texture(leaf_texture, UV);
		ALBEDO = tint * texel.rgb * plant.x;
		ALPHA = texel.a;
		ALPHA_SCISSOR_THRESHOLD = 0.5;
		ROUGHNESS = 0.85;
		SPECULAR = scene_leaf_specular;
		BACKLIGHT = tint * backlight_strength * plant.x * step(LITTER_LEAF, plant.y);
	} else {
		ALBEDO = bark_albedo(UV) * plant.x;
		ALPHA = 1.0;
		ALPHA_SCISSOR_THRESHOLD = 0.5;
		ROUGHNESS = 0.95;
#ifdef TREE_STUMPS
		if (plant.z > 0.0 && !FRONT_FACING) {
			// The inside of the open trunk, seen from above, stands for the cut face of the stump.
			ALBEDO = mix(ALBEDO, TREE_CUTAWAY_WOOD, plant.z);
			NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
		}
#endif
	}
#ifdef IMPOSTOR_BAKE
	// The impostor bake (TASK-191, foliage_bake.gdshader, unshaded, linear tone mapping): the
	// render target stores linear_to_srgb(ALBEDO), so the albedo pass writes the albedo as it is
	// and the normal pass writes the view-space normal encoded 0..1, pre-linearised so the 8-bit
	// target holds the encoding itself (the impostor samples it as plain data).
	if (bake_normal) {
		vec3 encoded = clamp(normalize(NORMAL) * 0.5 + 0.5, 0.0, 1.0);
		ALBEDO = mix(
			pow((encoded + 0.055) / 1.055, vec3(2.4)),
			encoded / 12.92,
			lessThan(encoded, vec3(0.04045))
		);
	}
#endif
#ifndef IMPOSTOR_BAKE
	ALBEDO *= cloud_shadow_factor((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz);
#endif
}
