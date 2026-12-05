# gdlint: disable=max-public-methods
extends TestCase
## GpuGrassField, the GPU-placed near grass (TASK-217b, ADR 0033): an instant chunk layer without
## worker plans or instance data, the ring from LookPreset.vegetation(), none on LOW, the CPU grass
## planning nothing under `true` (and as before under `balanced`), and the terrain shader's far
## grass tone (on under `true`, off under `balanced`).

const Fixtures := preload("res://tests/fixtures.gd")

static var _view: MapView
static var _target := Vector2.ZERO


func before_all() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	_view = MapView.new()
	_view._ready()
	_view.quality = GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	_view.build(_grid())
	var c := _view.center()
	_target = Vector2(c.x + 0.3, c.z + 0.2)
	var ground := _view.vegetation_ground_height(_target.x, _target.y)
	_view.set_camera_position(Vector3(_target.x, ground + 0.003, _target.y))
	_view.finish_chunks(_target)
	VisualScale.reset()


func after_all() -> void:
	_view.free()
	_view = null
	VisualScale.reset()
	MapScale.reset()


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


static func _grid() -> HexGrid:
	var grid := Fixtures.plains_grid(4)
	for c in grid.coords():
		if Hex.distance(Vector2i.ZERO, c) == 2:
			grid.set_terrain(c, Terrain.Type.FOREST)
	return grid


static func _gap(rect: Rect2, point: Vector2) -> float:
	return point.distance_to(point.clamp(rect.position, rect.end))


func test_grass_chunks_are_instant_and_carry_no_instance_data() -> void:
	var grass := _view.vegetation().grass
	var nodes := grass.nodes()
	assert_true(grass.is_built() and nodes.size() > 0, "%d grass chunks" % nodes.size())
	var shared := nodes[0].multimesh
	assert_false(shared.use_colors or shared.use_custom_data, "no per-instance colour or custom")
	# No lake shore data in this (threadless) build: no lily surface.
	assert_eq(shared.mesh.get_surface_count(), GpuGrassField.MODES - 1, "grass, flower, reed cards")
	for node in nodes:
		assert_true(node.multimesh == shared, "one MultiMesh for every chunk")
		var chunk: Vector2i = node.get_meta(&"chunk")
		var cells := grass.layer().cells(chunk)
		assert_eq(
			node.get_instance_shader_parameter(&"cells"),
			Vector4(cells.position.x, cells.position.y, cells.size.x, cells.size.y)
		)
		assert_true(cells.size.x * cells.size.y <= shared.instance_count)
		assert_eq(node.layers, MapView.GRASS_LAYER_MASK)
	var layer := grass.chunk_layer()
	assert_true(layer.instant and not layer.plan_chunk.is_valid(), "no worker plan")


func test_the_ring_is_the_look_value_and_no_chunk_lies_beyond_it() -> void:
	var values := LookPreset.vegetation()
	var ring_m := float(values["grass_range_m"])
	assert_eq(ring_m, 60.0, "TASK-249: a 60 m ring")
	var grass := _view.vegetation().grass
	assert_eq(grass.ring_m(), ring_m)
	assert_eq(grass.edge.to_m, ring_m)
	var camera := _view.vegetation().camera_position
	var at := Vector2(camera.x, camera.z)
	var build_ring := _view.vegetation().chunks.build_radius(GpuGrassField.LAYER)
	for node in grass.nodes():
		var rect := grass.layer().chunk_rect(node.get_meta(&"chunk"))
		var gap := _gap(rect, at)
		assert_true(gap <= build_ring + GpuGrassField.CHUNK, "chunk %.3f units off" % gap)
	assert_true(_view.vegetation().chunks.layer(GpuGrassField.LAYER) != null)
	for m in grass.materials():
		var reach := float(m.get_shader_parameter(&"grass_reach"))
		assert_true(is_equal_approx(reach, MapScale.to_units(grass.edge.reach_m())), "%f" % reach)
		assert_eq(m.get_shader_parameter(&"grass_ring"), grass.edge.uniform())


