class_name MenuCampaignPage
extends MenuPage
## Main menu, Campaign (docs/design/hud_v4/screens.html): which side the player leads. Texts and
## forces come from the OperationDefinition; the map shows what each side wants. The first side is
## chosen when the page opens.

signal start_requested(side_id: StringName)

const CARDS_LEFT := 300.0

var overlay: MenuMapOverlay
var cards: Array[MenuSideCard] = []
var start := HudButton.new("", HudButton.Kind.MAIN)
var _definition: OperationDefinition
var _chosen := 0
var _heading: HudLabel
var _length: HudLabel


func _init(backdrop: MenuBackdrop) -> void:
	super(8.0, CARDS_LEFT)
	on_map = true
	overlay = MenuMapOverlay.new(backdrop)
	overlay.route_side = 0
	add_child(overlay)
	move_child(overlay, 0)
	var indent := MarginContainer.new()
	indent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	indent.add_theme_constant_override(&"margin_left", roundi(MenuSideCard.PAD.x))
	column.add_child(indent)
	_heading = _title(indent)
	_add_ribbon()
	_length = HudLabel.new("", 11, HudColors.SOFT)
	_length.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ribbon.add_to_end(_length)
	start.large = true
	start.pressed.connect(func() -> void: start_requested.emit(chosen_side()))
	ribbon.add_to_end(start)


## Shows the two sides of `definition`.
func present(definition: OperationDefinition) -> void:
	if definition == _definition:
		return
	_definition = definition
	for card in cards:
		column.remove_child(card)
		card.queue_free()
	cards.clear()
	var group := ButtonGroup.new()
	for i in definition.sides.size():
		var card := MenuSideCard.new(i == 0)
		card.button_group = group
		card.pressed.connect(choose.bind(i))
		column.add_child(card)
		cards.append(card)
	choose(0)


func chosen_side() -> StringName:
	return _definition.sides[_chosen].id


func choose(index: int) -> void:
	_chosen = index
	cards[index].set_pressed_no_signal(true)
	overlay.route_side = index
	overlay.refresh()
	show_units(ribbon, unit_counts(_definition, index), index == 0)
	refresh_texts()


func first_focus() -> Control:
	return cards[_chosen] if not cards.is_empty() else null


func refresh_texts() -> void:
	_heading.text = tr("MENU_WHICH_SIDE")
	overlay.queue_redraw()
	if _definition == null:
		return
	for i in cards.size():
		var side := _definition.sides[i]
		var card := cards[i]
		card.refresh_texts()
		card.title.text = tr(side.display_name)
		card.task.text = task_text(_definition, i)
		var lead := FactionRegistry.get_faction(side.lead_faction)
		card.values[0].text = tr(lead.display_name) if lead != null else ""
		card.values[1].text = tr("Battalions: %d") % formation_count(_definition, i)
		card.values[2].text = tr(
			"MENU_SPECIAL_NUCLEAR" if side.may_use_nuclear else "MENU_SPECIAL_ALLIES"
		)
	_length.text = (
		tr("%d turns, %d turns a day") % [_definition.round_limit, OperationalClock.TURNS_PER_DAY]
	)
	start.text = tr("Start as %s") % tr(_definition.sides[_chosen].display_name)


## The side's task in one sentence; its briefing when the operation has no such objective.
static func task_text(definition: OperationDefinition, index: int) -> String:
	if index == 0 and OperationVictory.has_gap_link(definition):
		return TranslationServer.translate("MENU_TASK_ROAD")
	if index == 1 and OperationVictory.has_corridor(definition):
		return (
			TranslationServer.translate("Join Kaliningrad with Belarus and hold it for %d turns.")
			% definition.closed_rounds_to_win
		)
	return TranslationServer.translate(definition.sides[index].briefing)


## Formations `definition` places for player `player`.
static func formation_count(definition: OperationDefinition, player: int) -> int:
	var count := 0
	for placement in definition.formations:
		if placement.player == player:
			count += 1
	return count


## {unit id: companies} of player `player` at the start.
static func unit_counts(definition: OperationDefinition, player: int) -> Dictionary:
	var counts := {}
	for placement in definition.formations:
		if placement.player == player:
			for unit in placement.definition.companies:
				counts[unit.id] = counts.get(unit.id, 0) + 1
	return counts
