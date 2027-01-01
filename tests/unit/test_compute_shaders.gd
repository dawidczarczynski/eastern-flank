extends TestCase
## ComputeShaders (TASK-313): the stored programs of the compute shaders. Making a shader needs a
## RenderingDevice, which the headless tests have not.

const DIR := "user://test_compute_shaders"
const PATH := "res://assets/shaders/some_cells.glsl"


func before_each() -> void:
	ComputeShaders.cache_dir = DIR


func after_each() -> void:
	for name in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(name))
	DirAccess.remove_absolute(DIR)
	ComputeShaders.cache_dir = ""


func test_a_stored_program_comes_back_under_its_key_only() -> void:
	var program := PackedByteArray([1, 0, 10, 13, 255, 7])
	assert_true(ComputeShaders.stored(PATH, "a").is_empty(), "nothing stored yet")
	ComputeShaders.store(PATH, "a", program)
	assert_eq(ComputeShaders.stored(PATH, "a"), program)
	assert_true(ComputeShaders.stored(PATH, "b").is_empty(), "another driver or code")
	ComputeShaders.store(PATH, "b", program)
	assert_true(ComputeShaders.stored(PATH, "a").is_empty(), "replaced, not piled up")
	assert_eq(DirAccess.get_files_at(DIR).size(), 1)


func test_a_damaged_file_is_not_used() -> void:
	ComputeShaders.store(PATH, "a", PackedByteArray([1, 2, 3, 4]))
	var file := FileAccess.open(ComputeShaders.file_of(PATH), FileAccess.READ_WRITE)
	file.seek_end(-1)
	file.store_8(9)
	file.close()
	assert_true(ComputeShaders.stored(PATH, "a").is_empty())


func test_the_key_follows_the_code_and_the_device() -> void:
	var code := PackedByteArray([1, 2, 3])
	var key := ComputeShaders.key_of(code, "card 1")
	assert_eq(ComputeShaders.key_of(code, "card 1"), key)
	assert_true(ComputeShaders.key_of(code, "card 2") != key)
	assert_true(ComputeShaders.key_of(PackedByteArray([1, 2, 4]), "card 1") != key)
