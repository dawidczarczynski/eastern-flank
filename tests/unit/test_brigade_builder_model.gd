# gdlint: disable=max-public-methods
extends TestCase
## BrigadeBuilderModel (TASK-345c): every action of the builder screen, with the shipped rules and
## a temp folder as the store.

const DIR := "user://test_brigade_builder_model"
const NOWHERE := BrigadeBuilderModel.NOWHERE
const FRONT := 0
const ARTILLERY := 1

var model: BrigadeBuilderModel
var previous_locale: String


func before_each() -> void:
	previous_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_empty_dir()
	model = BrigadeBuilderModel.new(&"poland", -1, DIR)


func after_each() -> void:
	_empty_dir()
	TranslationServer.set_locale(previous_locale)


func _empty_dir() -> void:
	var access := DirAccess.open(DIR)
	if access != null:
		for file in access.get_files():
			access.remove(file)


func _ready_brigade(id: StringName) -> ReadyBrigade:
	return ReadyBrigades.shipped().find(id)


func _front(slot: int) -> Vector2i:
	return Vector2i(FRONT, slot)


func test_it_starts_empty_with_the_budget_of_the_rules() -> void:
	assert_eq(model.budget, 350)
	assert_eq(model.points(), 0)
	assert_eq(model.units(), 0)
	assert_eq(model.name, "")
	assert_eq(model.path(), "")
	assert_false(model.can_undo())
	assert_false(model.can_fight(), "an empty brigade can not fight")
	assert_eq(BrigadeBuilderModel.new(&"russia", 250, DIR).budget, 250, "the caller's limit")


func test_add_takes_the_first_free_slot_of_the_row_and_replaces_in_a_given_one() -> void:
	assert_eq(model.add(&"m1a2_sepv3"), {})
	assert_eq(model.add(&"k9_thunder"), {})
	assert_eq(model.id_at(_front(0)), &"m1a2_sepv3")
	assert_eq(model.id_at(Vector2i(ARTILLERY, 0)), &"k9_thunder")
	assert_eq(model.add(&"rosomak", _front(0)), {})
	assert_eq(model.id_at(_front(0)), &"rosomak", "replaced")
	assert_eq(model.points(), 30 + 21)
	assert_eq(model.add(&"homar_k", _front(3)), {}, "wrong row: its own row's first free slot")
	assert_eq(model.id_at(Vector2i(ARTILLERY, 1)), &"homar_k")


func test_a_full_row_and_the_limits_refuse() -> void:
	for i in 6:
		assert_eq(model.add(&"homar_k"), {})
	assert_eq(model.add(&"k9_thunder")["code"], "row_full")
	for i in 6:
		model.add(&"m1a2_sepv3")
	assert_eq(model.points(), 348)
	var why := model.add(&"rosomak")
	assert_eq(why, {"code": "over_budget", "over": 28})
	assert_eq(BrigadeBuilderText.refusal(why, model.rules), "28 points too many")
	assert_false(model.fits(&"rosomak"), "dimmed in the list")


func test_more_than_sixty_units_is_refused() -> void:
	var rich := BrigadeBuilderModel.new(&"poland", 1000, DIR)
	for i in 10:
		assert_eq(rich.add(&"rosomak"), {})
	var why := rich.add(&"rosomak")
	assert_eq(why["code"], "too_many_units")
	assert_eq(BrigadeBuilderText.refusal(why, rich.rules), "More than 60 units")


func test_remove_clear_and_undo() -> void:
	assert_false(model.remove(_front(0)), "nothing there")
	model.add(&"m1a2_sepv3")
	assert_true(model.remove(_front(0)))
	assert_eq(model.points(), 0)
	assert_true(model.undo())
	assert_eq(model.points(), 40)
	assert_true(model.clear())
	assert_eq(model.points(), 0)
	assert_false(model.clear(), "clearing nothing is no step")
	assert_true(model.undo())
	assert_eq(model.points(), 40)
	assert_true(model.undo())
	assert_eq(model.points(), 0)
	assert_false(model.undo())


