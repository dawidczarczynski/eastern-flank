class_name Std430Block
extends RefCounted
## A storage-buffer block of a compute pass described once, as data (TASK-236): its fields in
## order (name, GLSL type, array length), from which come the std430 offsets, the packed bytes
## (values by name, e.g. a ShaderMaterial's parameters) and the GLSL declaration. The compute
## shader carries the declaration as text and a test checks it equals glsl(), so the bytes and the
## shader cannot drift apart. The members are globals in the shader (an unnamed block), so an
## include written for a ShaderMaterial (its `uniform`s under `#ifndef SCATTER_COMPUTE`) reads them
## by the same names.
##
## Types: float, int, uint, bool, vec2, vec3, vec4, ivec2, ivec4, uvec4; arrays of them.

const _SCALARS := {"float": 1, "int": 1, "uint": 1, "bool": 1}
const _COMPONENTS := {
	"float": 1,
	"int": 1,
	"uint": 1,
	"bool": 1,
	"vec2": 2,
	"ivec2": 2,
	"vec3": 3,
	"vec4": 4,
	"ivec4": 4,
	"uvec4": 4,
}

## [name, type, count (0: not an array)] per field.
var fields: Array = []
var size := 0
var _offsets: Dictionary = {}
var _strides: Dictionary = {}


## `field_list`: [name: StringName, type: String] or [name, type, count] per field, in order.
func _init(field_list: Array) -> void:
	var at := 0
	var widest := 4
	for f: Array in field_list:
		var name: StringName = f[0]
		var type: String = f[1]
		var count: int = f[2] if f.size() > 2 else 0
		assert(_COMPONENTS.has(type), "Std430Block: unknown type %s" % type)
		var align := alignment(type)
		var stride := align if count > 0 else 4 * int(_COMPONENTS[type])
		if count > 0 and type == "vec3":
			stride = 16
		at = _round_up(at, align)
		_offsets[name] = at
		_strides[name] = stride
		at += stride * count if count > 0 else 4 * int(_COMPONENTS[type])
		widest = maxi(widest, align)
		fields.append([name, type, count])
	size = _round_up(at, widest)


## std430 base alignment of a type (an array's elements align as the type).
static func alignment(type: String) -> int:
	match int(_COMPONENTS[type]):
		1:
			return 4
		2:
			return 8
	return 16


static func _round_up(value: int, align: int) -> int:
	return (value + align - 1) / align * align


func offset(name: StringName) -> int:
	return _offsets[name]


func has(name: StringName) -> bool:
	return _offsets.has(name)


## The declaration of an unnamed std430 storage block: `binding`, the block's type name.
func glsl(block_name: String, binding: int) -> String:
	var lines := PackedStringArray()
	lines.append(
		(
			"layout(set = 0, binding = %d, std430) restrict readonly buffer %s {"
			% [binding, block_name]
		)
	)
	for f: Array in fields:
		var count: int = f[2]
		lines.append("\t%s %s%s;" % [f[1], f[0], ("[%d]" % count) if count > 0 else ""])
	lines.append("};")
	return "\n".join(lines)


## The bytes of the block: `value_of` (Callable(name: StringName) -> Variant) gives a field's value
## (null: zeros). A bool is 0 / 1; arrays come as Packed*Array or Array (missing elements: zeros).
func pack(value_of: Callable) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(size)
	for f: Array in fields:
		var value: Variant = value_of.call(f[0])
		if value == null:
			continue
		var count: int = f[2]
		var at := int(_offsets[f[0]])
		if count == 0:
			_put(b, at, f[1], value)
			continue
		var stride := int(_strides[f[0]])
		var items: Array = Array(value)
		for n in mini(items.size(), count):
			_put(b, at + n * stride, f[1], items[n])
	return b


## The bytes of the block with the values of `material`'s shader parameters; `overrides` (name ->
## value) win over the material.
func pack_material(material: ShaderMaterial, overrides := {}) -> PackedByteArray:
	return pack(
		func(name: StringName) -> Variant:
			if overrides.has(name):
				return overrides[name]
			return material.get_shader_parameter(name)
	)


static func _put(b: PackedByteArray, at: int, type: String, value: Variant) -> void:
	match type:
		"float":
			b.encode_float(at, float(value))
		"int":
			b.encode_s32(at, int(value))
		"uint":
			b.encode_u32(at, int(value) & 0xFFFFFFFF)
		"bool":
			b.encode_u32(at, 1 if bool(value) else 0)
		"vec2":
			var v: Vector2 = value
			b.encode_float(at, v.x)
			b.encode_float(at + 4, v.y)
		"ivec2":
			var v: Vector2i = value
			b.encode_s32(at, v.x)
			b.encode_s32(at + 4, v.y)
		"vec3":
			var v: Vector3 = _vec3(value)
			b.encode_float(at, v.x)
			b.encode_float(at + 4, v.y)
			b.encode_float(at + 8, v.z)
		"vec4":
			var v: Vector4 = _vec4(value)
			b.encode_float(at, v.x)
			b.encode_float(at + 4, v.y)
			b.encode_float(at + 8, v.z)
			b.encode_float(at + 12, v.w)
		"ivec4", "uvec4":
			var v: Vector4i = value
			for k in 4:
				b.encode_u32(at + 4 * k, v[k] & 0xFFFFFFFF)


static func _vec3(value: Variant) -> Vector3:
	if value is Color:
		var c: Color = value
		return Vector3(c.r, c.g, c.b)
	return value


static func _vec4(value: Variant) -> Vector4:
	if value is Color:
		var c: Color = value
		return Vector4(c.r, c.g, c.b, c.a)
	if value is Plane:
		var p: Plane = value
		return Vector4(p.normal.x, p.normal.y, p.normal.z, p.d)
	return value
