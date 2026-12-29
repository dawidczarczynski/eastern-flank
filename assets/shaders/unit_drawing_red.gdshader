shader_type canvas_item;
// A blue unit drawing in the red of Russia (UnitDrawings): CSS hue-rotate(152deg) saturate(1.25)
// of the HUD v4 mock-up.

const float ANGLE = 2.6529005;
const float SATURATION = 1.25;
const vec3 LUMA = vec3(0.213, 0.715, 0.072);

void fragment() {
	vec3 c = COLOR.rgb;
	float s = sin(ANGLE);
	float k = cos(ANGLE);
	vec3 grey = vec3(dot(c, LUMA));
	vec3 side = vec3(
		dot(c, vec3(-0.213, -0.715, 0.928)),
		dot(c, vec3(0.143, 0.140, -0.283)),
		dot(c, vec3(-0.787, 0.715, 0.072))
	);
	vec3 turned = clamp(grey + (c - grey) * k + side * s, 0.0, 1.0);
	COLOR.rgb = clamp(mix(vec3(dot(turned, LUMA)), turned, SATURATION), 0.0, 1.0);
}
