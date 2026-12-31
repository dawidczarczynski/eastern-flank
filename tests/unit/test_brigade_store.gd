extends TestCase
## TASK-345b: brigade templates on disk (BrigadeStore) in a temporary folder.

const DIR := "user://test_brigades"


func before_each() -> void:
	_clean()


func after_each() -> void:
	_clean()


static func _clean() -> void:
	var access := DirAccess.open(DIR)
	if access != null:
		for file_name in access.get_files():
			DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR + "/" + file_name))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR))


static func _template(name: String, detachment := &"rosomak") -> BrigadeTemplate:
	var brigade := Brigade.create(&"poland")
	brigade.rows[0][0] = detachment
	return BrigadeTemplate.create(name, brigade)


static func _write(file_name: String, text: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var path := DIR + "/" + file_name
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	return path


static func _names() -> Array:
	return BrigadeStore.list_all(DIR).map(
		func(e: Dictionary) -> String:
			return e["template"].name if e["template"] != null else String(e["error"])
	)


func test_default_folder() -> void:
	assert_eq(BrigadeStore.DIR, "user://brigades")


func test_save_and_list_sorted_by_name() -> void:
	assert_eq(BrigadeStore.list_all(DIR), [] as Array[Dictionary])
	var first := BrigadeStore.save(_template("beta"), DIR)
	assert_eq(first, {"error": "", "path": DIR + "/brigade_1.json"})
	assert_eq(BrigadeStore.save(_template("Gamma"), DIR)["path"], DIR + "/brigade_2.json")
	assert_eq(BrigadeStore.save(_template("alpha"), DIR)["path"], DIR + "/brigade_3.json")
	assert_eq(_names(), ["alpha", "beta", "Gamma"])
	var entry: Dictionary = BrigadeStore.list_all(DIR)[1]
	assert_eq(entry["path"], DIR + "/brigade_1.json")
	assert_eq(entry["error"], "")
	assert_eq(entry["template"].to_dict(), _template("beta").to_dict())


func test_lowest_free_number() -> void:
	for name: String in ["a", "b", "c"]:
		BrigadeStore.save(_template(name), DIR)
	assert_eq(BrigadeStore.delete(DIR + "/brigade_2.json"), OK)
	assert_eq(_names(), ["a", "c"])
	assert_eq(BrigadeStore.save(_template("d"), DIR)["path"], DIR + "/brigade_2.json")
	assert_eq(BrigadeStore.save(_template("e"), DIR)["path"], DIR + "/brigade_4.json")


func test_name_taken() -> void:
	var path: String = BrigadeStore.save(_template("Iron"), DIR)["path"]
	var again := BrigadeStore.save(_template("IRON", &"m1a2_sepv3"), DIR)
	assert_eq(again, {"error": "name_taken", "path": ""})
	assert_eq(_names(), ["Iron"])
	assert_true(BrigadeStore.name_taken(" iron ", DIR))
	assert_false(BrigadeStore.name_taken("iron", DIR, path))
	assert_false(BrigadeStore.name_taken("copper", DIR))
	BrigadeStore.save(_template("Copper"), DIR)
	assert_eq(BrigadeStore.overwrite(path, _template("copper")), "name_taken")
	assert_eq(_names(), ["Copper", "Iron"])


func test_overwrite_keeps_the_file() -> void:
	var path: String = BrigadeStore.save(_template("Iron"), DIR)["path"]
	assert_eq(BrigadeStore.overwrite(path, _template("iron", &"m1a2_sepv3")), "")
	assert_eq(_names(), ["iron"])
	var template: BrigadeTemplate = BrigadeStore.list_all(DIR)[0]["template"]
	assert_eq(template.brigade.rows[0][0], &"m1a2_sepv3")
	assert_eq(BrigadeStore.overwrite(DIR + "/brigade_9.json", _template("x")), "missing")
	assert_eq(_names(), ["iron"])


func test_a_copied_file_can_still_be_saved() -> void:
	var path: String = BrigadeStore.save(_template("Iron"), DIR)["path"]
	var copy := _write("brigade_2.json", FileAccess.get_file_as_string(path))
	assert_eq(_names(), ["Iron", "Iron"])
	assert_eq(BrigadeStore.overwrite(copy, _template("iron", &"m1a2_sepv3")), "")
	assert_eq(BrigadeStore.overwrite(path, _template("Iron", &"m1a2_sepv3")), "")


func test_a_folder_with_a_file_name_is_passed_over() -> void:
	BrigadeStore.save(_template("a"), DIR)
	var folder := ProjectSettings.globalize_path(DIR + "/brigade_2.json")
	DirAccess.make_dir_absolute(folder)
	assert_eq(BrigadeStore.save(_template("b"), DIR)["path"], DIR + "/brigade_3.json")
	DirAccess.remove_absolute(folder)


func test_a_bad_name_is_not_written() -> void:
	assert_eq(BrigadeStore.save(_template("   "), DIR), {"error": "bad_name", "path": ""})
	assert_eq(_names(), [])


func test_writes_through_a_temp_file_and_ignores_a_leftover() -> void:
	_write("brigade_1.json.tmp", "half a fi")
	assert_eq(_names(), [])
	assert_eq(BrigadeStore.save(_template("a"), DIR)["path"], DIR + "/brigade_1.json")
	assert_false(FileAccess.file_exists(DIR + "/brigade_1.json.tmp"), "renamed over")
	assert_eq(_names(), ["a"])
	# A folder where the temp file should be makes the write fail: the old file stays.
	DirAccess.make_dir_absolute(ProjectSettings.globalize_path(DIR + "/brigade_1.json.tmp"))
	assert_eq(BrigadeStore.overwrite(DIR + "/brigade_1.json", _template("b")), "write_failed")
	assert_eq(_names(), ["a"])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR + "/brigade_1.json.tmp"))


func test_corrupt_files_are_listed_and_left_on_disk() -> void:
	BrigadeStore.save(_template("zulu"), DIR)
	var garbage := _write("brigade_2.json", "not json {")
	var future := _write("brigade_3.json", '{"version": 2}')
	var nameless := _template("x").to_dict()
	nameless["name"] = ""
	_write("brigade_4.json", JSON.stringify(nameless))
	assert_eq(_names(), ["zulu", "corrupt", "unsupported_version", "bad_name"])
	assert_eq(FileAccess.get_file_as_string(garbage), "not json {")
	assert_true(FileAccess.file_exists(future))
	# Their numbers are taken.
	assert_eq(BrigadeStore.save(_template("a"), DIR)["path"], DIR + "/brigade_5.json")
	assert_eq(BrigadeStore.delete(garbage), OK)
	assert_false(FileAccess.file_exists(garbage))


func test_a_broken_brigade_is_saved_and_listed_unchanged() -> void:
	var template := _template("odd", &"zeppelin")
	assert_eq(BrigadeStore.save(template, DIR)["error"], "")
	var loaded: BrigadeTemplate = BrigadeStore.list_all(DIR)[0]["template"]
	assert_eq(loaded.to_dict(), template.to_dict())
	assert_false(loaded.playable())
