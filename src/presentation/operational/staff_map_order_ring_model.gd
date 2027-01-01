class_name StaffMapOrderRingModel
extends RefCounted
## Pure model of the order ring of the staff map: a right click on a hex with an own formation
## selected opens the arc of orders (StaffMapOrderArc) at that hex with 1 MARCH, 2 ATTACK, 3 DEFEND
## and 4 CANCEL ORDER (only while the formation has an order) and 5 INFO (always: it shows the facts
## of the formation); the other slots stay empty. A ring opened on the symbol itself (`on_counter`)
## has no posture slots, only CANCEL ORDER and INFO. Whether an order is possible and why not comes
## from the validate() of IssueOrderCommand / CancelOrderCommand – no rules here. Texts are
## translated here (presentation).
##
## build() returns {formation_id, hex, slots, on_counter}: `slots` in the HudOrderArc format (key,
## action, label, icon, enabled, empty, reason). The `action` of a slot is a posture id or
## &"cancel".

const SLOT_CANCEL := 3
const SLOT_INFO := 4  # key 5 (TASK-151): shows the facts of the formation
const CANCEL := &"cancel"
const INFO := &"info"


## The ring on `hex` for `formation` in `state`.
static func build(
	state: OperationalState, formation: Formation, hex: Vector2i, on_counter := false
) -> Dictionary:
	var slots: Array[Dictionary] = []
	for i in OperationalPosture.NAMES.size():
		if on_counter:
			slots.append(_empty_slot(i))
			continue
		var posture := OperationalPosture.NAMES[i]
		var reason := reason_text(IssueOrderCommand.new(formation.id, hex, posture).validate(state))
		slots.append(_slot(i, posture, [_name_key(posture)], _icon(posture), reason))
	if formation.order != null:
		var reason := reason_text(CancelOrderCommand.new(formation.id).validate(state))
		slots.append(
			_slot(SLOT_CANCEL, CANCEL, ["ORDER_RING_CANCEL", "ORDER_RING_ORDER"], CANCEL, reason)
		)
	else:
		slots.append(_empty_slot(SLOT_CANCEL))
	slots.append(_slot(SLOT_INFO, INFO, ["ORDER_RING_INFO"], INFO, ""))
	for i in range(slots.size(), HudOrderArc.SLOT_COUNT):
		slots.append(_empty_slot(i))
	return {
		"formation_id": formation.id,
		"hex": hex,
		"slots": slots,
		"on_counter": on_counter,
	}


## "[2] ATTACK": the caption of posture `id` (translated), as the formation panel shows it.
static func caption(id: StringName) -> String:
	var number := OperationalPosture.NAMES.find(id) + 1
	return "[%d] %s" % [number, TranslationServer.translate(_name_key(id))]


## Player text of a command rejection reason ("" stays "").
static func reason_text(reason: String) -> String:
	if reason == "":
		return ""
	return TranslationServer.translate("ORDER_REJECTED_" + reason.to_upper())


## The posture of the default left click on `hex`: attack on an enemy-held hex, else march.
static func default_posture(
	state: OperationalState, formation: Formation, hex: Vector2i
) -> StringName:
	var holder := state.formation_at(hex)
	if holder != null and holder.owner_id != formation.owner_id:
		return &"advance"
	return &"march"


static func _t(key: String) -> String:
	return TranslationServer.translate(key)


static func _name_key(posture: StringName) -> String:
	return "POSTURE_" + String(posture).to_upper()


static func _icon(posture: StringName) -> StringName:
	return &"attack" if posture == &"advance" else posture


static func _slot(
	index: int, action: StringName, label: Array, icon: StringName, reason: String
) -> Dictionary:
	return {
		"key": index + 1,
		"action": action,
		"label": label,
		"icon": icon,
		"enabled": reason == "",
		"empty": false,
		"reason": reason,
	}


static func _empty_slot(index: int) -> Dictionary:
	return {
		"key": index + 1,
		"action": &"",
		"label": [],
		"icon": &"",
		"enabled": false,
		"empty": true,
		"reason": "",
	}
