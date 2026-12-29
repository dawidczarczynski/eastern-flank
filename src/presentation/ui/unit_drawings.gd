class_name UnitDrawings
extends RefCounted
## The technical drawings of the units for the HUD v4 look (TASK-346b), made from the unit models by
## tools/unit_drawings.sh. The files are in the blue of NATO; material() turns them red for Russia.

enum View { SIDE, THREE_QUARTER }

const DIR := "res://assets/ui/unit_drawings/"
const UNITS_DIR := "res://data/units/"
## Scale of every side view, so two units next to each other have their true sizes.
const PIXELS_PER_METRE := 100
const RED_SHADER := preload("res://assets/shaders/unit_drawing_red.gdshader")

static var _textures: Dictionary = {}  # path -> Texture2D
static var _red: ShaderMaterial


static func file_name(unit_id: StringName, view: View) -> String:
	return "%s_%s.webp" % [unit_id, "side" if view == View.SIDE else "three_quarter"]


## Every unit of the game (data/units).
static func unit_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for file in ResourceLoader.list_directory(UNITS_DIR):
		if file.ends_with(".tres"):
			ids.append(StringName(file.get_basename()))
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return ids


## The drawing with mipmaps (it is shown at a tenth of its size); null when there is none.
static func texture(unit_id: StringName, view := View.SIDE) -> Texture2D:
	var path := DIR + file_name(unit_id, view)
	if not _textures.has(path):
		if not ResourceLoader.exists(path):
			return null
		var imported := load(path) as Texture2D
		var image := imported.get_image()
		if image == null:  # headless: no picture data, the size is enough
			_textures[path] = imported
		else:
			image.generate_mipmaps()
			_textures[path] = ImageTexture.create_from_image(image)
	return _textures[path]


## The unit's short everyday name for the ribbon ("Abrams"), translated.
static func short_name(unit_id: StringName) -> String:
	return TranslationServer.translate("UNIT_SHORT_" + String(unit_id).to_upper())


## Length and height in metres of what the side view shows; zero when there is none.
static func metres(unit_id: StringName) -> Vector2:
	var side := texture(unit_id)
	return side.get_size() / PIXELS_PER_METRE if side != null else Vector2.ZERO


## True for infantry: a group of soldiers, not a vehicle.
static func is_squad(unit_id: StringName) -> bool:
	var path := UNITS_DIR + unit_id + ".tres"
	if not ResourceLoader.exists(path):
		return false
	return not UnitModels.is_vehicle(load(path) as UnitDefinition)


## The material a drawing of that side is shown with: none for NATO, the red for Russia.
static func material(nato: bool) -> ShaderMaterial:
	if nato:
		return null
	if _red == null:
		_red = ShaderMaterial.new()
		_red.shader = RED_SHADER
	return _red
