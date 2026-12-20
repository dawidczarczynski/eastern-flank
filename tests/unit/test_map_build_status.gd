extends TestCase
## The loading screen's status line during the map build (MapBuildStatus).

const CSV_PATH := "res://assets/i18n/strings.csv"
const MAP_VIEW_PATH := "res://src/presentation/map_view.gd"


func _polish_rows() -> Dictionary:
	var rows := {}
	var file := FileAccess.open(CSV_PATH, FileAccess.READ)
	while not file.eof_reached():
		var cells := file.get_csv_line()
		if cells.size() >= 3:
			rows[cells[0]] = cells[2]
	return rows


func test_every_status_has_a_polish_translation() -> void:
	var rows := _polish_rows()
	var keys: Array[String] = [MapBuildStatus.FAR_SHADOW]
	for entry: Array in MapBuildStatus.STAGES:
		keys.append(entry[1])
	for key in keys:
		assert_true(rows.has(key), "strings.csv has %s" % key)
		assert_true(str(rows.get(key, "")) != "", "%s has a Polish text" % key)


func test_map_view_emits_every_stage_once_in_table_order() -> void:
	var source := FileAccess.get_file_as_string(MAP_VIEW_PATH)
	var last := -1
	for entry: Array in MapBuildStatus.STAGES:
		var call := 'build_stage.emit(&"%s")' % entry[0]
		assert_eq(source.count(call), 1, "MapView emits %s once" % entry[0])
		var at := source.find(call)
		assert_true(at > last, "%s comes after the previous stage" % entry[0])
		last = at


func test_progress_rises_through_the_stages_within_the_range() -> void:
	var previous := -1.0
	for entry: Array in MapBuildStatus.STAGES:
		var p := MapBuildStatus.progress_of(entry[0], 0.11, 0.2)
		assert_true(p > previous, "%s moves the bar forward" % entry[0])
		assert_true(p >= 0.11 and p < 0.2, "%s stays within the map share" % entry[0])
		previous = p


func test_unknown_stage_changes_nothing() -> void:
	assert_eq(MapBuildStatus.status_of(&"nope"), "")
	assert_eq(MapBuildStatus.progress_of(&"nope", 0.0, 1.0), -1.0)