func test_undo_keeps_at_least_thirty_steps() -> void:
	for i in 40:
		model.add(&"m1a2_sepv3", _front(0))
		model.add(&"rosomak", _front(0))
	var steps := 0
	while model.undo():
		steps += 1
	assert_true(steps >= 30, str(steps))


func test_dragging_from_the_list() -> void:
	var into := model.preview(&"m1a2_sepv3", NOWHERE, _front(4), true)
	assert_eq(into["action"], &"add")
	assert_eq(into["target"], _front(4))
	assert_eq(into["delta"], 40)
	model.drop(&"m1a2_sepv3", NOWHERE, _front(4), true)
	assert_eq(model.id_at(_front(4)), &"m1a2_sepv3")
	var onto := model.drop(&"rosomak", NOWHERE, _front(4), true)
	assert_eq(onto["action"], &"replace")
	assert_eq(onto["replaced"], &"m1a2_sepv3")
	assert_eq(onto["delta"], -10)
	assert_eq(model.id_at(_front(4)), &"rosomak")
	var wrong := model.drop(&"k9_thunder", NOWHERE, _front(2), true)
	assert_eq(wrong["target"], Vector2i(ARTILLERY, 0), "wrong row: own row's first free slot")
	assert_eq(model.id_at(Vector2i(ARTILLERY, 0)), &"k9_thunder")
	var away := model.drop(&"k9_thunder", NOWHERE, NOWHERE, false)
	assert_eq(away["action"], &"none")
	assert_eq(model.units(), 9)


func test_a_drop_over_the_limit_is_refused_and_changes_nothing() -> void:
	model.start_from(_ready_brigade(&"pl_long_reach"))
	var points := model.points()
	var steps: int = model._undo.size()
	var done := model.drop(&"m1a2_sepv3", NOWHERE, _front(11), true)
	assert_eq(done["action"], &"refused")
	assert_eq(done["target"], _front(11))
	assert_eq(done["refusal"]["over"], points + 40 - 350)
	assert_eq(model.points(), points)
	assert_eq(model._undo.size(), steps)


func test_dragging_from_slot_to_slot_swaps_and_moves() -> void:
	model.add(&"m1a2_sepv3")
	model.add(&"rosomak")
	var swap := model.drop(&"m1a2_sepv3", _front(0), _front(1), true)
	assert_eq(swap["action"], &"swap")
	assert_eq(model.id_at(_front(0)), &"rosomak")
	assert_eq(model.id_at(_front(1)), &"m1a2_sepv3")
	var move := model.drop(&"rosomak", _front(0), _front(7), true)
	assert_eq(move["action"], &"move")
	assert_eq(model.id_at(_front(0)), Brigade.EMPTY)
	assert_eq(model.id_at(_front(7)), &"rosomak")
	assert_eq(model.drop(&"rosomak", _front(7), _front(7), true)["action"], &"none")
	var wrong := model.drop(&"rosomak", _front(7), Vector2i(ARTILLERY, 2), true)
	assert_eq(wrong["target"], _front(0), "wrong row: own row's first free slot")
	assert_eq(model.id_at(_front(0)), &"rosomak")
	assert_eq(model.drop(&"rosomak", _front(0), NOWHERE, true)["action"], &"none", "a gap")


func test_dragging_out_of_the_slots_removes() -> void:
	model.add(&"m1a2_sepv3")
	var out := model.drop(&"m1a2_sepv3", _front(0), NOWHERE, false)
	assert_eq(out["action"], &"remove")
	assert_eq(out["delta"], -40)
	assert_eq(model.points(), 0)


func test_start_from_loads_a_ready_brigade_and_can_be_undone() -> void:
	model.add(&"rosomak")
	var ready := _ready_brigade(&"pl_steel_wall")
	model.start_from(ready)
	assert_eq(model.name, "Steel Wall")
	assert_true(model.matches(ready))
	assert_eq(model.points(), ready.brigade().points())
	assert_true(model.undo())
	assert_eq(model.points(), 30)
	assert_eq(model.name, "")


