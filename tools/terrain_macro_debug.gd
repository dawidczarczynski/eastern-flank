extends RefCounted
## Debug switches of the far macro texture (TASK-235, TerrainMacro), applied by tools/screenshot.gd
## (and so tools/perf.sh) once the battle is built:
## TERRAIN_MACRO_BAND_M=<from>,<to> overrides the hand-over band in metres (0,1 shows the baked
## ground everywhere; a huge value binds the macro texture without using it, for same-timing
## compares). TERRAIN_MACRO_REBAKE=1 bakes the first baked chunk again whenever the bake is idle
## (with tools/perf.sh: the frame cost of bakes in play). TERRAIN_MACRO_VERIFY=1 bakes one chunk
## again with a probe texel and reads the slot back from the GPU: prints "Terrain macro verify
## (slot N): albedo probe error …, mip error …" (the bake's coding and mipmaps; needs ~30 frames,
## e.g. --frames=60). TERRAIN_CHEAP_OFF=bed (TASK-242) switches the lake bed path of the drawn
## ground off (before / after runs).

const BAND_ENV := "TERRAIN_MACRO_BAND_M"
const REBAKE_ENV := "TERRAIN_MACRO_REBAKE"
const VERIFY_ENV := "TERRAIN_MACRO_VERIFY"
const CHEAP_OFF_ENV := "TERRAIN_CHEAP_OFF"
## The probe texel's values (bake shader probe_value).
const PROBE := Color(0.25, 0.5, 0.75, 0.6)
## Frames after the probe bake settled before the read-back.
const VERIFY_DELAY := 3

## The running instance (a signal connection holds no reference).
static var _current: RefCounted

var _macro: TerrainMacro
var _rebake := false
var _verify_state := 0
var _delay := 0


## Applies the switches set in the environment to the battle's macro texture (if any).
static func start(battle: Node) -> void:
	if not battle.has_method("debug_terrain_macro"):
		return
	var macro: TerrainMacro = battle.call("debug_terrain_macro")
	if macro == null:
		return
	if OS.get_environment(CHEAP_OFF_ENV).split(",").has("bed"):
		macro.ground_material().set_shader_parameter(&"bed_inset_m", -1.0)
	var band := OS.get_environment(BAND_ENV).split(",")
	if band.size() == 2 and band[0].is_valid_float() and band[1].is_valid_float():
		macro.set_band(Vector2(band[0].to_float(), band[1].to_float()))
	var rebake := OS.get_environment(REBAKE_ENV) != ""
	var verify := OS.get_environment(VERIFY_ENV) != ""
	if not rebake and not verify:
		return
	var debug := new()
	debug._macro = macro
	debug._rebake = rebake
	if verify:
		var material := macro.bake_material()
		material.set_shader_parameter(&"bake_probe", true)
		material.set_shader_parameter(&"probe_value", Vector4(PROBE.r, PROBE.g, PROBE.b, PROBE.a))
		macro.rebake_one()
		debug._verify_state = 1
	_current = debug
	(Engine.get_main_loop() as SceneTree).process_frame.connect(debug._on_frame)


func _on_frame() -> void:
	if _verify_state == 1 and _macro.is_settled():
		_delay += 1
		if _delay >= VERIFY_DELAY:
			_verify_state = 2
			var gpu := _macro.debug_gpu()
			RenderingServer.call_on_render_thread(_verify_slot.bind(gpu))
	if _rebake and _verify_state != 1 and _macro.is_settled():
		_macro.rebake_one()


## Render thread: the probe texel of the slot in both arrays, a texel of its first mip level
## against the mean of its four parents and the slot's centre texel.
static func _verify_slot(gpu: Dictionary) -> void:
	var rd := RenderingServer.get_rendering_device()
	var slot: int = gpu["slot"]
	var size: int = gpu["size"]
	if rd == null or slot < 0:
		print("Terrain macro verify: nothing baked")
		return
	var lines: Array[String] = []
	for entry in [["albedo", gpu["albedo"], true], ["normal", gpu["normal"], false]]:
		var array: RID = entry[1]
		var probe := _read(rd, array, slot, 0, Vector2i.ZERO, Vector2i.ONE)
		var square := _read(rd, array, slot, 0, Vector2i(80, 80), Vector2i(2, 2))
		var mips := _read(rd, array, slot, 1, Vector2i(40, 40), Vector2i.ONE)
		var centre := _read(rd, array, slot, 0, Vector2i.ONE * (size / 2), Vector2i.ONE)
		if probe.is_empty() or square.size() < 4 or mips.is_empty() or centre.is_empty():
			lines.append("%s: no readback" % entry[0])
			continue
		var reference := TerrainMacro.mip_texel(square, bool(entry[2]))
		lines.append(
			(
				"%s probe error %.3f, mip error %.3f, centre %s"
				% [
					entry[0],
					_difference(probe[0], PROBE),
					_difference(mips[0], reference),
					centre[0]
				]
			)
		)
	print("Terrain macro verify (slot %d): %s" % [slot, "; ".join(lines)])


static func _difference(a: Color, b: Color) -> float:
	return maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), maxf(absf(a.b - b.b), absf(a.a - b.a)))


## Render thread: `size` texels at `at` of mip `mip` of layer `slot` of `array`, row-major.
static func _read(
	rd: RenderingDevice, array: RID, slot: int, mip: int, at: Vector2i, size: Vector2i
) -> Array[Color]:
	var colours: Array[Color] = []
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	format.width = size.x
	format.height = size.y
	format.usage_bits = (
		RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	)
	var probe := rd.texture_create(format, RDTextureView.new())
	if not probe.is_valid():
		return colours
	rd.texture_copy(
		array,
		probe,
		Vector3(at.x, at.y, 0),
		Vector3.ZERO,
		Vector3(size.x, size.y, 1),
		mip,
		0,
		slot,
		0
	)
	var data := rd.texture_get_data(probe, 0)
	rd.free_rid(probe)
	for k in mini(data.size() / 4, size.x * size.y):
		colours.append(
			Color(
				data[k * 4] / 255.0,
				data[k * 4 + 1] / 255.0,
				data[k * 4 + 2] / 255.0,
				data[k * 4 + 3] / 255.0
			)
		)
	return colours