func test_100_chunks_build_without_worker_plans_within_the_instant_budget() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var source := _view.vegetation().shrubs
	var field := GpuGrassField.new()
	var features := GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	assert_true(field.setup(source, 7, null, [Color.GREEN, Color.YELLOW], null, features))
	var manager := ChunkManager.new()
	manager.register(field.chunk_layer())
	var worst_ms := 0.0
	var area := source.masks.area
	var k := 0
	while manager.built_total() < 100 and k < 400:
		var t := float(k) / 400.0
		manager.update(area.position + area.size * Vector2(fmod(t * 7.0, 1.0), t))
		var started := Time.get_ticks_usec()
		manager.process()
		worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - started) / 1000.0)
		k += 1
	assert_true(manager.built_total() >= 100, "%d chunks built" % manager.built_total())
	assert_eq(float((manager.stats()[GpuGrassField.LAYER] as Dictionary)["plan_ms"]), 0.0)
	assert_true(worst_ms <= 4.5, "worst process() %.2f ms" % worst_ms)
	field.free()


func test_low_quality_builds_no_grass_layer_but_high_does() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var source := _view.vegetation().shrubs
	var low := GpuGrassField.new()
	var low_features := GraphicsQuality.features(GraphicsQuality.Level.LOW)
	assert_false(bool(low_features["gpu_grass"]))
	assert_false(low.setup(source, 7, null, [Color.GREEN, Color.YELLOW], null, low_features))
	assert_false(low.is_built())
	assert_true(low.chunk_layer() == null and low.nodes().is_empty())
	var high := GpuGrassField.new()
	var high_features := GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	assert_true(bool(high_features["gpu_grass"]))
	assert_true(high.setup(source, 7, null, [Color.GREEN, Color.YELLOW], null, high_features))
	low.free()
	high.free()
	# The far tone is the terrain's, on whatever the quality: set_grass_tone has no quality input.
	var ground := ShaderMaterial.new()
	TerrainGround.set_grass_tone(ground)
	assert_true(ground.get_shader_parameter(&"grass_tone_on"), "tone on under true")


func test_the_cpu_grass_plans_nothing_under_true_and_the_terrain_tone_is_off_under_balanced(
) -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	assert_eq(_view.grass().instance_count(), 0, "no CPU grass instance")
	assert_false(_view.grass().is_active())
	assert_eq(_view.grass().plan_chunk(Vector2i(0, 0)), {}, "no CPU plan")
	VisualScale.reset()
	var ground := ShaderMaterial.new()
	TerrainGround.set_grass_tone(ground)
	assert_false(ground.get_shader_parameter(&"grass_tone_on"), "tone off under balanced")
	var view := Fixtures.map_view(_grid(), GraphicsQuality.features(GraphicsQuality.Level.HIGH))
	assert_true(view.vegetation().chunks.layer(GpuGrassField.LAYER) == null, "no GPU layer")
	assert_false(view.vegetation().grass.is_built())
	assert_true(view.grass().is_active(), "the CPU grass as before")
	view.free()


func test_the_terrain_shader_carries_the_tone_uniforms_off_by_default() -> void:
	var text := FileAccess.get_file_as_string("res://assets/shaders/terrain_material.gdshaderinc")
	assert_true(text.contains("uniform bool grass_tone_on = false;"))
	var material := TerrainGround.material(GraphicsQuality.features(GraphicsQuality.Level.HIGH))
	assert_true(material.get_shader_parameter(&"grass_tone_on") != true, "off until set")


func test_the_materials_carry_the_rules_uniforms() -> void:
	var grass := _view.vegetation().grass
	for m in grass.materials():
		assert_eq(float(m.get_shader_parameter(&"grass_spacing")), grass.rules.spacing)
		assert_eq(float(m.get_shader_parameter(&"spacing")), grass.rules.ground.spacing)
		assert_true(m.get_shader_parameter(&"habitat") != null, "masks bound")
		assert_true(m.get_shader_parameter(&"grass_seed") != null)
		assert_true(grass.rules.spacing > 0.0)


