// Baked far sun shadow (TASK-234, ADR 0036 decision 4, ADR 0030 amendment): the sun is fixed for
// a battle, so beyond the real cascades (which now reach only GraphicsQuality
// `shadow_max_distance_true_m`) the relief and the forest are shadowed from a once-baked map of
// light heights (FarSunShadow, assets/shaders/far_shadow_bake.glsl): per texel the height above
// which a point there sees the sun. Two levels: the playable mesh at ~4 m a texel and the whole
// baked area (the ring's tree band) coarser.
//
// The hand-over: Godot fades its directional shadow to lit over [fade_from, fade_to] of view depth
// (DirectionalLight3D.directional_shadow_fade_start x the max distance .. the max distance) with
// smoothstep; far_shadow_weight is that same expression, so a pixel takes (1 - w) of the real
// shadow (Godot's fade) and w of the baked one. Godot's light already holds the faded real shadow
// (lighting = ambient + sun x mix(real, 1, w)); the shaders remove the rest of the sun's direct
// diffuse light, sun x w x (1 - baked), as negative emission (far_shadow_emission), so no custom
// light() is needed and the near picture is untouched (w = 0 there).
//
// The global uniforms are registered at runtime by FarSunShadow.register (src/presentation/
// far_sun_shadow.gd); far_shadow_on = 0 (no bake: LOW, headless, Compatibility, outside the `true`
// preset) leaves every shader as before.
global uniform float far_shadow_on;
global uniform sampler2D far_shadow_near : filter_linear, repeat_disable;
global uniform sampler2D far_shadow_ring : filter_linear, repeat_disable;
// Levels: origin (x, z) and 1 / extent (x, z) in world units.
global uniform vec4 far_shadow_near_rect;
global uniform vec4 far_shadow_ring_rect;
// x, y: the hand-over band (view depth, world units); z: soft height ramp; w: height bias.
global uniform vec4 far_shadow_band;
// How much higher the canopy shell and the forest impostors read the map (world units): the
// forest's caster above the shell plus the soft ramp, so a forest's crowns are not shaded by their
// own stand (FarSunShadow.canopy_lift); only a taller caster up-sun (a hill) shades them.
global uniform float far_shadow_canopy_rise;
// Toward the sun (world, unit) and the sun's linear colour x energy.
global uniform vec3 far_shadow_sun_dir;
global uniform vec3 far_shadow_sun_light;

// The baked share of a pixel at view depth `view_depth` (0 near: the real cascades; 1 beyond the
// band). The very expression of Godot's directional shadow fade (FarSunShadow.band_weight).
float far_shadow_weight(float view_depth) {
	return smoothstep(far_shadow_band.x, far_shadow_band.y, view_depth);
}

// 1 = the world point sees the sun, 0 = in the baked shadow (relief, forest). Outside both levels:
// lit.
float far_shadow_visibility(vec3 world) {
	vec2 uv = (world.xz - far_shadow_near_rect.xy) * far_shadow_near_rect.zw;
	float light_height;
	if (all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)))) {
		light_height = textureLod(far_shadow_near, uv, 0.0).r;
	} else {
		uv = (world.xz - far_shadow_ring_rect.xy) * far_shadow_ring_rect.zw;
		if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
			return 1.0;
		}
		light_height = textureLod(far_shadow_ring, uv, 0.0).r;
	}
	return smoothstep(0.0, 1.0, (world.y + far_shadow_band.w - light_height) / far_shadow_band.z);
}

// The share of the sun's direct light the baked shadow removes at this pixel (0 near / lit).
float far_shadow_amount(vec3 world, float view_depth) {
	if (far_shadow_on < 0.5) {
		return 0.0;
	}
	float w = far_shadow_weight(view_depth);
	if (w <= 0.0) {
		return 0.0;
	}
	return w * (1.0 - far_shadow_visibility(world));
}

// The emission that takes `amount` of the sun's direct diffuse light off a surface of `albedo`,
// `roughness` and view-space `normal` / `view` (Godot's Burley diffuse with the light's energy x
// PI, as light_compute does; `backlight` as BACKLIGHT adds it). Add it to EMISSION.
vec3 far_shadow_emission(
		float amount, vec3 albedo, vec3 normal, vec3 view, mat4 view_matrix, float roughness, vec3 backlight) {
	if (amount <= 0.0) {
		return vec3(0.0);
	}
	vec3 l = normalize((view_matrix * vec4(far_shadow_sun_dir, 0.0)).xyz);
	vec3 h = normalize(view + l);
	float n_dot_l = dot(normal, l);
	float c_n_dot_l = max(n_dot_l, 0.0);
	float c_n_dot_v = max(dot(normal, view), 1e-4);
	float c_l_dot_h = clamp(dot(l, h), 0.0, 1.0);
	float fd90_minus_1 = 2.0 * c_l_dot_h * c_l_dot_h * roughness - 0.5;
	float m_v = 1.0 - c_n_dot_v;
	float m_l = 1.0 - c_n_dot_l;
	float fd_v = 1.0 + fd90_minus_1 * (m_v * m_v * m_v * m_v * m_v);
	float fd_l = 1.0 + fd90_minus_1 * (m_l * m_l * m_l * m_l * m_l);
	float diffuse = fd_v * fd_l * c_n_dot_l;
	vec3 direct = albedo * diffuse + albedo * backlight * (1.0 - diffuse);
	return -far_shadow_sun_light * direct * amount;
}
