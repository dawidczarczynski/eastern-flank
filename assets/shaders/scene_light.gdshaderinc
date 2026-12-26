// Godot's own Burley diffuse and GGX specular (diffuse_burley, specular_schlick_ggx) with one more
// factor: v_sun, the share of the sun the fragment stage found to reach the point (inside a loggia,
// behind a window reveal: building_scene.gdshaderinc); v_specular is its SPECULAR. Lamps and flashes are not touched by it.
void light() {
	float share = LIGHT_IS_DIRECTIONAL ? v_sun : 1.0;
	float n_dot_l = min(dot(NORMAL, LIGHT), 1.0);
	float lit = max(n_dot_l, 0.0);
	if (lit <= 0.0 || share <= 0.0) {
		DIFFUSE_LIGHT += vec3(0.0);
	} else {
		float n_dot_v = max(dot(NORMAL, VIEW), 1e-4);
		vec3 h = normalize(VIEW + LIGHT);
		float n_dot_h = clamp(dot(NORMAL, h), 0.0, 1.0);
		float l_dot_h = clamp(dot(LIGHT, h), 0.0, 1.0);
		vec3 radiance = LIGHT_COLOR * ATTENUATION * share;
		float fd90_minus_1 = 2.0 * l_dot_h * l_dot_h * ROUGHNESS - 0.5;
		float fd_v = 1.0 + fd90_minus_1 * pow(1.0 - n_dot_v, 5.0);
		float fd_l = 1.0 + fd90_minus_1 * pow(1.0 - lit, 5.0);
		DIFFUSE_LIGHT += radiance * (fd_v * fd_l * lit / PI);
		float alpha = ROUGHNESS * ROUGHNESS;
		float a = n_dot_h * alpha;
		float k = alpha / max(1.0 - n_dot_h * n_dot_h + a * a, 1e-6);
		float d = k * k / PI;
		float g = 0.5 / mix(2.0 * lit * n_dot_v, lit + n_dot_v, alpha);
		float f0 = 0.16 * v_specular * v_specular;
		float f = f0 + (clamp(50.0 * f0, 0.0, 1.0) - f0) * pow(1.0 - l_dot_h, 5.0);
		SPECULAR_LIGHT += radiance * SPECULAR_AMOUNT * min(lit * d * g * f, 20.0);
	}
}