## TASK-224: the far band follows the view and thins in where the core thins out.
func test_the_far_band_is_built_on_a_coarser_grid_and_follows_the_view() -> void:
	var grass := _view.vegetation().grass
	var values := LookPreset.vegetation()
	assert_true(grass.far_layer() != null and grass.far_nodes().size() > 0, "far chunks built")
	assert_false(grass.compacted(), "no compute in a headless test: the far chunk layer draws it")
	assert_true(grass.far_rules().spacing > grass.rules.spacing * 2.0, "a coarser grid")
	for m in grass.far_materials():
		assert_true(bool(m.get_shader_parameter(&"far_band")))
		assert_eq(float(m.get_shader_parameter(&"size_k")), float(values["grass_far_size_k"]))
		# TASK-244: an ordinary tuft (a few cards of the near clump's width), never one wide card.
		assert_true(float(m.get_shader_parameter(&"size_k")) <= 2.0, "no wide stroke")
		assert_eq(float(m.get_shader_parameter(&"core_reach")), grass.ring())
	var low := MapScale.to_units(float(values["grass_far_min_m"]))
	var high := MapScale.to_units(float(values["grass_far_max_m"]))
	assert_eq(grass.far_reach_for(0.0), low, "clamped from below")
	assert_eq(grass.far_reach_for(INF), high, "the horizon: the cap")
	var mid := (low + high) * 0.5
	assert_eq(grass.far_reach_for(mid), mid, "the view distance in between")
	assert_true(low > grass.ring() * 1.5, "the far band reaches well past the core")
	grass.set_view_distance(mid)
	assert_eq(grass.far_reach(), mid)
	for m in grass.far_materials():
		assert_eq(float(m.get_shader_parameter(&"grass_reach")), mid)
	grass.set_view_distance(high * 3.0)
	assert_eq(grass.far_reach(), high)


## TASK-244: the far band's compute pass carries the declaration of its block as generated from the
## data, binds the textures the field gives it, compiles, and its block holds the far materials'
## values (the band's current reach, the grid, the tuft size).
func test_the_far_pass_declares_the_block_the_field_packs() -> void:
	var text := FileAccess.get_file_as_string(GpuGrassField.SHADER_CELLS)
	var block := GpuGrassField.compute_block()
	assert_true(text.contains(block.glsl("GrassRules", 3)), "block text")
	for n in GpuGrassField.COMPUTE_TEXTURES.size():
		var binding := CompactedScatterLayer.TEXTURE_BINDING + n
		var line := (
			"layout(set = 0, binding = %d) uniform sampler2D %s;"
			% [binding, GpuGrassField.COMPUTE_TEXTURES[n]]
		)
		assert_true(text.contains(line), line)
	var file := load(GpuGrassField.SHADER_CELLS) as RDShaderFile
	assert_true(file != null, "imported")
	if file != null:
		assert_eq(file.get_spirv().compile_error_compute, "", "compiles")
	var grass := _view.vegetation().grass
	var values := LookPreset.vegetation()
	grass.set_view_distance(grass.far_reach_for(INF))
	var bytes := grass.compute_values()
	assert_eq(bytes.size(), block.size)
	var pairs := {
		&"grass_reach": grass.far_reach(),
		&"core_reach": grass.ring(),
		&"size_k": float(values["grass_far_size_k"]),
		&"grass_spacing": grass.far_rules().spacing,
	}
	for field: StringName in pairs:
		var got := bytes.decode_float(block.offset(field))
		assert_true(absf(got - float(pairs[field])) < 1e-6 * maxf(1.0, got), "%s %s" % [field, got])
	assert_eq(bytes.decode_u32(block.offset(&"damage_on")), 0, "no damage field here")
	assert_true(bytes.decode_float(block.offset(&"card_width")) > 0.0)


## TASK-244: the compute pass uses the keep share and the kind lists the reference does (the same
## expression text), and the reference keeps nothing inside the core's fade or beyond the reach.
func test_the_far_selection_follows_the_bands_and_the_kinds() -> void:
	var shader := FileAccess.get_file_as_string(GpuGrassField.SHADER_CELLS)
	assert_true(
		shader.contains(
			"fade >= grass_keep_share(d, core_reach, grass_reach, fade_from, far_fade_from, true)"
		),
		"the keep share of the shader"
	)
	var grass := _view.vegetation().grass
	var values := LookPreset.vegetation()
	var far := grass.far_rules()
	var reach := grass.far_reach_for(INF)
	var core := grass.ring()
	var camera := Vector3(
		_target.x, _view.vegetation_ground_height(_target.x, _target.y), _target.y
	)
	var window := CompactedScatterLayer.window_around(_target, reach, far.spacing)
	var drawn := 0
	var by_distance := [0, 0, 0]
	var grass_list := 0
	for j in range(window.position.y, window.end.y):
		for i in range(window.position.x, window.end.x):
			var tuft := grass.far_tuft(Vector2i(i, j), camera, reach)
			if tuft.is_empty():
				continue
			drawn += 1
			var d := (tuft["origin"] as Vector3).distance_to(camera)
			assert_true(d < reach, "within the reach")
			var d_m := d * MapScale.metres_per_unit
			assert_true(d_m > grass.edge.start_m(), "none where the core stands full: %.1f m" % d_m)
			by_distance[0 if d < core else (1 if d < reach * 0.7 else 2)] += 1
			grass_list += 1 if int(tuft["list"]) == 0 else 0
			var custom: Vector4 = tuft["custom"]
			assert_true(custom.z >= 0.0 and custom.z < 8.0, "intact: the plain kind")
			assert_true(float(tuft["width"]) > 0.0 and float(tuft["height"]) > 0.0)
	assert_true(drawn > 100, "%d far tufts" % drawn)
	assert_true(
		by_distance[1] > 0 and by_distance[2] > 0, "tufts out to the end: %s" % [by_distance]
	)
	assert_true(grass_list > drawn / 2, "mostly grass tufts")
	# A band of 0 reach draws nothing; beyond the grid's world nothing stands.
	assert_true(grass.far_tuft(Vector2i.ZERO, camera, 0.0).is_empty())


