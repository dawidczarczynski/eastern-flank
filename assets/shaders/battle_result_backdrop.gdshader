shader_type canvas_item;
// The map behind the result screen of a battle (TASK-346f): blurred, darker and paler. Samples a
// mipmap of the screen copy, so it costs a few taps whatever the blur.

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float lod = 2.0;
uniform float brightness = 0.36;
uniform float saturation = 0.7;

void fragment() {
	vec2 pixel = SCREEN_PIXEL_SIZE * 4.0;
	vec3 sum = textureLod(screen, SCREEN_UV, lod).rgb * 2.0;
	sum += textureLod(screen, SCREEN_UV + pixel * vec2(1.0, 0.4), lod).rgb;
	sum += textureLod(screen, SCREEN_UV + pixel * vec2(-1.0, -0.4), lod).rgb;
	sum += textureLod(screen, SCREEN_UV + pixel * vec2(-0.4, 1.0), lod).rgb;
	sum += textureLod(screen, SCREEN_UV + pixel * vec2(0.4, -1.0), lod).rgb;
	vec3 color = sum / 6.0;
	float grey = dot(color, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(mix(vec3(grey), color, saturation) * brightness, 1.0);
}
