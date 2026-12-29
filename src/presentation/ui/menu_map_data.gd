class_name MenuMapData
extends Resource
## What the main menu knows about its picture of the theatre (data/visuals/menu_map.tres): the
## picture, how its pixels lie on the operation's map, and the names and routes drawn on it. World
## places are those of Hex.to_world(hex, 1.0): x to the east, y to the south.

const PATH := "res://data/visuals/menu_map.tres"

@export var picture: Texture2D
## World place of the picture's upper left corner and its pixels per world unit.
@export var origin := Vector2.ZERO
@export var pixels_per_unit := 1.0
## Towns in order of importance; the first `large_places` are written larger.
@export var place_names := PackedStringArray()
@export var place_points := PackedVector2Array()
@export var large_places := 0
## Countries (translation keys); the last `eastern_countries` are Russia's side.
@export var country_names := PackedStringArray()
@export var country_points := PackedVector2Array()
@export var eastern_countries := 0
## NATO's road and Russia's corridor, as drawn on the Campaign page, with the names at their ends.
@export var nato_route := PackedVector2Array()
@export var nato_route_names := PackedStringArray()
@export var russia_route := PackedVector2Array()
@export var russia_route_names := PackedStringArray()

## The moving map (MenuLivingMap): brigades (names are translation keys), the last
## `eastern_brigades` are Russia's; the routes they take, the last `eastern_lanes` Russia's.
@export var brigade_names := PackedStringArray()
@export var brigade_points := PackedVector2Array()
@export var eastern_brigades := 0
@export var lanes: Array[PackedVector2Array] = []
@export var eastern_lanes := 0
## Rockets: from, to, and the second in which each starts; all repeat after `rocket_period`.
@export var rocket_from := PackedVector2Array()
@export var rocket_to := PackedVector2Array()
@export var rocket_delays := PackedFloat32Array()
@export var rocket_period := 15.0
## The line in the lower right corner: the campaign's name, its first day and hour.
@export var caption := ""
@export var caption_date := ""
@export var caption_hour := ""


static func shipped() -> MenuMapData:
	return load(PATH) as MenuMapData


static func world(hex: Vector2i) -> Vector2:
	var place := Hex.to_world(hex, 1.0)
	return Vector2(place.x, place.z)


## The pixel of the picture where a world place lies.
func pixel(place: Vector2) -> Vector2:
	return (place - origin) * pixels_per_unit
