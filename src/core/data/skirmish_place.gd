class_name SkirmishPlace
extends Resource
## One place of a skirmish (TASK-345d): two neighbouring operational hexes of the theatre; the
## battle map is cut around their midpoint (ContactMap). Part of SkirmishSettings.

@export var id: StringName
## Translation key (the English name) of the place.
@export var name_key: String
## Translation key of one line about its ground.
@export var text_key: String
## Operational hex (axial) on the side of the faction that starts west / east.
@export var west_hex: Vector2i
@export var east_hex: Vector2i
