// The damage field (TASK-238, ADR 0036 decision 7; DamageField, src/presentation/damage_field.gd):
// one RGBA8 texture over the map, stamped on the GPU per event (damage_stamp.glsl), never per
// frame. R scorch, G crater depth (x damage_depth_max world units), B vegetation destroyed /
// burnt, A run over by vehicles (battle look: damage_on = 2). Terrain, the near heights and every
// vegetation layer read it here.
//
// The spatial shaders read the global uniforms below (registered by DamageField.register_off
// before any world material; damage_on = 0 – no field, headless, Compatibility – draws no damage).
// A compute pass (SCATTER_COMPUTE) declares the same names itself: damage_map as a sampler binding,
// the others as members of its storage block. Needs forest_hash.gdshaderinc first (the item hash).
// The GDScript twins: DamageField.sample, DamageStamp.item_threshold / item_state
// (tests/unit/test_damage_field.gd checks the constants).
#ifndef DAMAGE_FIELD_INC
#define DAMAGE_FIELD_INC

#ifndef SCATTER_COMPUTE
global uniform float damage_on;
global uniform sampler2D damage_map : filter_nearest, repeat_disable;
// x, z of the first texel's corner, texels per world unit, world units per texel.
global uniform vec4 damage_rect;
global uniform float damage_depth_max;
#endif

const float DAMAGE_BURN_LO = 0.06;
const float DAMAGE_BURN_HI = 0.45;
const float DAMAGE_REMOVE_LO = 0.5;
const float DAMAGE_REMOVE_HI = 0.98;
const uint DAMAGE_ITEM_SEED = 23801u;
const uint DAMAGE_ITEM_SALT = 23101u; // 0x5A3D
const float DAMAGE_BURNT_VALUE = 0.12;
// Height of grass and crops a vehicle ran over.
const float DAMAGE_LANE_HEIGHT = 0.22;
const int DAMAGE_INTACT = 0;
const int DAMAGE_BURNT = 1;
const int DAMAGE_REMOVED = 2;

vec4 damage_texel(ivec2 t, ivec2 size) {
	if (t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y) {
		return vec4(0.0);
	}
	return texelFetch(damage_map, t, 0);
}

// DamageField.sample: the field at p (world x, z), bilinear between texel centres; 0 off the field
// or without one.
vec4 damage_sample(vec2 p) {
	if (damage_on < 0.5) {
		return vec4(0.0);
	}
	vec2 f = (p - damage_rect.xy) * damage_rect.z - 0.5;
	ivec2 i = ivec2(floor(f));
	vec2 t = f - vec2(i);
	ivec2 size = textureSize(damage_map, 0);
	vec4 a = damage_texel(i, size);
	vec4 b = damage_texel(i + ivec2(1, 0), size);
	vec4 c = damage_texel(i + ivec2(0, 1), size);
	vec4 d = damage_texel(i + ivec2(1, 1), size);
	return mix(mix(a, b, t.x), mix(c, d, t.x), t.y);
}

// The crater depth (world units) of a sample.
float damage_depth(vec4 s) {
	return s.g * damage_depth_max;
}

// What grass and crops keep of their height where vehicles drove (battle look, TASK-317f), 1
// elsewhere.
float damage_lane_height(vec4 s) {
	return damage_on > 1.5 ? mix(1.0, DAMAGE_LANE_HEIGHT, s.a) : 1.0;
}

// DamageStamp.item_threshold: an item's own hash from its cell of its layer's grid.
float damage_item_threshold(ivec2 cell) {
	return forest_unit(forest_tile_seed(DAMAGE_ITEM_SEED, cell, DAMAGE_ITEM_SALT), 0);
}

// DamageStamp.item_state: DAMAGE_INTACT, DAMAGE_BURNT or DAMAGE_REMOVED for vegetation damage b.
int damage_item_state(float b, float h) {
	if (b >= mix(DAMAGE_REMOVE_LO, DAMAGE_REMOVE_HI, h)) {
		return DAMAGE_REMOVED;
	}
	if (b >= mix(DAMAGE_BURN_LO, DAMAGE_BURN_HI, h)) {
		return DAMAGE_BURNT;
	}
	return DAMAGE_INTACT;
}

// The state of the item of `cell` standing at p.
int damage_item_at(vec2 p, ivec2 cell) {
	if (damage_on < 0.5) {
		return DAMAGE_INTACT;
	}
	return damage_item_state(damage_sample(p).b, damage_item_threshold(cell));
}
#endif
