class_name ComputeShaders
extends RefCounted
## The compute shaders of the map layers, translated for the graphics card once (TASK-313).
## `RenderingDevice.shader_create_from_spirv` translates a shader anew on every call, on the thread
## the loading waits for: 0.1-1.2 s each on the RX 580 (D3D12), ~4 s per battle for all of them. So
## the translated program is kept in `cache_dir` (one file per shader, named after it) and made from
## there in under a millisecond. Its key holds the shader's code, the card with its driver and the
## engine version: after a change of any of them the shader is translated again. Any thread.
## Usage: var shader := ComputeShaders.make(rd, file.get_spirv(), SHADER_PATH)

## Folder of the translated shaders; "" switches the store off (the tests).
static var cache_dir := "user://cache/shaders"


## The shader of `spirv` on `device` (an invalid RID when the device refuses it); `path` names it.
static func make(device: RenderingDevice, spirv: RDShaderSPIRV, path: String) -> RID:
	if cache_dir == "":
		return device.shader_create_from_spirv(spirv)
	var key := key_of(spirv.bytecode_compute, device_id(device))
	var program := stored(path, key)
	if not program.is_empty():
		var ready := device.shader_create_from_bytecode(program)
		if ready.is_valid():
			return ready
	program = device.shader_compile_binary_from_spirv(spirv)
	if program.is_empty():
		return device.shader_create_from_spirv(spirv)
	var shader := device.shader_create_from_bytecode(program)
	if shader.is_valid():
		store(path, key, program)
	return shader


## What a translated program belongs to besides its code.
static func device_id(device: RenderingDevice) -> String:
	return str(
		[
			Engine.get_version_info()["string"],
			RenderingServer.get_current_rendering_driver_name(),
			device.get_device_vendor_name(),
			device.get_device_name(),
			device.get_device_pipeline_cache_uuid(),
		]
	)


static func key_of(code: PackedByteArray, device: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(device.to_utf8_buffer())
	if not code.is_empty():
		context.update(code)
	return context.finish().hex_encode()


static func file_of(path: String) -> String:
	return cache_dir.path_join(path.get_file().get_basename() + ".bin")


## The program stored for the shader `path` under `key`; empty when there is none or the file is
## damaged.
static func stored(path: String, key: String) -> PackedByteArray:
	var file := FileAccess.open(file_of(path), FileAccess.READ)
	if file == null or file.get_line() != key:
		return PackedByteArray()
	var digest := file.get_line()
	var program := file.get_buffer(file.get_length() - file.get_position())
	return program if key_of(program, key) == digest else PackedByteArray()


## Keeps `program` for the shader `path`, in place of what was there. Written beside it first: a
## game that ends meanwhile leaves no half file.
static func store(path: String, key: String, program: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(cache_dir)
	var target := file_of(path)
	# One name per thread: two devices may ask for the same shader at once.
	var draft := "%s.%d.tmp" % [target, OS.get_thread_caller_id()]
	var file := FileAccess.open(draft, FileAccess.WRITE)
	if file == null:
		return
	file.store_line(key)
	file.store_line(key_of(program, key))
	file.store_buffer(program)
	file.close()
	DirAccess.rename_absolute(draft, target)