## A damage field that reports one state for every item (far_tuft's damage input).
class _AllDamaged:
	extends DamageField
	var state := DamageStamp.INTACT

	func item_at(_p: Vector2, _cell: Vector2i) -> int:
		return state


## TASK-244: the far pass's damage: a removed tuft goes, a burnt one is charred and cut down.
func test_far_tufts_follow_the_damage_field() -> void:
	var grass := _view.vegetation().grass
	var reach := grass.far_reach_for(INF)
	var camera := Vector3(
		_target.x, _view.vegetation_ground_height(_target.x, _target.y), _target.y
	)
	var window := CompactedScatterLayer.window_around(_target, reach, grass.far_rules().spacing)
	var damage := _AllDamaged.new(Rect2(0.0, 0.0, 1.0, 1.0))
	var checked := 0
	for j in range(window.position.y, window.end.y):
		for i in range(window.position.x, window.end.x):
			var cell := Vector2i(i, j)
			var intact := grass.far_tuft(cell, camera, reach)
			if intact.is_empty() or int(intact["list"]) != 0:
				continue
			damage.state = DamageStamp.REMOVED
			assert_true(grass.far_tuft(cell, camera, reach, damage).is_empty(), "removed")
			damage.state = DamageStamp.BURNT
			var burnt := grass.far_tuft(cell, camera, reach, damage)
			assert_true((burnt["custom"] as Vector4).z >= 8.0, "charred")
			assert_true(float(burnt["height"]) < float(intact["height"]), "cut down")
			checked += 1
			if checked >= 20:
				return
	assert_true(checked > 0, "some far grass tufts to damage")


## TASK-244: a far tuft is an ordinary crossed tuft (a few cards of the near clump's width, two
## cards), not one wide card seen as a stroke; the reed impostors keep their own coarse grid.
func test_far_tufts_are_ordinary_tufts_and_the_reed_impostors_keep_their_grid() -> void:
	var values := LookPreset.vegetation()
	assert_true(float(values["grass_far_size_k"]) <= 2.0, "no wide card")
	assert_true(float(values["grass_far_cell_m"]) <= 2.5, "tufts, not a coarse comb")
	assert_eq(GpuGrassField.FAR_CARDS, 2, "crossed cards")
	assert_eq(float(values["reed_impostor_cell_m"]), 4.0, "the reed impostors as before")
	assert_eq(float(values["reed_impostor_size_k"]), 4.0)
	for path in [
		"res://assets/shaders/grass_gpu.gdshader", "res://assets/shaders/grass_compacted.gdshader"
	]:
		var source := FileAccess.get_file_as_string(path)
		assert_true(source.contains("grass_card.gdshaderinc"), "%s: the shared card" % path)


