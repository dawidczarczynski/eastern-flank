class_name TownFenceStyle
extends Resource
## One way a fence or wall of the towns is built (TASK-274f), a row of TownFenceRules.styles: its
## size, what is painted on it and whether light passes through. All lengths in metres.

## What town_fence.gdshaderinc paints: plaster, bricks, stacked concrete slabs, wooden pickets,
## wire mesh, metal bars, leaves.
enum Pattern { PLASTER, BRICK, SLABS, PICKETS, WIRE, BARS, LEAVES }

@export var name := ""
@export var pattern := Pattern.PLASTER
@export var height_m := 0.0
## Where the panel begins above the ground (over the low wall of another style); 0 = it reaches
## into the ground.
@export var bottom_m := 0.0
@export var thickness_m := 0.0
## The wished length of a panel, post to post; a line is divided evenly.
@export var panel_m := 0.0
## Side and height of the posts (0 = none).
@export var post_m := Vector2.ZERO
@export var cap_m := 0.0
## Boards, wires or bars of a pattern one sees through: from one to the next, and their width.
@export var bar_m := Vector2.ZERO
@export var colour := Color.WHITE
@export var second_colour := Color.WHITE
@export var post_colour := Color.WHITE
## Drawn blended, without shadow and only to fence_range_m; the others are solid walls.
@export var see_through := false
## Left out on LOW.
@export var small := false
## Index of a style drawn on the same line as well (metal panels on a low wall); -1: none.
@export var also := -1


func problem() -> String:
	if height_m <= bottom_m or thickness_m <= 0.0 or panel_m <= 0.0:
		return "%s: a size is not set" % name
	if see_through and (bar_m.y <= 0.0 or bar_m.x <= bar_m.y):
		return "%s: its bars are not set" % name
	return ""
