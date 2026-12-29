shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;
// The see-through disc under the unit on the menu's Units page (TASK-346c): one flat colour whatever
// the sun, a little denser and darker where the unit's shadow falls.

uniform vec4 fill : source_color = vec4(0.27, 0.62, 1.0, 0.16);
uniform float shadow_alpha = 0.55;

void fragment() {
	ALBEDO = vec3(1.0);
	ALPHA = fill.a;
}

void light() {
	DIFFUSE_LIGHT = fill.rgb * ATTENUATION;
	ALPHA = mix(shadow_alpha, fill.a, ATTENUATION);
}