## TASK-249: the far band keeps every tuft to its own fade and thins out by roll only at its
## reach; the core drops none (it sinks), the lake reed band keeps the near thinning.
func test_the_keep_share_thins_only_the_far_end_and_the_lake_reeds() -> void:
	var from := 0.6
	var far_from := 0.7
	for d in [0.0, 0.3, 0.6, 0.8, 1.0, 1.5, 3.0, 6.0, 10.0]:
		var near := GrassRules.keep_share(d, 1.0, 10.0, from, far_from, false)
		var far := GrassRules.keep_share(d, 1.0, 10.0, from, far_from, true)
		assert_true(near >= 0.0 and near <= 1.0 and far >= 0.0 and far <= 1.0)
	assert_eq(GrassRules.keep_share(0.0, 1.0, 10.0, from, far_from, false), 1.0, "full near")
	assert_eq(GrassRules.keep_share(1.0, 1.0, 10.0, from, far_from, false), 0.0, "near ends")
	assert_eq(GrassRules.keep_share(0.5, 1.0, 10.0, from, far_from, true), 1.0, "far keeps all")
	assert_eq(GrassRules.keep_share(7.0, 1.0, 10.0, from, far_from, true), 1.0, "far at full")
	assert_eq(GrassRules.keep_share(10.0, 1.0, 10.0, from, far_from, true), 0.0, "far ends")
	var shader := FileAccess.get_file_as_string("res://assets/shaders/grass_rules.gdshaderinc")
	assert_true(
		shader.contains("return 1.0 - smoothstep(fade_from * core, core, d);"), "near expression"
	)
	assert_true(shader.contains("return 1.0 - smoothstep(far_fade_from * reach, reach, d);"), "far")


## TASK-249: the core's ring ends where the far band has grown in: at no distance are both at
## height 0 (the two heights add up to one), and the far band's own end lies beyond the ring.
func test_the_core_ring_end_is_the_far_band_hand_over() -> void:
	var grass := _view.vegetation().grass
	var edge := grass.edge
	var values := LookPreset.vegetation()
	for p: Vector2 in [Vector2(10.0, 20.0), Vector2(-700.0, 450.0), Vector2(1234.0, -55.0)]:
		for i in 1000:
			var d := i * 0.1
			var core := edge.height_factor(d, p)
			var far := edge.far_factor(d, p)
			assert_true(core > 0.0 or far > 0.0, "a grass layer stands at %.1f m" % d)
			assert_true(absf(core + far - 1.0) < 1.0e-9)
	var far_thin_m := float(values["grass_far_min_m"]) * float(values["grass_far_fade_from"])
	assert_true(far_thin_m >= edge.reach_m(), "the far band thins only beyond the ring")
	for path in [GpuGrassField.SHADER_CELLS, "res://assets/shaders/grass_card.gdshaderinc"]:
		var text := FileAccess.get_file_as_string(path)
		assert_true(text.contains("veg_ring_height(shrub_seed,"), "%s: the ring" % path.get_file())


## TASK-249: at the ring's end a core clump is the ground colour, read as the terrain shader reads
## grass ground (GpuGrassField.ground_colour, grass_card.gdshaderinc grass_ground_colour): fixed
## values for a fixed satellite tint.
func test_at_the_ring_end_a_clump_is_the_ground_colour() -> void:
	var grass := Color(0.12, 0.2, 0.05)
	var dry := Color(0.3, 0.27, 0.1)
	var layer := Color(0.2, 0.25, 0.1)
	var colour := GpuGrassField.ground_colour(grass, dry, 0.4, layer, 1.0, 0.25, 60.0)
	var base := grass.lerp(dry, TerrainSplat.DRY_MAX * 0.4)
	base = base.lerp(SatelliteColour.hue(base, layer), 0.25)
	var ramp_m := TerrainGround.grass_tone_ramp_m()
	var ramp := smoothstep(ramp_m.x, ramp_m.y, 60.0)
	var tone := TerrainGround.GRASS_TONE_COLOUR
	var k := TerrainGround.GRASS_TONE_MIX * ramp
	for ch in 3:
		var expected := lerpf(base[ch], base[ch] * tone[ch], k)
		assert_true(absf(colour[ch] - expected) < 1.0e-6, "channel %d" % ch)
	assert_true(absf(colour.r - 0.16985) < 2.0e-4, "r %.5f" % colour.r)
	assert_true(absf(colour.g - 0.22368) < 2.0e-4, "g %.5f" % colour.g)
	assert_true(absf(colour.b - 0.06825) < 2.0e-4, "b %.5f" % colour.b)
	var text := FileAccess.get_file_as_string("res://assets/shaders/grass_card.gdshaderinc")
	assert_true(text.contains("ALBEDO = mix(ALBEDO, ground_blend.rgb, ground_blend.a);"))
	assert_true(text.contains("return mix(base, base * grass_tone_colour, grass_tone_mix * ramp);"))


