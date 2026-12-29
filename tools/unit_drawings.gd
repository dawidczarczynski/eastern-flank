extends SceneTree
## Draws the HUD v4 unit drawings from the unit models; run by tools/unit_drawings.sh.
##
## Three passes per view, all at SUPERSAMPLE times the final size: the visible surface's normal and
## depth, the number of surfaces behind each other (the see-through fill), and a 2D pass that turns
## both into lines and fill. The result is halved with a box filter down to its size and cut to the
## drawing. No time, wear or randomness goes in, so the same model gives the same picture.

const SUPERSAMPLE := 4
const PASS_FRAMES := 3
const MARGIN_M := 0.1
const THREE_QUARTER_WIDTH := 880
## Direction and distance of the unit portrait of tools/render_unit.gd.
const PORTRAIT_OFFSET := Vector3(0.82, 0.4, 1.02)
const MAX_LAUNCHER_DEG := 40.0  # a launcher raised higher makes the drawing needlessly tall
const SHEET_COLUMNS := 3
const SHEET_CELL := Vector2i(620, 330)
const SURFACE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
void fragment() {
	vec3 n = normalize(FRONT_FACING ? NORMAL : -NORMAL);
	ALBEDO = vec3(n.xy, -VERTEX.z);
}
"""
const LAYERS_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, blend_add, depth_test_disabled, depth_draw_never, fog_disabled;
void fragment() {
	ALBEDO = vec3(1.0);
	ALPHA = 1.0;
}
"""
const DRAWING_SHADER := """
shader_type canvas_item;
render_mode blend_disabled;
uniform sampler2D surface : filter_nearest, repeat_disable;
uniform sampler2D layers : filter_nearest, repeat_disable;
uniform float metre = 0.1;       // model units
uniform float reach = 2.6;       // half line width in rendered pixels
uniform vec3 fill_color = vec3(0.153, 0.412, 0.714);
uniform vec3 line_color = vec3(0.871, 0.945, 1.0);

// 1 where the surface breaks between two opposite neighbours: outline, step in depth or crease.
float edge(vec2 uv, vec2 step_uv) {
	vec4 here = texture(surface, uv);
	vec4 a = texture(surface, uv - step_uv);
	vec4 b = texture(surface, uv + step_uv);
	if (a.a + b.a + here.a < 0.5) {
		return 0.0;
	}
	if (min(a.a, b.a) < 0.5) {
		return 1.0;
	}
	// Second difference: a slanted plane has none.
	float bend = abs(a.b + b.b - 2.0 * here.b) / metre;
	float crease = length(a.rg - b.rg);
	return max(smoothstep(0.04, 0.10, bend), 0.85 * smoothstep(0.2, 0.5, crease));
}

void fragment() {
	vec2 px = reach * TEXTURE_PIXEL_SIZE;
	float line = max(edge(UV, vec2(px.x, 0.0)), edge(UV, vec2(0.0, px.y)));
	line = max(line, 0.9 * max(edge(UV, px * 0.7), edge(UV, vec2(px.x, -px.y) * 0.7)));
	float count = texture(layers, UV).r;
	float fill = count < 0.5 ? 0.0 : 1.0 - 0.68 * pow(0.965, count);
	float alpha = max(fill, line);
	COLOR = vec4(mix(fill_color, line_color, line) * alpha, alpha);  // premultiplied
}
"""

var _out := ""
var _sheet := ""
var _units: Array[StringName] = []
var _sheet_images: Array[Image] = []


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--sheet="):
			_sheet = arg.trim_prefix("--sheet=")
		else:
			_units.append(StringName(arg))
	if _units.is_empty():
		_units = UnitDrawings.unit_ids()
	for id in _units:
		if not UnitModels.has_model(id):
			printerr("ERROR: unit '%s' has no model" % id)
			quit(2)
			return
	_run()


func _run() -> void:
	await process_frame  # the root enters the tree with the first frame
	var changed := 0
	for id in _units:
		var side := await _draw_view(id, true)
		var portrait := await _draw_view(id, false)
		changed += _store(side, UnitDrawings.file_name(id, UnitDrawings.View.SIDE))
		changed += _store(portrait, UnitDrawings.file_name(id, UnitDrawings.View.THREE_QUARTER))
		_sheet_images.append(side)
		_sheet_images.append(portrait)
	_save_sheet()
	print("Unit drawings: %d units, %d files changed" % [_units.size(), changed])
	quit(0)


## Writes `image` unless the file already holds the same picture; 1 when written.
func _store(image: Image, file: String) -> int:
	var path := _out.path_join(file)
	var bytes := image.save_webp_to_buffer(false)
	if FileAccess.file_exists(path) and FileAccess.get_file_as_bytes(path) == bytes:
		return 0
	var target := FileAccess.open(path, FileAccess.WRITE)
	target.store_buffer(bytes)
	target.close()
	print("Drawing %s %s, %d KB" % [file, image.get_size(), bytes.size() / 1024])
	return 1


func _model(id: StringName) -> Node3D:
	ModelParts.merging = false  # plain meshes: the merged ones are posed by their shader
	var model_root := UnitModels.build(id, 0, FactionRegistry.get_faction(&"poland"))
	ModelParts.merging = true
	var model := model_root.get_node("Model") as Node3D
	model.scale = Vector3.ONE  # 1 unit = 10 m
	if UnitModels.has_launcher(model):
		var raised := minf(UnitModels.launcher_elevation(model), deg_to_rad(MAX_LAUNCHER_DEG))
		UnitModels.pose_launcher(model, 0.0, raised)
		UnitModels.pose_deployables(model, 1.0)
	return model_root