func test_save_asks_for_a_name_only_the_first_time() -> void:
	model.add(&"m1a2_sepv3")
	assert_eq(model.save(), "ask_name")
	assert_eq(model.save_as("   "), "bad_name")
	assert_eq(model.save_as(" Iron "), "saved")
	assert_true(model.path() != "")
	model.add(&"rosomak")
	assert_eq(model.save(), "saved")
	assert_eq(model.saved().size(), 1)
	var template: BrigadeTemplate = model.saved()[0]["template"]
	assert_eq(template.name, "Iron")
	assert_eq(template.brigade.points(), 70)
	model.name = "Bronze"
	assert_eq(model.save(), "saved", "renamed in its own file")
	assert_eq(model.saved().size(), 1)


func test_a_taken_name_asks_before_replacing() -> void:
	model.add(&"m1a2_sepv3")
	model.save_as("Guard")
	var other := BrigadeBuilderModel.new(&"poland", -1, DIR)
	other.add(&"rosomak")
	assert_eq(other.save_as("guard"), "taken")
	assert_eq(other.path(), "", "nothing written yet")
	assert_eq((model.saved()[0]["template"] as BrigadeTemplate).brigade.points(), 40)
	assert_eq(other.replace_taken(), "saved")
	assert_eq(other.saved().size(), 1)
	assert_eq((other.saved()[0]["template"] as BrigadeTemplate).brigade.points(), 30)
	assert_eq(other.path(), other.saved()[0]["path"])


func test_load_delete_and_only_the_shown_side() -> void:
	model.add(&"m1a2_sepv3")
	model.save_as("Guard")
	var russia := BrigadeBuilderModel.new(&"russia", -1, DIR)
	russia.add(&"t72b3")
	russia.save_as("Fist")
	assert_eq(model.saved().size(), 1)
	assert_eq(russia.saved().size(), 1)
	var fresh := BrigadeBuilderModel.new(&"poland", -1, DIR)
	fresh.add(&"rosomak")
	var file: String = fresh.saved()[0]["path"]
	assert_true(fresh.load_saved(file))
	assert_eq(fresh.name, "Guard")
	assert_eq(fresh.points(), 40)
	assert_eq(fresh.path(), file)
	assert_true(fresh.undo())
	assert_eq(fresh.points(), 30, "loading can be undone")
	assert_eq(fresh.path(), "", "and the old brigade has no file")
	assert_true(fresh.load_saved(file))
	assert_true(fresh.delete_saved(file))
	assert_eq(fresh.saved().size(), 0)
	assert_eq(fresh.path(), "", "the number of a deleted file is used again: forgotten")
	assert_eq(fresh.save(), "ask_name")


func test_undo_after_loading_does_not_save_over_the_loaded_file() -> void:
	model.add(&"m1a2_sepv3")
	model.save_as("Guard")
	var fresh := BrigadeBuilderModel.new(&"poland", -1, DIR)
	fresh.add(&"rosomak")
	fresh.load_saved(fresh.saved()[0]["path"])
	fresh.undo()
	assert_eq(fresh.save_as("Mine"), "saved")
	assert_eq(fresh.saved().size(), 2)


func test_a_broken_template_opens_with_problems_and_can_be_fixed() -> void:
	var broken := Brigade.create(&"poland")
	for i in 9:
		broken.rows[FRONT][i] = &"m1a2_sepv3"
	broken.rows[FRONT][9] = &"retired_tank"
	BrigadeStore.save(BrigadeTemplate.create("Old", broken), DIR)
	assert_true(model.load_saved(model.saved()[0]["path"]))
	assert_false(model.can_fight())
	assert_eq(
		BrigadeBuilderText.problem_lines(model, model.brigade),
		["A unit this version does not know", "10 points too many"] as Array[String]
	)
	assert_eq(model.add(&"rosomak", _front(0)), {}, "a cheaper one may come in")
	assert_eq(model.add(&"rosomak", _front(1)), {})
	assert_true(model.remove(_front(9)))
	assert_true(model.can_fight())