## TASK-224 / GPU_SCATTER_PATTERNS section 5: ChunkManager rescans after a quarter of the smallest
## build ring, so every GPU vegetation layer must build at least range / (1 - RESCAN_FRACTION).
func test_every_gpu_vegetation_layer_builds_wider_than_it_draws() -> void:
	var vegetation := _view.vegetation()
	var chunks := vegetation.chunks
	var need := 1.0 / (1.0 - ChunkManager.RESCAN_FRACTION)
	var shrub_band := float(LookPreset.vegetation()["band_share"]) + 1.0
	var shrub_ranges := vegetation.shrubs.ranges_m()
	var draws := {
		GpuGrassField.LAYER: vegetation.grass.ring(),
		GpuGrassField.FAR_LAYER: vegetation.grass.far_ring(),
		ShrubField.NEAR_LAYER: MapScale.to_units(shrub_ranges.x) * shrub_band,
		ShrubField.IMPOSTOR_LAYER: MapScale.to_units(shrub_ranges.y) * shrub_band,
	}
	for id: StringName in draws:
		assert_true(chunks.layer(id) != null, "%s registered" % id)
		var draw: float = draws[id]
		assert_true(draw > 0.0)
		assert_true(
			chunks.build_radius(id) >= draw * need,
			"%s builds %.3f for a draw range of %.3f" % [id, chunks.build_radius(id), draw]
		)


## TASK-224: panning never shows a gap. Every chunk that touches a band's draw disc exists after
## each small camera step (the build ring is wider than the draw range, so the lazy rescan is never
## outrun).
func test_panning_leaves_no_gap_inside_the_draw_ranges() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var vegetation := _view.vegetation()
	var grass := vegetation.grass
	var step := MapScale.to_units(1.5)
	var at := _target
	var missing := 0
	for k in 120:
		at += Vector2(step, step * 0.4)
		var ground := _view.vegetation_ground_height(at.x, at.y)
		_view.set_camera_position(Vector3(at.x, ground + 0.003, at.y))
		vegetation.process()
		for band: Array in [[grass.layer(), grass.ring()], [grass.far_layer(), grass.far_reach()]]:
			var layer: GpuVegetationLayer = band[0]
			var reach: float = band[1]
			var size := layer.chunk_size
			var lo := ((at - Vector2.ONE * reach) / size).floor()
			var hi := ((at + Vector2.ONE * reach) / size).floor()
			for x in range(int(lo.x), int(hi.x) + 1):
				for z in range(int(lo.y), int(hi.y) + 1):
					var rect := layer.chunk_rect(Vector2i(x, z))
					if rect.intersects(layer.area) and _gap(rect, at) < reach:
						if layer.node(Vector2i(x, z)) == null:
							missing += 1
	assert_eq(missing, 0, "chunks missing inside the draw range while panning")


## The lake reeds go from the core straight to the reed impostors (the far band draws none): the
## impostors' share rises as the core's falls, so the two add up to a full belt, and they thin out
## again at their own reach.
func test_the_reed_impostors_thin_in_as_the_core_thins_out() -> void:
	var core := 1.0
	var core_from := 0.6
	var reach := 20.0
	var from := 0.75
	var rolls := 1000
	for d in [0.6, 0.7, 0.8, 0.9, 1.0, 2.0, 10.0, 14.9]:
		var drawn := 0
		for k in rolls:
			var fade := (k + 0.5) / rolls
			if GrassRules.impostor_drawn(d, core, core_from, reach, from, fade):
				drawn += 1
		var near := GrassRules.keep_share(d, core, reach, core_from, 0.7, false)
		var total := near + float(drawn) / rolls
		assert_true(absf(total - 1.0) < 0.01, "core + impostors = %.3f at %.1f" % [total, d])
	var far_reach := core
	var far_from := core_from
	for k in 20:
		var fade := (k + 0.5) / 20.0
		assert_false(GrassRules.impostor_drawn(0.5, far_reach, far_from, reach, from, fade), "near")
		assert_false(
			GrassRules.impostor_drawn(reach, far_reach, far_from, reach, from, fade), "end"
		)
	var shader := FileAccess.get_file_as_string("res://assets/shaders/grass_rules.gdshaderinc")
	var text := "float far_keep = 1.0 - smoothstep(far_fade_from * far_reach, far_reach, d);\n"
	text += "\tfloat keep = 1.0 - smoothstep(fade_from * reach, reach, d);\n"
	text += "\treturn fade >= far_keep && fade < keep;"
	assert_true(shader.contains(text), "the shader's twin")