func _draw_view(id: StringName, side: bool) -> Image:
	var metre := UnitModels.model_units_per_metre(id)
	var probe := _model(id)
	root.add_child(probe)
	var box := _bounds(probe)
	probe.free()
	var size := Vector2i(THREE_QUARTER_WIDTH, THREE_QUARTER_WIDTH * 3 / 4) * SUPERSAMPLE
	var per_metre := UnitDrawings.PIXELS_PER_METRE * SUPERSAMPLE
	if side:
		size = Vector2i(
			ceili((box.size.x / metre + 2.0 * MARGIN_M) * per_metre),
			ceili((box.size.y / metre + 2.0 * MARGIN_M) * per_metre)
		)
		size = (size + Vector2i.ONE * (SUPERSAMPLE - 1)) / SUPERSAMPLE * SUPERSAMPLE
	var passes: Array[SubViewport] = []
	for code: String in [SURFACE_SHADER, LAYERS_SHADER]:
		passes.append(_pass(id, code, size, box, side, size.y * metre / per_metre))
	var drawing := _drawing_pass(passes, size, metre)
	for i in PASS_FRAMES:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := drawing.get_texture().get_image()
	for viewport: SubViewport in passes + [drawing]:
		viewport.queue_free()
	image.convert(Image.FORMAT_RGBA8)
	var step := SUPERSAMPLE
	while step > 1:
		image.shrink_x2()
		step /= 2
	_unpremultiply(image)
	return image.get_region(image.get_used_rect())


func _pass(
	id: StringName, code: String, size: Vector2i, box: AABB, side: bool, ortho_height: float
) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = size
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.use_hdr_2d = true  # raw 16 bit values: normals, depth, layer count
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var model := _model(id)
	viewport.add_child(model)
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = code
	for mesh in _meshes(model):
		mesh.material_override = material
		mesh.visibility_range_end = 0.0
	var camera := Camera3D.new()
	viewport.add_child(camera)
	var centre := box.get_center()
	camera.near = 0.05
	camera.far = 40.0
	if side:
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = ortho_height
		camera.position = centre + Vector3(0, 0, 4.0)
	else:
		camera.position = centre + PORTRAIT_OFFSET * box.size.length()
		camera.look_at(centre)
		camera.fov = _fitting_fov(camera.global_transform, box, float(size.x) / size.y)
	camera.current = true
	return viewport


## The vertical field of view in degrees that just shows the whole box from `eye`.
func _fitting_fov(eye: Transform3D, box: AABB, aspect: float) -> float:
	var reach := 0.0
	for i in 8:
		var corner := eye.affine_inverse() * box.get_endpoint(i)
		reach = maxf(reach, maxf(absf(corner.y), absf(corner.x) / aspect) / -corner.z)
	return rad_to_deg(2.0 * atan(reach * 1.02))


func _drawing_pass(passes: Array[SubViewport], size: Vector2i, metre: float) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = size
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var rect := TextureRect.new()
	rect.texture = passes[0].get_texture()
	rect.size = size
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = DRAWING_SHADER
	material.set_shader_parameter(&"surface", passes[0].get_texture())
	material.set_shader_parameter(&"layers", passes[1].get_texture())
	material.set_shader_parameter(&"metre", metre)
	rect.material = material
	viewport.add_child(rect)
	return viewport


func _meshes(node: Node) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for child in node.find_children("*", "MeshInstance3D", true, false):
		if (child as MeshInstance3D).is_visible_in_tree():
			result.append(child)
	return result


func _bounds(node: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh in _meshes(node):
		var part := mesh.global_transform * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


## Straight alpha from the premultiplied picture (averaged pixels keep their colour at the edges).
func _unpremultiply(image: Image) -> void:
	var data := image.get_data()
	for i in range(0, data.size(), 4):
		var alpha := data[i + 3]
		if alpha == 0 or alpha == 255:
			continue
		for c in 3:
			data[i + c] = mini(255, data[i + c] * 255 / alpha)
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, data)


## Contact sheet: every drawing on the HUD's dark blue, the side views also at ribbon size.
func _save_sheet() -> void:
	var rows := ceili(_sheet_images.size() / 2.0 / SHEET_COLUMNS)
	var sheet := Image.create(
		SHEET_CELL.x * SHEET_COLUMNS, SHEET_CELL.y * rows, false, Image.FORMAT_RGBA8
	)
	sheet.fill(Color("#0c3050"))
	for i in _sheet_images.size() / 2:
		var cell := Vector2i(i % SHEET_COLUMNS, i / SHEET_COLUMNS) * SHEET_CELL + Vector2i(10, 10)
		var side := _sheet_images[i * 2]
		_place(sheet, side, cell, 0.33)
		_place(sheet, side, cell + Vector2i(440, 0), HudRibbonSlot.SCALE_SELECTED / 100.0)
		_place(sheet, side, cell + Vector2i(440, 90), HudRibbonSlot.SCALE / 100.0)
		_place(sheet, _sheet_images[i * 2 + 1], cell + Vector2i(0, 180), 0.33)
	sheet.convert(Image.FORMAT_RGB8)
	sheet.save_png(_sheet)
	print("Sheet %s" % _sheet)


func _place(sheet: Image, picture: Image, at: Vector2i, scale: float) -> void:
	var small := picture.duplicate() as Image
	small.generate_mipmaps()
	small.resize(
		maxi(1, roundi(picture.get_width() * scale)),
		maxi(1, roundi(picture.get_height() * scale)),
		Image.INTERPOLATE_TRILINEAR
	)
	small.clear_mipmaps()
	sheet.blend_rect(small, Rect2i(Vector2i.ZERO, small.get_size()), at)
