class_name StaffMapPostureSwitcherModel
extends RefCounted
## Pure model of the posture buttons in the ribbon of the staff map (TASK-158, TASK-346g): which
## one is active, whether they react and what a click means. No nodes.

const SET := &"set"  # SetPostureCommand
const ARM := &"arm"  # arm the posture for the next target click
const DISARM := &"disarm"  # the armed posture was clicked again
const NONE := &"none"


## The posture shown as active: the armed one while a formation without an order has one picked,
## otherwise the formation's own.
static func active_posture(formation_posture: StringName, armed: StringName) -> StringName:
	return armed if armed != &"" else formation_posture


## True when the buttons react: an own formation on its side's turn, no modal, slide or strike mode.
static func enabled(
	own: bool, viewers_turn: bool, modal: bool, sliding: bool, strike_mode: bool
) -> bool:
	return own and viewers_turn and not (modal or sliding or strike_mode)


## What a click on `clicked` means. A formation with an order keeps it (SET; the same posture is
## NONE). Without one the posture is armed for the next target click; the armed one clicked again
## is dropped (DISARM, as the same key does).
static func click_action(
	has_order: bool, formation_posture: StringName, armed: StringName, clicked: StringName
) -> StringName:
	if has_order:
		return NONE if clicked == formation_posture else SET
	if armed == clicked:
		return DISARM
	return ARM
