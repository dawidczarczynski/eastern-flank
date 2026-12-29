class_name StaffMapPolitics
extends RefCounted
## The political tint of the staff map (TASK-114): feeds the terrain shader the country coverage
## raster (StaffMapCountryMask) once and, on every stance or viewer change, the tint of each
## country seen from the viewer (StanceTint.for_viewer). Closed countries are hatched. Only
## reads the state; the P key toggles `set_enabled`.

## HUD v4: how the land colour (Poland's blue) is multiplied for the countries of each side.
const SCALE_RUSSIA := Color(2.23, 0.67, 0.6)
const SCALE_NEUTRAL := Color(1.3, 0.85, 0.72)
## The neighbours of one side differ a little, so the border reads as two countries.
const SCALE_SECOND := 0.83

var _material: ShaderMaterial
var _palette: StaffMapPalette
## Country id per channel of the mask (ImportedMap.countries order), &"" for an unknown code.
var _channel_ids: Array[StringName] = []
var _enabled := true
var _tints := PackedVector4Array([Vector4(), Vector4(), Vector4(), Vector4()])
var _closed := Vector4()


## Null when the terrain is not layered or the map has no countries (nothing to tint).
static func create(
	terrain: StaffMapTerrain, map: ImportedMap, palette: StaffMapPalette
) -> StaffMapPolitics:
	if terrain == null or map == null:
		return null
	var mask := StaffMapCountryMask.build(
		map, terrain.layer_rect, map.layer_image(ImportedMap.LAYER_WATER)
	)
	if mask == null:
		return null
	var politics := StaffMapPolitics.new()
	politics._material = terrain.material
	politics._palette = palette
	for iso in map.countries:
		var definition := CountryDefinition.find_by_iso(iso)
		politics._channel_ids.append(definition.id if definition != null else &"")
	var texture := ImageTexture.create_from_image(mask.image)
	politics._material.set_shader_parameter(&"country_tex", texture)
	return politics


## Tints for `viewer` from `state` (call on stance change and viewer change).
func apply(state: OperationalState, viewer: int) -> void:
	var entries := StanceTint.for_viewer(state, viewer)
	_tints = PackedVector4Array([Vector4(), Vector4(), Vector4(), Vector4()])
	_closed = Vector4()
	for channel in mini(_channel_ids.size(), StaffMapCountryMask.MAX_COUNTRIES):
		var entry: Dictionary = entries.get(_channel_ids[channel], {})
		if entry.is_empty():
			continue
		var colour := StanceTint.colour(_palette, entry)
		if _palette.hud_v4:
			colour = Color(StaffMapFormations.side_colour(_palette, 1), 0.0)  # only the closed hatch
		_tints[channel] = Vector4(colour.r, colour.g, colour.b, colour.a)
		_closed[channel] = 1.0 if entry["closed"] else 0.0
	_material.set_shader_parameter(&"country_tint", _tints)
	_material.set_shader_parameter(&"country_closed", _closed)
	_material.set_shader_parameter(&"politics_on", 1.0 if _enabled else 0.0)
	if _palette.hud_v4:
		_material.set_shader_parameter(&"country_scale", side_scales(state, _channel_ids))


## The land colour factors of the mask's channels: by the side of each country, whoever looks at
## the map (NATO blue, Russia red).
static func side_scales(state: OperationalState, ids: Array[StringName]) -> PackedVector4Array:
	var scales := PackedVector4Array([Vector4(), Vector4(), Vector4(), Vector4()])
	var seen := {}
	for channel in mini(ids.size(), StaffMapCountryMask.MAX_COUNTRIES):
		var country := state.get_country(ids[channel])
		if country == null:
			continue
		var colour := Color.WHITE
		if country.stance == CountryState.NEUTRAL:
			colour = SCALE_NEUTRAL if country.leaning != 0 else Color.WHITE
		elif country.side == 1:
			colour = SCALE_RUSSIA
		if seen.has(country.side):
			colour = Color(colour * SCALE_SECOND, 1.0)
		seen[country.side] = true
		scales[channel] = Vector4(colour.r, colour.g, colour.b, 1.0)
	return scales


func set_enabled(value: bool) -> void:
	_enabled = value
	_material.set_shader_parameter(&"politics_on", 1.0 if value else 0.0)


func enabled() -> bool:
	return _enabled


## The tint of mask channel `channel` as last applied (tests).
func tint(channel: int) -> Color:
	var v := _tints[channel]
	return Color(v.x, v.y, v.z, v.w)


func is_closed(channel: int) -> bool:
	return _closed[channel] > 0.5
