class_name BattleFactsText
extends RefCounted
## The one line over the battle ribbon about what is under the cursor (TASK-346d): a unit the player
## knows or the ground. Takes the place of the unit strip and the terrain strip. Pure.

const JOIN := " · "


static func unit(
	state: GameState, knowledge: BattleKnowledge, names: BattleNames, shown: Unit
) -> String:
	if shown == null or not shown.is_alive() or not knowledge.knows(shown):
		return ""
	var facts := BattleRibbonModel.facts(state, names, shown)
	var own := shown.owner_id == knowledge.viewer
	var parts := PackedStringArray([facts["name"]])
	if not own:
		parts.append(_t("enemy"))
	parts.append(_t("strength %d of %d") % [facts["hp"], facts["hp_max"]])
	parts.append(_t("Attack %d, defense %d") % [facts["attack"], facts["defense"]])
	parts.append("%s %s" % [_t("Range"), facts["range"]])
	if own:
		parts.append("%s %d m" % [_t("Move"), facts["move_m"]])
		parts.append(_t("Done this turn" if UnitStatus.is_done(state, shown) else "can act"))
	return JOIN.join(parts)


## A platoon whose symbol is under the cursor: its name (of an enemy's the type), strength together
## and how many of its units are left.
static func platoon(
	state: GameState, knowledge: BattleKnowledge, names: BattleNames, group: BattleGroups.Group
) -> String:
	var hp := 0
	var living := 0
	for id in group.ids:
		var unit := state.get_unit(id)
		if not knowledge.knows(unit):
			return ""
		hp += maxi(unit.hp, 0)
		living += 1 if unit.is_alive() else 0
	var own := group.owner == knowledge.viewer
	var parts := PackedStringArray()
	if own:
		parts.append(names.platoon_name(group.platoon))
	else:
		parts.append_array([UnitDrawings.short_name(group.type), _t("enemy")])
	parts.append(_t("%d of %d units") % [living, group.ids.size()])
	parts.append(_t("strength %d of %d") % [hp, group.full_hp])
	return JOIN.join(parts)


## `model` = TerrainPanelModel.build.
static func ground(model: Dictionary) -> String:
	var tags: PackedStringArray = model["tags"]
	var parts := PackedStringArray([_t(model["name"]), model["elevation"]])
	if not tags.has("Impassable"):
		parts.append(_t("movement cost %s") % model["move"])
		parts.append("%s %s" % [_t("Defense"), model["defense"]])
	for tag in tags:
		parts.append(_t(tag))
	var rail := TerrainPanelModel.rail_text(model, _t)
	if rail != "":
		parts.append(rail)
	return JOIN.join(parts)


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
