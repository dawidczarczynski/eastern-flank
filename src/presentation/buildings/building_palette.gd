class_name BuildingPalette
extends Resource
## Flat colours of the buildings until the facades of TASK-196 (TASK-195a): walls from a hashed
## plaster palette, roofs from the tagged colour, else from the tagged roof material (tiles, sheet,
## flat), else hashed (tiles or sheet for a pitched roof, bitumen grey for a flat one).
## data/visuals/building_palette.tres. Colours are sRGB; `linear` gives what the vertex colours
## carry.

const PATH := "res://data/visuals/building_palette.tres"
## Hash salts (BuildingMass.hash01).
const SALT_WALL := 30
const SALT_ROOF := 31
const SALT_ROOF_KIND := 32

static var _shipped: BuildingPalette
static var _lock := Mutex.new()

## Plastered and brick walls.
@export var walls := PackedColorArray()
## Clay / concrete roof tiles.
@export var roof_tiles := PackedColorArray()
## Metal and fibre-cement sheet roofs.
@export var roof_sheets := PackedColorArray()
## Flat roofs (bitumen, gravel, concrete).
@export var roof_flat := PackedColorArray()
## Share of untagged pitched roofs that are tiles (the rest sheet).
@export var tile_share := 0.6
## Chimneys and the ridge cap (BuildingMass details).
@export var details := Color(0.45, 0.3, 0.25)
## The ground plate of a large footprint (TASK-195a ground fit).
@export var plate := Color(0.5, 0.49, 0.46)


## The shipped palette (loaded once; safe to call from the planning threads).
static func shipped() -> BuildingPalette:
	_lock.lock()
	if _shipped == null:
		_shipped = load(PATH) as BuildingPalette
	_lock.unlock()
	return _shipped


## The wall colour of building `id`.
func wall(id: int) -> Color:
	return _pick(walls, id, SALT_WALL)


## The roof colour of building `id`: `tagged` (0xRRGGBB, 0 = untagged) first, else by its roof
## material tag (`material`, a name of BuildingTags.roof_materials, "" untagged) and whether the
## roof is flat.
func roof(id: int, tagged: int, material: String, flat: bool) -> Color:
	if tagged > 0:
		return Color.hex((tagged << 8) | 0xFF)
	var kind := material.get_slice("|", 0)
	if kind in ["roof_tiles", "slate", "asphalt_shingle", "wood"]:
		return _pick(roof_tiles, id, SALT_ROOF)
	if kind in ["metal", "asbestos", "zinc", "copper", "plastic"]:
		return _pick(roof_sheets, id, SALT_ROOF)
	if flat or kind in ["concrete", "tar_paper", "gravel", "grass", "glass", "stone"]:
		return _pick(roof_flat, id, SALT_ROOF)
	if BuildingMass.hash01(id, SALT_ROOF_KIND) < tile_share:
		return _pick(roof_tiles, id, SALT_ROOF)
	return _pick(roof_sheets, id, SALT_ROOF)


static func _pick(colours: PackedColorArray, id: int, salt: int) -> Color:
	if colours.is_empty():
		return Color(0.6, 0.6, 0.6)
	var k := mini(floori(BuildingMass.hash01(id, salt) * colours.size()), colours.size() - 1)
	return colours[k]


## The vertex colour of sRGB `c`.
static func linear(c: Color) -> Color:
	return c.srgb_to_linear()