func test_a_file_that_can_not_be_read_is_listed() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var file := FileAccess.open(DIR + "/brigade_1.json", FileAccess.WRITE)
	file.store_string("{")
	file.close()
	assert_eq(model.saved().size(), 1)
	assert_eq(model.saved()[0]["template"], null)
	assert_false(model.load_saved(DIR + "/brigade_1.json"))


func test_every_detachment_has_a_drawing_values_and_words() -> void:
	for detachment in BrigadeRules.shipped().detachments:
		var id := detachment.id
		assert_true(BrigadeBuilderText.definition(id) != null, String(id))
		assert_true(UnitDrawings.texture(id) != null, String(id))
		var three_quarter := UnitDrawings.texture(id, UnitDrawings.View.THREE_QUARTER)
		assert_true(three_quarter != null, String(id))
		var key := "BRIGADE_ABOUT_" + String(id).to_upper()
		assert_true(TranslationServer.translate(key) != StringName(key), key)


func test_counted_words_in_english_and_polish() -> void:
	assert_eq(BrigadeBuilderText.points(1), "1 point")
	assert_eq(BrigadeBuilderText.points(20), "20 points")
	TranslationServer.set_locale("pl")
	var expected := {1: "1 punkt", 2: "2 punkty", 5: "5 punktów", 12: "12 punktów", 22: "22 punkty"}
	for count: int in expected:
		assert_eq(BrigadeBuilderText.points(count), expected[count])
	assert_eq(BrigadeBuilderText.units(4), "4 jednostki")


func test_both_sides_may_use_one_name_and_never_replace_each_other() -> void:
	model.add(&"m1a2_sepv3")
	model.save_as("Balanced")
	var russia := BrigadeBuilderModel.new(&"russia", -1, DIR)
	russia.add(&"t72b3")
	assert_eq(russia.save_as("Balanced"), "saved")
	assert_eq(russia.replace_taken(), "saved")
	assert_eq(model.saved().size(), 1)
	assert_eq((model.saved()[0]["template"] as BrigadeTemplate).brigade.points(), 40)


func test_undo_keeps_the_name_a_brigade_was_saved_under() -> void:
	model.start_from(_ready_brigade(&"pl_balanced"))
	model.remove(_front(0))
	model.save_as("Guard")
	model.undo()
	assert_eq(model.name, "Guard")
	assert_eq(model.save(), "saved")
	assert_eq((model.saved()[0]["template"] as BrigadeTemplate).name, "Guard")
	model.undo()
	assert_eq(model.name, "", "back in the brigade before it")
	assert_eq(model.path(), "")


func test_what_leaving_would_lose() -> void:
	assert_false(model.has_unsaved_changes(), "nothing yet")
	model.start_from(_ready_brigade(&"pl_balanced"))
	assert_false(model.has_unsaved_changes(), "a ready-made one is not lost")
	model.remove(_front(0))
	assert_true(model.has_unsaved_changes())
	model.save_as("Guard")
	assert_false(model.has_unsaved_changes())
	model.name = "Bronze"
	assert_true(model.has_unsaved_changes(), "the new name")
	model.name = "Guard"
	model.add(&"m1a2_sepv3")
	assert_true(model.has_unsaved_changes())
	model.undo()
	assert_false(model.has_unsaved_changes(), "as in the file again")
	model.delete_saved(model.path())
	assert_true(model.has_unsaved_changes(), "its file is gone")


func test_only_the_ready_brigades_of_the_budget_are_offered() -> void:
	for budget: int in [250, 350]:
		var builder := BrigadeBuilderModel.new(&"poland", budget, DIR)
		assert_eq(builder.ready_brigades().size(), 4, "%d points" % budget)
		for ready in builder.ready_brigades():
			assert_eq(ready.brigade(builder.rules).validate(builder.rules, budget), "")
