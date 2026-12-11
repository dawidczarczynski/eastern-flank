extends TestCase
## Tactical layer chunk files: binary chunk_<cx>_<cy>.res first, the importer's text .tres as
## fallback (tools/layer_to_res.sh).

const SAMPLE := "res://tests/fixtures/maps/sample_layer/"
const FOLDER := "user://test_layer_files/"


func test_a_text_chunk_is_found_when_there_is_no_binary_one() -> void:
	assert_eq(TacticalLayer.chunk_path(SAMPLE, Vector2i(1, 0)), SAMPLE + "chunk_1_0.tres")
	assert_eq(TacticalLayer.chunk_path(SAMPLE, Vector2i(9, 9)), "")


func test_a_binary_chunk_wins_and_reads_the_same_planes() -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var text := load(SAMPLE + "chunk_1_0.tres") as TacticalChunk
	DirAccess.copy_absolute(SAMPLE + "chunk_1_0.tres", FOLDER + "chunk_1_0.tres")
	assert_eq(ResourceSaver.save(text, FOLDER + "chunk_1_0.res"), OK)
	var path := TacticalLayer.chunk_path(FOLDER, Vector2i(1, 0))
	var binary := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as TacticalChunk
	for file: String in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER + file)
	DirAccess.remove_absolute(FOLDER)
	assert_eq(path, FOLDER + "chunk_1_0.res")
	assert_eq(binary.decode(), text.decode())
	assert_eq(binary.roads != null, text.roads != null)
	if text.roads != null:
		assert_eq(binary.roads.run_points, text.roads.run_points)


func test_the_shipped_layer_is_binary() -> void:
	var folder := TacticalLayer.MAPS_DIR + "suwalki_tactical/"
	assert_eq(TacticalLayer.chunk_path(folder, Vector2i(5, 5)), folder + "chunk_5_5.res")
