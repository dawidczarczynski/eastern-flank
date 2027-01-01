class_name MenuBrigadesPage
extends MenuPage
## Main menu, Brigades (TASK-345c): whose brigade to build. The side choice of the Campaign page
## (MenuSideCard); MainMenu opens the builder.

signal build_requested(faction: StringName)

const CARDS_LEFT := 300.0

var cards: Array[MenuSideCard] = []
var build := HudButton.new("", HudButton.Kind.MAIN)
var _factions: Array[StringName] = []
var _chosen := 0
var _heading: HudLabel


func _init() -> void:
	super(8.0, CARDS_LEFT)
	var indent := MarginContainer.new()
	indent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	indent.add_theme_constant_override(&"margin_left", roundi(MenuSideCard.PAD.x))
	column.add_child(indent)
	_heading = _title(indent)
	var rules := BrigadeRules.shipped()
	for detachment in rules.detachments:
		if not detachment.faction in _factions:
			_factions.append(detachment.faction)
	var group := ButtonGroup.new()
	for i in _factions.size():
		var side := SideDefinition.find_for_faction(_factions[i])
		var nato := side == null or side.id == SideDefinition.IDS[0]
		var card := MenuSideCard.new(nato, ["MENU_SIDE_FORCES"] as Array[String])
		card.button_group = group
		card.pressed.connect(choose.bind(i))
		column.add_child(card)
		cards.append(card)
	_add_ribbon()
	build.large = true
	build.pressed.connect(func() -> void: build_requested.emit(chosen_faction()))
	ribbon.add_to_end(build)
	choose(0)


func chosen_faction() -> StringName:
	return _factions[_chosen]


func choose(index: int) -> void:
	_chosen = index
	cards[index].set_pressed_no_signal(true)
	_show_drawings()


## The chosen side's units stand on the ribbon; they are only to look at.
func _show_drawings() -> void:
	ribbon.clear_slots()
	for detachment in BrigadeRules.shipped().detachments_of(chosen_faction()):
		var words := UnitDrawings.short_name(detachment.id)
		var slot := HudRibbonSlot.for_unit(words, detachment.id, cards[_chosen].nato)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.focus_mode = Control.FOCUS_NONE
		ribbon.add_slot(slot)


func first_focus() -> Control:
	return cards[_chosen]


func refresh_texts() -> void:
	_show_drawings()
	_heading.text = tr("MENU_BRIGADE_WHOSE")
	var rules := BrigadeRules.shipped()
	for i in cards.size():
		var card := cards[i]
		var faction := _factions[i]
		var names: Array[String] = []
		for detachment in rules.detachments_of(faction):
			names.append(UnitDrawings.short_name(detachment.id))
		card.refresh_texts()
		card.title.text = tr(FactionRegistry.get_faction(faction).display_name)
		card.task.text = tr("MENU_BRIGADE_TASK %d") % rules.budget
		card.values[0].text = ", ".join(names)
	build.text = tr("MENU_BRIGADE_BUILD")
