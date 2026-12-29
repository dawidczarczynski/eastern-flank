shader_type canvas_item;
// The theatre map behind the main menu, tilted (TASK-346i): for every screen pixel the place on the
// picture that MenuMapCamera.project puts there. Edges of the picture fade into the dark sky.

uniform sampler2D picture : source_color, filter_linear, repeat_disable;
uniform vec2 view = vec2(1440.0, 877.0);
uniform vec2 middle;
uniform float shift;
uniform float zoom;
uniform float eye;
uniform float tilt;
uniform float turn;
uniform vec2 target_px;
uniform vec4 sky_top : source_color = vec4(0.02, 0.059, 0.106, 1.0);
uniform vec4 sky_middle : source_color = vec4(0.043, 0.173, 0.302, 1.0);
uniform vec4 sky_low : source_color = vec4(0.024, 0.102, 0.18, 1.0);

vec2 picture_px(vec2 screen) {
	vec2 q = screen - middle;
	float down = q.y * eye / (zoom * eye * cos(tilt) + q.y * sin(tilt));
	float nearness = eye / (eye - down * sin(tilt));
	vec2 flat_place = vec2((q.x / nearness - shift) / zoom, down);
	float c = cos(turn);
	float s = sin(turn);
	return target_px + vec2(c * flat_place.x + s * flat_place.y, c * flat_place.y - s * flat_place.x);
}

void fragment() {
	vec2 size = vec2(textureSize(picture, 0));
	vec2 screen = UV * view;
	vec2 at = picture_px(screen) / size;
	// Far away one screen pixel covers up to two picture pixels, mostly along the view: four
	// samples across it, or thin roads would flicker while the map moves.
	vec2 down = (picture_px(screen + vec2(0.0, 1.0)) / size) - at;
	vec3 land = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		land += texture(picture, at + down * (float(i) * 0.25 - 0.375)).rgb;
	}
	land *= 0.25;
	vec3 sky = UV.y < 0.22
		? mix(sky_top.rgb, sky_middle.rgb, UV.y / 0.22)
		: mix(sky_middle.rgb, sky_low.rgb, clamp((UV.y - 0.22) / 0.18, 0.0, 1.0));
	float edge = length((at - 0.5) * 2.0);
	COLOR = vec4(mix(sky, land, 1.0 - smoothstep(0.62, 1.0, edge)), 1.0);
}
