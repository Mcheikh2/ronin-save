class_name RSaveCodec
extends RefCounted
## Typed encoding of save data, in a compact binary form and a readable JSON form.
##
## Both forms round-trip every supported value exactly: the type of each value (int stays int,
## StringName stays StringName, a typed Array stays typed), the order of dictionary keys, and every bit of
## every float (NaN payloads, -0.0, subnormals, infinities). One exception comes from GDScript itself: a
## signaling NaN inside a vector, rect, transform, plane, quaternion, basis, AABB or Color is read as a
## 64-bit float, which makes it quiet, so it comes back quiet with the same payload.
## Supported: null, bool, int, float, String,
## StringName, NodePath, Vector2/2i/3/3i/4/4i, Rect2/2i, Transform2D, Plane, Quaternion, AABB, Basis,
## Transform3D, Color, Array (typed or not), Dictionary (typed or not), and the ten Packed arrays.
## Objects, Callables, Signals, RIDs and Projections are refused with the path of the value.
##
## Decoding never runs code: it does not call [code]str_to_var[/code], [code]bytes_to_var[/code] or load
## resources. Every length is checked against the bytes that remain before anything is allocated,
## nesting is limited by [member max_depth], strings must be strict UTF-8, and a decoder that reaches
## the end of a value with bytes left over refuses the input. A failure never prints an engine error;
## it sets [member error] and [member error_detail].
##
## [codeblock]
## var codec := RSaveCodec.new()
## var bytes := codec.to_binary({"hp": 42, "pos": Vector2(1.5, 2.0)})
## var back: Variant = codec.from_binary(bytes)
## if codec.error != RSaveError.Code.OK:
##     push_warning(codec.error_detail)
## [/codeblock]

const BINARY_VERSION := 1
const JSON_VERSION := 1
## Packed arrays with more elements than this are written as base64 in the JSON form.
const JSON_LIST_LIMIT := 256

# Value tags of the binary form. This is a file format: never renumber.
const T_NIL := 0
const T_FALSE := 1
const T_TRUE := 2
const T_INT := 3
const T_FLOAT := 4
const T_STRING := 5
const T_STRING_NAME := 6
const T_NODE_PATH := 7
const T_VECTOR2 := 8
const T_VECTOR2I := 9
const T_RECT2 := 10
const T_RECT2I := 11
const T_VECTOR3 := 12
const T_VECTOR3I := 13
const T_TRANSFORM2D := 14
const T_VECTOR4 := 15
const T_VECTOR4I := 16
const T_PLANE := 17
const T_QUATERNION := 18
const T_AABB := 19
const T_BASIS := 20
const T_TRANSFORM3D := 21
const T_COLOR := 22
const T_ARRAY := 32
const T_TYPED_ARRAY := 33
const T_DICTIONARY := 34
const T_TYPED_DICTIONARY := 35
const T_PACKED_BYTE := 48
const T_PACKED_INT32 := 49
const T_PACKED_INT64 := 50
const T_PACKED_FLOAT32 := 51
const T_PACKED_FLOAT64 := 52
const T_PACKED_STRING := 53
const T_PACKED_VECTOR2 := 54
const T_PACKED_VECTOR3 := 55
const T_PACKED_COLOR := 56
const T_PACKED_VECTOR4 := 57

## Type codes of typed containers: the tag of the type (bool uses T_FALSE), 0 for an untyped side.
const _CODE_OF_TYPE: Dictionary[int, int] = {
	TYPE_BOOL: T_FALSE, TYPE_INT: T_INT, TYPE_FLOAT: T_FLOAT, TYPE_STRING: T_STRING,
	TYPE_STRING_NAME: T_STRING_NAME, TYPE_NODE_PATH: T_NODE_PATH, TYPE_VECTOR2: T_VECTOR2,
	TYPE_VECTOR2I: T_VECTOR2I, TYPE_RECT2: T_RECT2, TYPE_RECT2I: T_RECT2I, TYPE_VECTOR3: T_VECTOR3,
	TYPE_VECTOR3I: T_VECTOR3I, TYPE_TRANSFORM2D: T_TRANSFORM2D, TYPE_VECTOR4: T_VECTOR4,
	TYPE_VECTOR4I: T_VECTOR4I, TYPE_PLANE: T_PLANE, TYPE_QUATERNION: T_QUATERNION, TYPE_AABB: T_AABB,
	TYPE_BASIS: T_BASIS, TYPE_TRANSFORM3D: T_TRANSFORM3D, TYPE_COLOR: T_COLOR, TYPE_ARRAY: T_ARRAY,
	TYPE_DICTIONARY: T_DICTIONARY, TYPE_PACKED_BYTE_ARRAY: T_PACKED_BYTE,
	TYPE_PACKED_INT32_ARRAY: T_PACKED_INT32, TYPE_PACKED_INT64_ARRAY: T_PACKED_INT64,
	TYPE_PACKED_FLOAT32_ARRAY: T_PACKED_FLOAT32, TYPE_PACKED_FLOAT64_ARRAY: T_PACKED_FLOAT64,
	TYPE_PACKED_STRING_ARRAY: T_PACKED_STRING, TYPE_PACKED_VECTOR2_ARRAY: T_PACKED_VECTOR2,
	TYPE_PACKED_VECTOR3_ARRAY: T_PACKED_VECTOR3, TYPE_PACKED_COLOR_ARRAY: T_PACKED_COLOR,
	TYPE_PACKED_VECTOR4_ARRAY: T_PACKED_VECTOR4,
}

## Real-number math types: their component count (each component is a real_t).
const _REAL_PARTS: Dictionary[int, int] = {
	TYPE_VECTOR2: 2, TYPE_RECT2: 4, TYPE_VECTOR3: 3, TYPE_TRANSFORM2D: 6, TYPE_VECTOR4: 4, TYPE_PLANE: 4,
	TYPE_QUATERNION: 4, TYPE_AABB: 6, TYPE_BASIS: 9, TYPE_TRANSFORM3D: 12,
}
## Integer math types: their component count (each component is an int32).
const _INT_PARTS: Dictionary[int, int] = {TYPE_VECTOR2I: 2, TYPE_RECT2I: 4, TYPE_VECTOR3I: 3, TYPE_VECTOR4I: 4}
## Packed vector arrays: components per element.
const _PACKED_VECTOR_PARTS: Dictionary[int, int] = {
	TYPE_PACKED_VECTOR2_ARRAY: 2, TYPE_PACKED_VECTOR3_ARRAY: 3, TYPE_PACKED_VECTOR4_ARRAY: 4,
}
const _REFUSED: Dictionary[int, String] = {
	TYPE_OBJECT: "an Object", TYPE_CALLABLE: "a Callable", TYPE_SIGNAL: "a Signal", TYPE_RID: "an RID",
	TYPE_PROJECTION: "a Projection",
}
const _MAX_SAFE_JSON_INT := 9007199254740992 # 2^53
const _INT32_MIN := -2147483648
const _INT32_MAX := 2147483647

## Bytes per real_t in this build: 4 in official builds, 8 in double-precision builds.
static var REAL_WIDTH: int = 8 if Vector2(0.1, 0.0).x == 0.1 else 4

static var _type_of_code: Dictionary[int, int] = _invert(_CODE_OF_TYPE)
static var _name_of_type: Dictionary[int, String] = _type_names()
static var _type_of_name: Dictionary[String, int] = _invert_names(_name_of_type)
static var _float_text := RegEx.create_from_string("^(\\S+) \\(0x([0-9a-f]+)\\)$")
static var _int_text := RegEx.create_from_string("^-?[0-9]{1,19}$")
static var _base64 := RegEx.create_from_string("^[A-Za-z0-9+/]*={0,2}$")
static var _decimal := RegEx.create_from_string("^(-?[0-9]+(\\.[0-9]+)?)(?:[eE]([+-]?[0-9]{1,4}))?$")
static var _json_number := RegEx.create_from_string("^-?(0|[1-9][0-9]*)(\\.[0-9]+)?([eE][+-]?[0-9]+)?$")
# Control characters that JSON.stringify does not write as JSON: it writes U+000B as "\v", which no JSON
# reader accepts (Godot's own refuses it), and leaves the others raw, which strict JSON readers refuse.
static var _json_raw_control := RegEx.create_from_string("[\\x{01}-\\x{07}\\x{0B}\\x{0E}-\\x{1F}]")
# What JSON.stringify leaves in a document when a string held such a character: the character itself, or
# a "\v" escape (an odd run of backslashes before v).
static var _json_needs_care := RegEx.create_from_string("[\\x{01}-\\x{07}\\x{0E}-\\x{1F}]|(?<!\\\\)(?:\\\\\\\\)*\\\\v")
# A "\u0000" escape (an odd run of backslashes before u0000): Godot's parser turns it into U+FFFD and
# prints an engine error.
static var _json_escaped_nul := RegEx.create_from_string("(?<!\\\\)(?:\\\\\\\\)*\\\\u0000")


## A number in the JSON tree with the exact text to write for it.
class JsonNumber:
	extends RefCounted
	var text: String

	func _init(t: String) -> void:
		text = t

## Deepest nesting of arrays and dictionaries accepted when encoding or decoding. Data that contains
## itself is caught by this limit too. Values above 250 count as 250: GDScript's call stack allows
## 1024 frames and each level of nesting uses up to three.
var max_depth: int = 64
## Most values one encode may write or one decode may produce: each scalar, each Array element, each
## Dictionary key and value, and each string of a PackedStringArray; other packed arrays count as one.
## It bounds the memory a hostile file can make the decoder allocate, and an encode over it fails, so
## that whatever is written can be read back with the same limit.
var max_values: int = 1_000_000
## [enum RSaveError.Code] of the last operation, 0 on success.
var error: int = RSaveError.Code.OK
## Where and why the last operation failed, for developers ("data.player.weapon: an Object (Node)...").
var error_detail: String = ""

var _reason := ""
var _segments := PackedStringArray()
var _b := PackedByteArray()
var _p := 0
var _n := 0
var _width := 4
var _values := 0
var _depth_limit := 64
var _deepest := 0


## How many values the last encode wrote or the last decode read, counted as [member max_values]
## counts them; the same number for both forms and for both directions. After a failure it is the
## count reached when the operation stopped. Use it to see how close a save is to the limit.
func value_count() -> int:
	return _values


## How deep the last encode or decode nested, counted as [member max_depth] counts it: 0 for a lone
## scalar, 1 for the values of a top-level Dictionary or Array, and so on. A decode with
## [member max_depth] at least this number accepts what an encode with this result wrote.
func nesting_depth() -> int:
	return _deepest


# ---------------------------------------------------------------------------------------------- binary

## Encode a value in the binary form. Returns an empty array and sets [member error] on failure.
func to_binary(value: Variant) -> PackedByteArray:
	_begin()
	var buf := StreamPeerBuffer.new()
	buf.put_u8(BINARY_VERSION)
	buf.put_u8(REAL_WIDTH)
	if not _write_value(buf, value, 0):
		_finish_error()
		return PackedByteArray()
	return buf.data_array


## Decode the binary form. Returns null and sets [member error] on any problem; never prints.
func from_binary(bytes: PackedByteArray) -> Variant:
	_begin()
	_b = bytes
	_p = 0
	_n = bytes.size()
	var value: Variant = _from_binary()
	_b = PackedByteArray()
	if error != RSaveError.Code.OK:
		_finish_error()
		return null
	return value


func _from_binary() -> Variant:
	if _n < 2:
		return _decode_fail("the payload is %d bytes long, too short for a value" % _n)
	if _b[0] != BINARY_VERSION:
		return _decode_fail("unknown encoding version %d" % _b[0])
	_width = _b[1]
	if _width != 4 and _width != 8:
		return _decode_fail("unknown real width %d" % _width)
	_p = 2
	var value: Variant = _read_value(0)
	if error != RSaveError.Code.OK:
		return null
	if _p != _n:
		return _decode_fail("%d bytes left after the value" % (_n - _p))
	return value


func _write_value(buf: StreamPeerBuffer, v: Variant, depth: int) -> bool:
	if depth > _depth_limit:
		return _fail(RSaveError.Code.TOO_DEEP, "nested deeper than %d levels, or the data contains itself" % max_depth)
	if depth > _deepest:
		_deepest = depth
	_values += 1
	if _values > max_values:
		return _count_written(0)
	var t := typeof(v)
	match t:
		TYPE_NIL:
			buf.put_u8(T_NIL)
		TYPE_BOOL:
			buf.put_u8(T_TRUE if v else T_FALSE)
		TYPE_INT:
			buf.put_u8(T_INT)
			buf.put_64(v)
		TYPE_FLOAT:
			buf.put_u8(T_FLOAT)
			buf.put_double(v)
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
			buf.put_u8(T_STRING if t == TYPE_STRING else (T_STRING_NAME if t == TYPE_STRING_NAME else T_NODE_PATH))
			return _put_text(buf, String(v))
		TYPE_COLOR:
			buf.put_u8(T_COLOR)
			var c: Color = v
			buf.put_float(c.r)
			buf.put_float(c.g)
			buf.put_float(c.b)
			buf.put_float(c.a)
		TYPE_ARRAY:
			return _put_array(buf, v, depth)
		TYPE_DICTIONARY:
			return _put_dictionary(buf, v, depth)
		TYPE_PACKED_BYTE_ARRAY:
			var a: PackedByteArray = v
			buf.put_u8(T_PACKED_BYTE)
			buf.put_u32(a.size())
			buf.put_data(a)
		TYPE_PACKED_INT32_ARRAY:
			var a: PackedInt32Array = v
			buf.put_u8(T_PACKED_INT32)
			buf.put_u32(a.size())
			buf.put_data(a.to_byte_array())
		TYPE_PACKED_INT64_ARRAY:
			var a: PackedInt64Array = v
			buf.put_u8(T_PACKED_INT64)
			buf.put_u32(a.size())
			buf.put_data(a.to_byte_array())
		TYPE_PACKED_FLOAT32_ARRAY:
			var a: PackedFloat32Array = v
			buf.put_u8(T_PACKED_FLOAT32)
			buf.put_u32(a.size())
			buf.put_data(a.to_byte_array())
		TYPE_PACKED_FLOAT64_ARRAY:
			var a: PackedFloat64Array = v
			buf.put_u8(T_PACKED_FLOAT64)
			buf.put_u32(a.size())
			buf.put_data(a.to_byte_array())
		TYPE_PACKED_STRING_ARRAY:
			var a: PackedStringArray = v
			if not _count_written(a.size()):
				return false
			buf.put_u8(T_PACKED_STRING)
			buf.put_u32(a.size())
			for i in a.size():
				if not _put_text(buf, a[i]):
					_segments.append("[%d]" % i)
					return false
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR4_ARRAY:
			buf.put_u8(_CODE_OF_TYPE[t])
			var flat := packed_vectors_to_floats(v)
			buf.put_u32(flat.size() / _PACKED_VECTOR_PARTS[t])
			if REAL_WIDTH == 4:
				buf.put_data(PackedFloat32Array(Array(flat)).to_byte_array())
			else:
				buf.put_data(flat.to_byte_array())
		TYPE_PACKED_COLOR_ARRAY:
			var a: PackedColorArray = v
			buf.put_u8(T_PACKED_COLOR)
			buf.put_u32(a.size())
			buf.put_data(PackedFloat32Array(Array(packed_colors_to_floats(a))).to_byte_array())
		_:
			if _REAL_PARTS.has(t):
				buf.put_u8(_CODE_OF_TYPE[t])
				for x in real_parts(v):
					if REAL_WIDTH == 4:
						buf.put_float(x)
					else:
						buf.put_double(x)
			elif _INT_PARTS.has(t):
				buf.put_u8(_CODE_OF_TYPE[t])
				for x in int_parts(v):
					buf.put_32(x)
			else:
				return _fail(RSaveError.Code.UNSUPPORTED_TYPE, _refusal(v))
	return true


func _put_array(buf: StreamPeerBuffer, a: Array, depth: int) -> bool:
	if a.is_typed():
		var et := a.get_typed_builtin()
		if not _CODE_OF_TYPE.has(et):
			return _fail(RSaveError.Code.UNSUPPORTED_TYPE, "a typed Array of %s cannot be saved" % _type_label(et))
		buf.put_u8(T_TYPED_ARRAY)
		buf.put_u8(_CODE_OF_TYPE[et])
	else:
		buf.put_u8(T_ARRAY)
	buf.put_u32(a.size())
	for i in a.size():
		if not _write_value(buf, a[i], depth + 1):
			_segments.append("[%d]" % i)
			return false
	return true


func _put_dictionary(buf: StreamPeerBuffer, d: Dictionary, depth: int) -> bool:
	if d.is_typed():
		var kt := d.get_typed_key_builtin()
		var vt := d.get_typed_value_builtin()
		if (kt != TYPE_NIL and not _CODE_OF_TYPE.has(kt)) or (vt != TYPE_NIL and not _CODE_OF_TYPE.has(vt)):
			return _fail(RSaveError.Code.UNSUPPORTED_TYPE, "a Dictionary typed [%s, %s] cannot be saved" % [_type_label(kt), _type_label(vt)])
		buf.put_u8(T_TYPED_DICTIONARY)
		buf.put_u8(_CODE_OF_TYPE.get(kt, 0))
		buf.put_u8(_CODE_OF_TYPE.get(vt, 0))
	else:
		buf.put_u8(T_DICTIONARY)
	buf.put_u32(d.size())
	for k: Variant in d:
		if not _write_value(buf, k, depth + 1):
			_segments.append("{key %s}" % _short(k))
			return false
		if not _write_value(buf, d[k], depth + 1):
			_segments.append(_key_segment(k))
			return false
	return true


func _put_text(buf: StreamPeerBuffer, s: String) -> bool:
	var u := s.to_utf8_buffer()
	if not _storable_utf8(s, u):
		return _fail(RSaveError.Code.UNSUPPORTED_TYPE, "a string holds a character that cannot be stored (NUL or a lone surrogate)")
	buf.put_u32(u.size())
	buf.put_data(u)
	return true


## True when the text survives the trip through strict UTF-8 (no NUL, no lone surrogate).
static func storable_text(s: String) -> bool:
	return _storable_utf8(s, s.to_utf8_buffer())


static func _storable_utf8(s: String, u: PackedByteArray) -> bool:
	if u.size() == s.length():
		return not u.has(0)
	var back: Variant = utf8_to_string(u)
	return back is String and back == s


func _read_value(depth: int) -> Variant:
	if depth > _depth_limit:
		return _decode_fail("nested deeper than %d levels" % max_depth, RSaveError.Code.TOO_DEEP)
	if depth > _deepest:
		_deepest = depth
	_values += 1
	if _values > max_values:
		return _decode_fail("more than %d values" % max_values, RSaveError.Code.TOO_LARGE)
	if _p >= _n:
		return _decode_fail("the data ends where a value should start")
	var tag := _b[_p]
	_p += 1
	match tag:
		T_NIL:
			return null
		T_FALSE:
			return false
		T_TRUE:
			return true
		T_INT:
			if not _need(8):
				return null
			_p += 8
			return _b.decode_s64(_p - 8)
		T_FLOAT:
			if not _need(8):
				return null
			_p += 8
			return _b.decode_double(_p - 8)
		T_STRING:
			return _get_text()
		T_STRING_NAME:
			var s: Variant = _get_text()
			return null if s == null else StringName(s)
		T_NODE_PATH:
			var s: Variant = _get_text()
			return null if s == null else NodePath(s)
		T_COLOR:
			if not _need(16):
				return null
			var c := Color(_b.decode_float(_p), _b.decode_float(_p + 4), _b.decode_float(_p + 8), _b.decode_float(_p + 12))
			_p += 16
			return c
		T_ARRAY:
			return _get_array(depth, TYPE_NIL, false)
		T_TYPED_ARRAY:
			if not _need(1):
				return null
			var code := _b[_p]
			_p += 1
			if not _type_of_code.has(code):
				return _decode_fail("unknown element type %d" % code)
			return _get_array(depth, _type_of_code[code], true)
		T_DICTIONARY:
			return _get_dictionary(depth, TYPE_NIL, TYPE_NIL, false)
		T_TYPED_DICTIONARY:
			if not _need(2):
				return null
			var kc := _b[_p]
			var vc := _b[_p + 1]
			_p += 2
			if (kc != 0 and not _type_of_code.has(kc)) or (vc != 0 and not _type_of_code.has(vc)) or (kc == 0 and vc == 0):
				return _decode_fail("unknown dictionary types %d, %d" % [kc, vc])
			return _get_dictionary(depth, _type_of_code.get(kc, TYPE_NIL), _type_of_code.get(vc, TYPE_NIL), true)
		T_PACKED_BYTE:
			var n := _count(1)
			if n < 0:
				return null
			_p += n
			return _b.slice(_p - n, _p)
		T_PACKED_INT32:
			var n := _count(4)
			if n < 0:
				return null
			_p += n * 4
			return _b.slice(_p - n * 4, _p).to_int32_array()
		T_PACKED_INT64:
			var n := _count(8)
			if n < 0:
				return null
			_p += n * 8
			return _b.slice(_p - n * 8, _p).to_int64_array()
		T_PACKED_FLOAT32:
			var n := _count(4)
			if n < 0:
				return null
			_p += n * 4
			return _b.slice(_p - n * 4, _p).to_float32_array()
		T_PACKED_FLOAT64:
			var n := _count(8)
			if n < 0:
				return null
			_p += n * 8
			return _b.slice(_p - n * 8, _p).to_float64_array()
		T_PACKED_STRING:
			var n := _count(4)
			if n < 0:
				return null
			if n > max_values - _values:
				return _decode_fail("more than %d values" % max_values, RSaveError.Code.TOO_LARGE)
			_values += n
			var out := PackedStringArray()
			out.resize(n)
			for i in n:
				var s: Variant = _get_text()
				if s == null:
					_segments.append("[%d]" % i)
					return null
				out[i] = s
			return out
		T_PACKED_VECTOR2, T_PACKED_VECTOR3, T_PACKED_VECTOR4:
			var t: int = _type_of_code[tag]
			var parts: int = _PACKED_VECTOR_PARTS[t]
			var n := _count(parts * _width)
			if n < 0:
				return null
			var flat := _get_reals(n * parts)
			return floats_to_packed_vectors(t, flat)
		T_PACKED_COLOR:
			var n := _count(16)
			if n < 0:
				return null
			_p += n * 16
			return floats_to_packed_colors(PackedFloat64Array(Array(_b.slice(_p - n * 16, _p).to_float32_array())))
		_:
			if _type_of_code.has(tag):
				var t: int = _type_of_code[tag]
				if _REAL_PARTS.has(t):
					var parts: int = _REAL_PARTS[t]
					if not _need(parts * _width):
						return null
					return compose_real(t, _get_reals(parts))
				if _INT_PARTS.has(t):
					var parts: int = _INT_PARTS[t]
					if not _need(parts * 4):
						return null
					var c := PackedInt64Array()
					c.resize(parts)
					for i in parts:
						c[i] = _b.decode_s32(_p + i * 4)
					_p += parts * 4
					return compose_int(t, c)
			return _decode_fail("unknown value tag %d at byte %d" % [tag, _p - 1])


func _get_array(depth: int, element_type: int, typed: bool) -> Variant:
	var n := _count(1)
	if n < 0:
		return null
	if n > max_values - _values:
		return _decode_fail("more than %d values" % max_values, RSaveError.Code.TOO_LARGE)
	var out: Array = []
	out.resize(n)
	for i in n:
		var e: Variant = _read_value(depth + 1)
		if error != RSaveError.Code.OK:
			_segments.append("[%d]" % i)
			return null
		if typed and typeof(e) != element_type:
			_segments.append("[%d]" % i)
			return _decode_fail("%s in an Array[%s]" % [_type_label(typeof(e)), _type_label(element_type)])
		out[i] = e
	if typed:
		return Array(out, element_type, &"", null)
	return out


func _get_dictionary(depth: int, key_type: int, value_type: int, typed: bool) -> Variant:
	var n := _count(2)
	if n < 0:
		return null
	var out := {}
	for i in n:
		var k: Variant = _read_value(depth + 1)
		if error != RSaveError.Code.OK:
			_segments.append("{key %d}" % i)
			return null
		var v: Variant = _read_value(depth + 1)
		if error != RSaveError.Code.OK:
			_segments.append(_key_segment(k))
			return null
		if typed and ((key_type != TYPE_NIL and typeof(k) != key_type) or (value_type != TYPE_NIL and typeof(v) != value_type)):
			_segments.append(_key_segment(k))
			return _decode_fail("an entry of the wrong type in a Dictionary[%s, %s]" % [_type_label(key_type), _type_label(value_type)])
		out[k] = v
	if out.size() != n:
		return _decode_fail("a dictionary repeats a key")
	if typed:
		return Dictionary(out, key_type, &"", null, value_type, &"", null)
	return out


func _get_text() -> Variant:
	var n := _count(1)
	if n < 0:
		return null
	var raw := _b.slice(_p, _p + n)
	_p += n
	var s: Variant = utf8_to_string(raw)
	if s == null:
		return _decode_fail("a string is not valid UTF-8")
	return s


func _get_reals(count: int) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var bytes := _b.slice(_p, _p + count * _width)
	_p += count * _width
	if _width == 4:
		out = PackedFloat64Array(Array(bytes.to_float32_array()))
	else:
		out = bytes.to_float64_array()
	return out


## Reads a u32 count and checks that count * min_size bytes remain. Returns -1 (and fails) otherwise.
func _count(min_size: int) -> int:
	if not _need(4):
		return -1
	var n := _b.decode_u32(_p)
	_p += 4
	if n * min_size > _n - _p:
		_decode_fail("a count of %d needs more bytes than the %d that remain" % [n, _n - _p])
		return -1
	return n


func _need(k: int) -> bool:
	if _n - _p < k:
		_decode_fail("the data ends in the middle of a value (needs %d bytes, %d remain)" % [k, _n - _p])
		return false
	return true


# ------------------------------------------------------------------------------------------------ JSON

## Encode a value in the JSON form: a readable document that round-trips exactly through
## [method from_json]. Returns "" and sets [member error] on failure.
func to_json(value: Variant, indent: String = "\t") -> String:
	_begin()
	var tree: Variant = _jput(value, 0)
	if error != RSaveError.Code.OK:
		_finish_error()
		return ""
	var doc := {"ronin_save_json": JSON_VERSION, "real_width": REAL_WIDTH, "value": tree}
	var text := _print(doc, indent, 0, false)
	# One scan of the document is much cheaper than one per string; print again with care only when a
	# string held a control character that JSON.stringify gets wrong.
	if _json_needs_care.search(text) != null:
		text = _print(doc, indent, 0, true)
	# from_json refuses a text with more commas and brackets than max_values before parsing it; refuse it
	# here too, so that a document this writes can always be read back.
	if text.count(",") + text.count("[") + text.count("{") > max_values:
		_fail(RSaveError.Code.TOO_LARGE, "the JSON form needs more than %d commas and brackets (RSaveLimits.max_values), more than a load accepts" % max_values)
		_finish_error()
		return ""
	return text


## Decode the JSON form. Returns null and sets [member error] on any problem; never prints.
func from_json(text: String) -> Variant:
	_begin()
	var v: Variant = _from_json(text)
	if error != RSaveError.Code.OK:
		_finish_error()
		return null
	return v


func _from_json(text: String) -> Variant:
	# Godot's parser builds the whole tree before any check here can run, so bound its size first:
	# every value after the first needs a comma, and every container a bracket.
	if text.count(",") + text.count("[") + text.count("{") > max_values:
		return _decode_fail("more than %d values" % max_values, RSaveError.Code.TOO_LARGE)
	# A Godot String cannot hold U+0000: the parser would replace it and print an engine error.
	if text.contains("\\u0000") and _json_escaped_nul.search(text) != null:
		return _decode_fail("a string holds an escaped NUL (\\u0000), which a Godot String cannot hold")
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return _decode_fail("not JSON (line %d: %s)" % [parser.get_error_line(), parser.get_error_message()])
	var doc: Variant = parser.data
	if not doc is Dictionary or not (doc as Dictionary).has("value"):
		return _decode_fail("not a Ronin Save JSON document")
	var d: Dictionary = doc
	if not _json_int_is(d.get("ronin_save_json"), JSON_VERSION):
		return _decode_fail("unknown JSON document version %s" % str(d.get("ronin_save_json")))
	if _json_int_is(d.get("real_width"), 4):
		_width = 4
	elif _json_int_is(d.get("real_width"), 8):
		_width = 8
	else:
		return _decode_fail("unknown real width %s" % str(d.get("real_width")))
	return _jget(d["value"], 0)


func _jput(v: Variant, depth: int) -> Variant:
	if depth > _depth_limit:
		_fail(RSaveError.Code.TOO_DEEP, "nested deeper than %d levels, or the data contains itself" % max_depth)
		return null
	if depth > _deepest:
		_deepest = depth
	_values += 1
	if _values > max_values:
		_count_written(0)
		return null
	var t := typeof(v)
	match t:
		TYPE_NIL, TYPE_BOOL:
			return v
		TYPE_STRING:
			return v if _jtext_ok(v) else null
		TYPE_INT:
			# A bare JSON number is read back as an int when it is whole, so ints within 2^53 stay bare.
			var i: int = v
			if i >= -_MAX_SAFE_JSON_INT and i <= _MAX_SAFE_JSON_INT:
				return i
			return {"int": str(i)}
		TYPE_FLOAT:
			# A float stays a bare number only when it is not whole (so it cannot be read back as an int)
			# and Godot's JSON reader returns the same bits; otherwise it is tagged.
			var x: float = v
			var plain: Variant = _jfloat(x, 8)
			if plain is JsonNumber and x != floorf(x):
				return plain
			return {"float": plain}
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return {_name_of_type[t]: String(v)} if _jtext_ok(String(v)) else null
		TYPE_COLOR:
			var c: Color = v
			return {"Color": [_jfloat(c.r, 4), _jfloat(c.g, 4), _jfloat(c.b, 4), _jfloat(c.a, 4)]}
		TYPE_ARRAY:
			var a: Array = v
			var items: Array = []
			items.resize(a.size())
			for i in a.size():
				items[i] = _jput(a[i], depth + 1)
				if error != RSaveError.Code.OK:
					_segments.append("[%d]" % i)
					return null
			if a.is_typed():
				var et := a.get_typed_builtin()
				if not _CODE_OF_TYPE.has(et):
					_fail(RSaveError.Code.UNSUPPORTED_TYPE, "a typed Array of %s cannot be saved" % _type_label(et))
					return null
				return {"Array[%s]" % _name_of_type[et]: items}
			return items
		TYPE_DICTIONARY:
			return _jput_dictionary(v, depth)
		TYPE_PACKED_BYTE_ARRAY:
			return {"PackedByteArray": Marshalls.raw_to_base64(v)}
		TYPE_PACKED_INT32_ARRAY:
			var a: PackedInt32Array = v
			return {"PackedInt32Array": Array(a) if a.size() <= JSON_LIST_LIMIT else Marshalls.raw_to_base64(a.to_byte_array())}
		TYPE_PACKED_INT64_ARRAY:
			var a: PackedInt64Array = v
			if a.size() > JSON_LIST_LIMIT:
				return {"PackedInt64Array": Marshalls.raw_to_base64(a.to_byte_array())}
			var items: Array = []
			for x in a:
				items.append(_jint(x))
			return {"PackedInt64Array": items}
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY:
			var w := 4 if t == TYPE_PACKED_FLOAT32_ARRAY else 8
			if v.size() > JSON_LIST_LIMIT:
				return {_name_of_type[t]: Marshalls.raw_to_base64(v.to_byte_array())}
			var items: Array = []
			var raw: PackedByteArray = v.to_byte_array()
			for i in v.size():
				var x: float = v[i]
				if w == 4 and is_nan(x):
					# Reading a float32 element as a 64-bit float quiets a signaling NaN: take the stored bits.
					var word := raw.slice(i * 4, i * 4 + 4)
					word.reverse()
					items.append("nan (0x%s)" % word.hex_encode())
				else:
					items.append(_jfloat(x, w))
			return {_name_of_type[t]: items}
		TYPE_PACKED_STRING_ARRAY:
			var a: PackedStringArray = v
			if not _count_written(a.size()):
				return null
			for i in a.size():
				if not _jtext_ok(a[i]):
					_segments.append("[%d]" % i)
					return null
			return {"PackedStringArray": Array(a)}
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR4_ARRAY, TYPE_PACKED_COLOR_ARRAY:
			var is_color := t == TYPE_PACKED_COLOR_ARRAY
			var parts: int = 4 if is_color else _PACKED_VECTOR_PARTS[t]
			var w := 4 if is_color else REAL_WIDTH
			var flat := packed_colors_to_floats(v) if is_color else packed_vectors_to_floats(v)
			if v.size() > JSON_LIST_LIMIT:
				var raw := PackedFloat32Array(Array(flat)).to_byte_array() if w == 4 else flat.to_byte_array()
				return {_name_of_type[t]: Marshalls.raw_to_base64(raw)}
			var items: Array = []
			for i in v.size():
				var one: Array = []
				for k in parts:
					one.append(_jfloat(flat[i * parts + k], w))
				items.append(one)
			return {_name_of_type[t]: items}
		_:
			if _REAL_PARTS.has(t):
				var items: Array = []
				for x in real_parts(v):
					items.append(_jfloat(x, REAL_WIDTH))
				return {_name_of_type[t]: items}
			if _INT_PARTS.has(t):
				return {_name_of_type[t]: Array(int_parts(v))}
			_fail(RSaveError.Code.UNSUPPORTED_TYPE, _refusal(v))
			return null


func _jput_dictionary(d: Dictionary, depth: int) -> Variant:
	var tag := "Dictionary"
	if d.is_typed():
		var kt := d.get_typed_key_builtin()
		var vt := d.get_typed_value_builtin()
		if (kt != TYPE_NIL and not _CODE_OF_TYPE.has(kt)) or (vt != TYPE_NIL and not _CODE_OF_TYPE.has(vt)):
			_fail(RSaveError.Code.UNSUPPORTED_TYPE, "a Dictionary typed [%s, %s] cannot be saved" % [_type_label(kt), _type_label(vt)])
			return null
		tag = "Dictionary[%s, %s]" % [_name_of_type.get(kt, "Variant"), _name_of_type.get(vt, "Variant")]
	var string_keys := true
	for k: Variant in d:
		if typeof(k) != TYPE_STRING:
			string_keys = false
			break
	if string_keys:
		# An untyped dictionary of String keys is written as a plain JSON object, unless its only key
		# reads as a type tag ({"float": ...}); then it is wrapped like any other.
		var bare := not d.is_typed() and not (d.size() == 1 and _is_tag(str(d.keys()[0])))
		var body := {}
		for k: String in d:
			if not _jtext_ok(k) or not _count_written(1):
				_segments.append("{key %s}" % _short(k))
				return null
			body[k] = _jput(d[k], depth + 1)
			if error != RSaveError.Code.OK:
				_segments.append(_key_segment(k))
				return null
		return body if bare else {tag: body}
	var pairs: Array = []
	for k: Variant in d:
		var jk: Variant = _jput(k, depth + 1)
		if error != RSaveError.Code.OK:
			_segments.append("{key %s}" % _short(k))
			return null
		var jv: Variant = _jput(d[k], depth + 1)
		if error != RSaveError.Code.OK:
			_segments.append(_key_segment(k))
			return null
		pairs.append([jk, jv])
	return {tag: pairs}


func _jtext_ok(s: String) -> bool:
	if storable_text(s):
		return true
	return _fail(RSaveError.Code.UNSUPPORTED_TYPE, "a string holds a character that cannot be stored (NUL or a lone surrogate)")


## An int as a JSON number when Godot's JSON reader returns it exactly (|x| <= 2^53), else as text.
static func _jint(x: int) -> Variant:
	if x >= -_MAX_SAFE_JSON_INT and x <= _MAX_SAFE_JSON_INT:
		return x
	return str(x)


## A float as a JSON number (a [JsonNumber] holding its shortest exact text) when Godot's JSON reader
## returns the same bits (at width 4: the same float32), otherwise as "<decimal> (0x<bits>)": exact,
## and still readable. Negative zero always takes the text form.
static func _jfloat(x: float, width: int) -> Variant:
	var bits := float_bits_hex(x) if width == 8 else float32_bits_hex(x)
	if is_finite(x):
		var negative_zero := x == 0.0 and bits.begins_with("8")
		if not negative_zero:
			var exact := _exact_text(x, width)
			if exact != "":
				return JsonNumber.new(exact)
		var text := String.num_scientific(x)
		if negative_zero and not text.begins_with("-"):
			text = "-" + text
		return "%s (0x%s)" % [text, bits]
	var word := "nan" if is_nan(x) else ("inf" if x > 0.0 else "-inf")
	return "%s (0x%s)" % [word, bits]


## The shortest of Godot's decimal forms of x that reads back as exactly x (at width 4: as the same
## float32) and is a valid JSON number, or "" when none does. Godot's reader is not exact for every
## text (it reads "1.4e-45" as 0), so every candidate is checked by reading it back.
static func _exact_text(x: float, width: int) -> String:
	var best := ""
	for candidate: String in [String.num_scientific(x), str(x), JSON.stringify(x, "", false, true)]:
		# A whole number gets ".0", so the text reads as a float ("3.0", not "3").
		var text := candidate if (candidate.contains(".") or candidate.containsn("e")) else candidate + ".0"
		if (best != "" and text.length() >= best.length()) or _json_number.search(text) == null:
			continue
		var back := text.to_float()
		if (width == 8 and float_bits_hex(back) == float_bits_hex(x)) or (width == 4 and float32_bits_hex(back) == float32_bits_hex(x)):
			best = text
	return best


## The value of a decimal label such as "3.56e-29", computed without Godot's reader (which loses
## very small exponents); null when the text is not a decimal number.
static func _decimal_value(word: String) -> Variant:
	var m := _decimal.search(word)
	if m == null:
		return null
	var mantissa := m.get_string(1).to_float()
	var e := m.get_string(3).to_int() if m.get_string(3) != "" else 0
	if e < -290:
		return mantissa * pow(10.0, e + 290) * 1e-290
	if e > 290:
		return mantissa * pow(10.0, e - 290) * 1e290
	return mantissa * pow(10.0, e)


## Writes the JSON tree: short lists and single-key objects (tagged values) on one line, the rest one
## entry per line. An empty indent writes everything on one line. With careful, strings are written by
## _json_quote, which is slower but right for every control character.
static func _print(node: Variant, indent: String, level: int, careful: bool) -> String:
	if node is JsonNumber:
		return (node as JsonNumber).text
	match typeof(node):
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "true" if node else "false"
		TYPE_INT:
			return str(node)
		TYPE_FLOAT:
			return JSON.stringify(node, "", false, true)
		TYPE_STRING:
			return _json_quote(node) if careful else JSON.stringify(node)
		TYPE_ARRAY:
			var a: Array = node
			if a.is_empty():
				return "[]"
			var parts := PackedStringArray()
			for x: Variant in a:
				parts.append(_print(x, indent, level + 1, careful))
			return _wrap("[", "]", parts, indent, level, true)
		TYPE_DICTIONARY:
			var d: Dictionary = node
			if d.is_empty():
				return "{}"
			var parts := PackedStringArray()
			for k: Variant in d:
				var key := _json_quote(str(k)) if careful else JSON.stringify(str(k))
				parts.append("%s: %s" % [key, _print(d[k], indent, level + 1, careful)])
			return _wrap("{", "}", parts, indent, level, d.size() == 1)
	return "null"


static func _wrap(open: String, close: String, parts: PackedStringArray, indent: String, level: int, may_inline: bool) -> String:
	var inline := open + ", ".join(parts) + close
	if indent == "" or (may_inline and inline.length() <= 100 and not inline.contains("\n")):
		return inline
	var pad := "\n" + indent.repeat(level + 1)
	return open + pad + ("," + pad).join(parts) + "\n" + indent.repeat(level) + close


## A JSON string literal that Godot's reader reads back exactly and that strict JSON readers accept. The
## control characters that JSON.stringify gets wrong (see _json_raw_control) are written as \u00XX.
static func _json_quote(s: String) -> String:
	var hits := _json_raw_control.search_all(s)
	if hits.is_empty():
		return JSON.stringify(s)
	var parts := PackedStringArray()
	var at := 0
	for m: RegExMatch in hits:
		var start := m.get_start()
		if start > at:
			var piece := JSON.stringify(s.substr(at, start - at))
			parts.append(piece.substr(1, piece.length() - 2))
		parts.append("\\u%04x" % s.unicode_at(start))
		at = start + 1
	if at < s.length():
		var rest := JSON.stringify(s.substr(at))
		parts.append(rest.substr(1, rest.length() - 2))
	return "\"" + "".join(parts) + "\""


func _jget(node: Variant, depth: int) -> Variant:
	if depth > _depth_limit:
		return _decode_fail("nested deeper than %d levels" % max_depth, RSaveError.Code.TOO_DEEP)
	if depth > _deepest:
		_deepest = depth
	_values += 1
	if _values > max_values:
		return _decode_fail("more than %d values" % max_values, RSaveError.Code.TOO_LARGE)
	match typeof(node):
		TYPE_NIL, TYPE_BOOL, TYPE_STRING:
			return node
		TYPE_FLOAT:
			# A bare number is an int when it is whole and within 2^53, otherwise a float.
			var x: float = node
			if is_finite(x) and x == floorf(x) and absf(x) <= float(_MAX_SAFE_JSON_INT):
				return int(x)
			return x
		TYPE_INT:
			return node
		TYPE_ARRAY:
			var a: Array = node
			var out: Array = []
			out.resize(a.size())
			for i in a.size():
				out[i] = _jget(a[i], depth + 1)
				if error != RSaveError.Code.OK:
					_segments.append("[%d]" % i)
					return null
			return out
		TYPE_DICTIONARY:
			var d: Dictionary = node
			if d.size() == 1 and _is_tag(str(d.keys()[0])):
				var tag: String = d.keys()[0]
				return _jget_tagged(tag, d[tag], depth)
			return _jget_dictionary(d, depth, TYPE_NIL, TYPE_NIL, false)
	return _decode_fail("unexpected JSON value")


func _jget_tagged(tag: String, body: Variant, depth: int) -> Variant:
	match tag:
		"int":
			return _jint_of(body)
		"float":
			return _jfloat_of(body, 8)
		"StringName":
			if not body is String:
				return _decode_fail("StringName needs text")
			return StringName(body)
		"NodePath":
			if not body is String:
				return _decode_fail("NodePath needs text")
			return NodePath(body)
		"Color":
			var c := _jfloats(body, 4, 4)
			return null if c.is_empty() else Color(c[0], c[1], c[2], c[3])
		"Dictionary":
			return _jget_dictionary(body, depth, TYPE_NIL, TYPE_NIL, false)
		"PackedByteArray":
			return _jbytes(body, 1)
		"PackedStringArray":
			if not body is Array:
				return _decode_fail("PackedStringArray needs a list of text")
			if (body as Array).size() > max_values - _values:
				return _decode_fail("more than %d values" % max_values, RSaveError.Code.TOO_LARGE)
			_values += (body as Array).size()
			var out := PackedStringArray()
			for s: Variant in body:
				if not s is String:
					return _decode_fail("PackedStringArray holds something that is not text")
				out.append(s)
			return out
		"PackedInt32Array", "PackedInt64Array":
			var is32 := tag == "PackedInt32Array"
			if body is String:
				var raw: Variant = _jbytes(body, 4 if is32 else 8)
				if raw == null:
					return null
				return (raw as PackedByteArray).to_int32_array() if is32 else (raw as PackedByteArray).to_int64_array()
			if not body is Array:
				return _decode_fail("%s needs a list or base64 text" % tag)
			var ints := PackedInt64Array()
			for x: Variant in body:
				var i: Variant = _jint_of(x)
				if i == null:
					return null
				if is32 and (int(i) < _INT32_MIN or int(i) > _INT32_MAX):
					return _decode_fail("%d does not fit a PackedInt32Array" % int(i))
				ints.append(i)
			return PackedInt32Array(Array(ints)) if is32 else ints
		"PackedFloat32Array", "PackedFloat64Array":
			var w := 4 if tag == "PackedFloat32Array" else 8
			if body is String:
				var raw: Variant = _jbytes(body, w)
				if raw == null:
					return null
				return (raw as PackedByteArray).to_float32_array() if w == 4 else (raw as PackedByteArray).to_float64_array()
			if not body is Array:
				return _decode_fail("%s needs a list or base64 text" % tag)
			var fl := _jfloats(body, (body as Array).size(), w)
			if error != RSaveError.Code.OK:
				return null
			if w == 8:
				return fl
			# Build float32 elements from their bits, so that NaN payloads stay exactly as written.
			var raw := PackedFloat32Array(Array(fl)).to_byte_array()
			for i in fl.size():
				if is_nan(fl[i]):
					var word := (_float_text.search(body[i]).get_string(2) as String).hex_decode()
					word.reverse()
					for k in 4:
						raw[i * 4 + k] = word[k]
			return raw.to_float32_array()
		"PackedVector2Array", "PackedVector3Array", "PackedVector4Array", "PackedColorArray":
			return _jget_packed_vectors(tag, body)
	if tag.begins_with("Array[") and tag.ends_with("]"):
		var et: int = _type_of_name.get(tag.substr(6, tag.length() - 7), -1)
		if et < 0 or et == TYPE_NIL:
			return _decode_fail("unknown typed array %s" % tag)
		if not body is Array:
			return _decode_fail("%s needs a list" % tag)
		# The list is the typed array itself, already counted with its tag: only its elements count.
		var src: Array = body
		var items: Array = []
		items.resize(src.size())
		for i in src.size():
			items[i] = _jget(src[i], depth + 1)
			if error != RSaveError.Code.OK:
				_segments.append("[%d]" % i)
				return null
			if typeof(items[i]) != et:
				_segments.append("[%d]" % i)
				return _decode_fail("%s in an %s" % [_type_label(typeof(items[i])), tag])
		return Array(items, et, &"", null)
	if tag.begins_with("Dictionary[") and tag.ends_with("]"):
		var inner := tag.substr(11, tag.length() - 12).split(", ")
		if inner.size() != 2:
			return _decode_fail("unknown typed dictionary %s" % tag)
		var kt: int = TYPE_NIL if inner[0] == "Variant" else _type_of_name.get(inner[0], -1)
		var vt: int = TYPE_NIL if inner[1] == "Variant" else _type_of_name.get(inner[1], -1)
		if kt < 0 or vt < 0 or (kt == TYPE_NIL and vt == TYPE_NIL):
			return _decode_fail("unknown typed dictionary %s" % tag)
		return _jget_dictionary(body, depth, kt, vt, true)
	var t: int = _type_of_name.get(tag, -1)
	if _REAL_PARTS.has(t):
		var parts: int = _REAL_PARTS[t]
		var c := _jfloats(body, parts, _width)
		return null if c.is_empty() else compose_real(t, c)
	if _INT_PARTS.has(t):
		var parts: int = _INT_PARTS[t]
		if not body is Array or (body as Array).size() != parts:
			return _decode_fail("%s needs %d whole numbers" % [tag, parts])
		var c := PackedInt64Array()
		for x: Variant in body:
			var i: Variant = _jint_of(x)
			if i == null:
				return null
			if int(i) < _INT32_MIN or int(i) > _INT32_MAX:
				return _decode_fail("%d does not fit a %s" % [int(i), tag])
			c.append(i)
		return compose_int(t, c)
	return _decode_fail("unknown tag \"%s\"" % tag)


func _jget_dictionary(body: Variant, depth: int, kt: int, vt: int, typed: bool) -> Variant:
	var out := {}
	var expected := 0
	if body is Dictionary:
		var src: Dictionary = body
		expected = src.size()
		for k: String in src:
			# A key of a JSON object counts as a value, as every key does in the binary form.
			_values += 1
			if _values > max_values:
				return _decode_fail("more than %d values" % max_values, RSaveError.Code.TOO_LARGE)
			var v: Variant = _jget(src[k], depth + 1)
			if error != RSaveError.Code.OK:
				_segments.append(_key_segment(k))
				return null
			out[k] = v
	elif body is Array:
		var pairs: Array = body
		expected = pairs.size()
		for i in pairs.size():
			var pair: Variant = pairs[i]
			if not pair is Array or (pair as Array).size() != 2:
				return _decode_fail("dictionary entry %d is not a [key, value] pair" % i)
			var k: Variant = _jget(pair[0], depth + 1)
			if error != RSaveError.Code.OK:
				_segments.append("{key %d}" % i)
				return null
			var v: Variant = _jget(pair[1], depth + 1)
			if error != RSaveError.Code.OK:
				_segments.append(_key_segment(k))
				return null
			out[k] = v
	else:
		return _decode_fail("a Dictionary needs an object or a list of pairs")
	if out.size() != expected:
		return _decode_fail("a dictionary repeats a key")
	if typed:
		for k: Variant in out:
			if (kt != TYPE_NIL and typeof(k) != kt) or (vt != TYPE_NIL and typeof(out[k]) != vt):
				_segments.append(_key_segment(k))
				return _decode_fail("an entry of the wrong type in a Dictionary[%s, %s]" % [_type_label(kt), _type_label(vt)])
		return Dictionary(out, kt, &"", null, vt, &"", null)
	return out


func _jget_packed_vectors(tag: String, body: Variant) -> Variant:
	var t: int = _type_of_name[tag]
	var is_color := t == TYPE_PACKED_COLOR_ARRAY
	var parts: int = 4 if is_color else _PACKED_VECTOR_PARTS[t]
	var w := 4 if is_color else _width
	var flat := PackedFloat64Array()
	if body is String:
		var raw: Variant = _jbytes(body, parts * w)
		if raw == null:
			return null
		flat = PackedFloat64Array(Array((raw as PackedByteArray).to_float32_array())) if w == 4 else (raw as PackedByteArray).to_float64_array()
	elif body is Array:
		for i in (body as Array).size():
			var c := _jfloats(body[i], parts, w)
			if c.is_empty():
				_segments.append("[%d]" % i)
				return null
			flat.append_array(c)
	else:
		return _decode_fail("%s needs a list or base64 text" % tag)
	return floats_to_packed_colors(flat) if is_color else floats_to_packed_vectors(t, flat)


func _jint_of(x: Variant) -> Variant:
	if x is float:
		var f: float = x
		if not is_finite(f) or f != floorf(f) or absf(f) > float(_MAX_SAFE_JSON_INT):
			return _decode_fail("%s is not a whole number that JSON can hold exactly" % str(f))
		return int(f)
	if x is String:
		var s: String = x
		if _int_text.search(s) == null or not s.is_valid_int() or str(s.to_int()) != s:
			return _decode_fail("\"%s\" is not a whole number" % s.left(40))
		return s.to_int()
	return _decode_fail("an int needs a number or text")


## Parses count floats (numbers or "<decimal> (0x<bits>)") at the given width. Empty on failure.
func _jfloats(body: Variant, count: int, width: int) -> PackedFloat64Array:
	if not body is Array or (body as Array).size() != count:
		_decode_fail("expected a list of %d numbers" % count)
		return PackedFloat64Array()
	var out := PackedFloat64Array()
	out.resize(count)
	for i in count:
		var f: Variant = _jfloat_of(body[i], width)
		if f == null:
			return PackedFloat64Array()
		out[i] = f
	return out


func _jfloat_of(x: Variant, width: int) -> Variant:
	if x is float:
		return x
	if not x is String:
		return _decode_fail("a float needs a number or \"<decimal> (0x<bits>)\"")
	var m := _float_text.search(x)
	var hex_len := 16 if width == 8 else 8
	if m == null or m.get_string(2).length() != hex_len:
		return _decode_fail("\"%s\" is not a float written as \"<decimal> (0x<%d hex digits>)\"" % [str(x).left(48), hex_len])
	var value := hex_to_float(m.get_string(2))
	var word := m.get_string(1)
	var consistent := false
	if is_nan(value):
		consistent = word == "nan"
	elif is_inf(value):
		consistent = word == ("inf" if value > 0.0 else "-inf")
	else:
		var approx: Variant = _decimal_value(word)
		consistent = approx != null and (absf(float(approx) - value) <= absf(value) * 1e-9 or absf(float(approx) - value) <= 1e-310)
	if not consistent:
		return _decode_fail("float text \"%s\" disagrees with its bits; write a plain number to change it" % str(x).left(48))
	return value


func _jbytes(body: Variant, element_size: int) -> Variant:
	if not body is String:
		return _decode_fail("expected base64 text")
	var s: String = body
	if s.length() % 4 != 0 or _base64.search(s) == null:
		return _decode_fail("not base64 text")
	var raw := Marshalls.base64_to_raw(s) if s != "" else PackedByteArray()
	if raw.size() % element_size != 0:
		return _decode_fail("%d bytes do not divide into elements of %d" % [raw.size(), element_size])
	return raw


## True for the key of a tagged JSON value: {"int": ...}, {"Vector2": [...]}, {"Array[int]": [...]}...
static func _is_tag(key: String) -> bool:
	if key == "int" or key == "float" or key == "Dictionary":
		return true
	if (key.begins_with("Array[") or key.begins_with("Dictionary[")) and key.ends_with("]"):
		return true
	var t: int = _type_of_name.get(key, -1)
	return t == TYPE_STRING_NAME or t == TYPE_NODE_PATH or t == TYPE_COLOR or _REAL_PARTS.has(t) \
		or _INT_PARTS.has(t) or (t >= TYPE_PACKED_BYTE_ARRAY and t <= TYPE_PACKED_VECTOR4_ARRAY)


static func _json_int_is(v: Variant, want: int) -> bool:
	return (v is float or v is int) and float(v) == float(want)


# --------------------------------------------------------------------------------------------- helpers

## The components of a real-number math type, in file order (see ARCHITECTURE.md).
static func real_parts(v: Variant) -> PackedFloat64Array:
	match typeof(v):
		TYPE_VECTOR2:
			var x: Vector2 = v
			return PackedFloat64Array([x.x, x.y])
		TYPE_RECT2:
			var r: Rect2 = v
			return PackedFloat64Array([r.position.x, r.position.y, r.size.x, r.size.y])
		TYPE_VECTOR3:
			var x: Vector3 = v
			return PackedFloat64Array([x.x, x.y, x.z])
		TYPE_TRANSFORM2D:
			var t: Transform2D = v
			return PackedFloat64Array([t.x.x, t.x.y, t.y.x, t.y.y, t.origin.x, t.origin.y])
		TYPE_VECTOR4:
			var x: Vector4 = v
			return PackedFloat64Array([x.x, x.y, x.z, x.w])
		TYPE_PLANE:
			var p: Plane = v
			return PackedFloat64Array([p.normal.x, p.normal.y, p.normal.z, p.d])
		TYPE_QUATERNION:
			var q: Quaternion = v
			return PackedFloat64Array([q.x, q.y, q.z, q.w])
		TYPE_AABB:
			var b: AABB = v
			return PackedFloat64Array([b.position.x, b.position.y, b.position.z, b.size.x, b.size.y, b.size.z])
		TYPE_BASIS:
			var b: Basis = v
			return PackedFloat64Array([b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z])
		TYPE_TRANSFORM3D:
			var t: Transform3D = v
			var b := t.basis
			return PackedFloat64Array([b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z,
				t.origin.x, t.origin.y, t.origin.z])
	return PackedFloat64Array()


## Builds a real-number math type from its components (the inverse of [method real_parts]).
static func compose_real(t: int, c: PackedFloat64Array) -> Variant:
	match t:
		TYPE_VECTOR2:
			return Vector2(c[0], c[1])
		TYPE_RECT2:
			return Rect2(c[0], c[1], c[2], c[3])
		TYPE_VECTOR3:
			return Vector3(c[0], c[1], c[2])
		TYPE_TRANSFORM2D:
			return Transform2D(Vector2(c[0], c[1]), Vector2(c[2], c[3]), Vector2(c[4], c[5]))
		TYPE_VECTOR4:
			return Vector4(c[0], c[1], c[2], c[3])
		TYPE_PLANE:
			return Plane(Vector3(c[0], c[1], c[2]), c[3])
		TYPE_QUATERNION:
			return Quaternion(c[0], c[1], c[2], c[3])
		TYPE_AABB:
			return AABB(Vector3(c[0], c[1], c[2]), Vector3(c[3], c[4], c[5]))
		TYPE_BASIS:
			return Basis(Vector3(c[0], c[1], c[2]), Vector3(c[3], c[4], c[5]), Vector3(c[6], c[7], c[8]))
		TYPE_TRANSFORM3D:
			return Transform3D(Basis(Vector3(c[0], c[1], c[2]), Vector3(c[3], c[4], c[5]), Vector3(c[6], c[7], c[8])),
				Vector3(c[9], c[10], c[11]))
	return null


static func int_parts(v: Variant) -> PackedInt64Array:
	match typeof(v):
		TYPE_VECTOR2I:
			var x: Vector2i = v
			return PackedInt64Array([x.x, x.y])
		TYPE_RECT2I:
			var r: Rect2i = v
			return PackedInt64Array([r.position.x, r.position.y, r.size.x, r.size.y])
		TYPE_VECTOR3I:
			var x: Vector3i = v
			return PackedInt64Array([x.x, x.y, x.z])
		TYPE_VECTOR4I:
			var x: Vector4i = v
			return PackedInt64Array([x.x, x.y, x.z, x.w])
	return PackedInt64Array()


static func compose_int(t: int, c: PackedInt64Array) -> Variant:
	match t:
		TYPE_VECTOR2I:
			return Vector2i(c[0], c[1])
		TYPE_RECT2I:
			return Rect2i(c[0], c[1], c[2], c[3])
		TYPE_VECTOR3I:
			return Vector3i(c[0], c[1], c[2])
		TYPE_VECTOR4I:
			return Vector4i(c[0], c[1], c[2], c[3])
	return null


static func packed_vectors_to_floats(a: Variant) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	match typeof(a):
		TYPE_PACKED_VECTOR2_ARRAY:
			var src: PackedVector2Array = a
			out.resize(src.size() * 2)
			for i in src.size():
				out[i * 2] = src[i].x
				out[i * 2 + 1] = src[i].y
		TYPE_PACKED_VECTOR3_ARRAY:
			var src: PackedVector3Array = a
			out.resize(src.size() * 3)
			for i in src.size():
				var p := src[i]
				out[i * 3] = p.x
				out[i * 3 + 1] = p.y
				out[i * 3 + 2] = p.z
		TYPE_PACKED_VECTOR4_ARRAY:
			var src: PackedVector4Array = a
			out.resize(src.size() * 4)
			for i in src.size():
				var p := src[i]
				out[i * 4] = p.x
				out[i * 4 + 1] = p.y
				out[i * 4 + 2] = p.z
				out[i * 4 + 3] = p.w
	return out


static func floats_to_packed_vectors(t: int, f: PackedFloat64Array) -> Variant:
	match t:
		TYPE_PACKED_VECTOR2_ARRAY:
			var out := PackedVector2Array()
			out.resize(f.size() / 2)
			for i in out.size():
				out[i] = Vector2(f[i * 2], f[i * 2 + 1])
			return out
		TYPE_PACKED_VECTOR3_ARRAY:
			var out := PackedVector3Array()
			out.resize(f.size() / 3)
			for i in out.size():
				out[i] = Vector3(f[i * 3], f[i * 3 + 1], f[i * 3 + 2])
			return out
		TYPE_PACKED_VECTOR4_ARRAY:
			var out := PackedVector4Array()
			out.resize(f.size() / 4)
			for i in out.size():
				out[i] = Vector4(f[i * 4], f[i * 4 + 1], f[i * 4 + 2], f[i * 4 + 3])
			return out
	return null


static func packed_colors_to_floats(a: PackedColorArray) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(a.size() * 4)
	for i in a.size():
		var c := a[i]
		out[i * 4] = c.r
		out[i * 4 + 1] = c.g
		out[i * 4 + 2] = c.b
		out[i * 4 + 3] = c.a
	return out


static func floats_to_packed_colors(f: PackedFloat64Array) -> PackedColorArray:
	var out := PackedColorArray()
	out.resize(f.size() / 4)
	for i in out.size():
		out[i] = Color(f[i * 4], f[i * 4 + 1], f[i * 4 + 2], f[i * 4 + 3])
	return out


## The 64 bits of a double as 16 hex digits, most significant first ("3ff0000000000000" for 1.0).
static func float_bits_hex(x: float) -> String:
	var b := PackedFloat64Array([x]).to_byte_array()
	b.reverse()
	return b.hex_encode()


## The 32 bits of a float32 as 8 hex digits, most significant first ("3f800000" for 1.0).
static func float32_bits_hex(x: float) -> String:
	var b := PackedFloat32Array([x]).to_byte_array()
	b.reverse()
	return b.hex_encode()


## The inverse of [method float_bits_hex] (16 digits) and [method float32_bits_hex] (8 digits).
static func hex_to_float(hex: String) -> float:
	var b := hex.hex_decode()
	b.reverse()
	return b.decode_double(0) if b.size() == 8 else b.decode_float(0)


## Strict UTF-8 to String: null for invalid UTF-8, a NUL byte, overlong forms or surrogates, without
## letting the engine print a parsing error. Plain ASCII takes a native fast path.
static func utf8_to_string(raw: PackedByteArray) -> Variant:
	if raw.is_empty():
		return ""
	var ascii := raw.get_string_from_ascii()
	if ascii.length() == raw.size() and ascii.to_utf8_buffer() == raw:
		return ascii
	if not is_strict_utf8(raw):
		return null
	var s := raw.get_string_from_utf8()
	if s.to_utf8_buffer() != raw:
		# Godot drops a leading byte-order mark; keep it so the round trip stays exact.
		if raw.size() >= 3 and raw[0] == 0xEF and raw[1] == 0xBB and raw[2] == 0xBF:
			var rest: Variant = utf8_to_string(raw.slice(3))
			if rest is String and (char(0xFEFF) + rest).to_utf8_buffer() == raw:
				return char(0xFEFF) + rest
		return null
	return s


## RFC 3629 UTF-8 check, with NUL refused (Godot strings cannot hold it).
static func is_strict_utf8(b: PackedByteArray) -> bool:
	var i := 0
	var n := b.size()
	while i < n:
		var c := b[i]
		if c < 0x80:
			if c == 0:
				return false
			i += 1
		elif c >= 0xC2 and c <= 0xDF:
			if i + 1 >= n or (b[i + 1] & 0xC0) != 0x80:
				return false
			i += 2
		elif c >= 0xE0 and c <= 0xEF:
			if i + 2 >= n:
				return false
			var c1 := b[i + 1]
			if (c1 & 0xC0) != 0x80 or (b[i + 2] & 0xC0) != 0x80:
				return false
			if (c == 0xE0 and c1 < 0xA0) or (c == 0xED and c1 >= 0xA0):
				return false
			i += 3
		elif c >= 0xF0 and c <= 0xF4:
			if i + 3 >= n:
				return false
			var c1 := b[i + 1]
			if (c1 & 0xC0) != 0x80 or (b[i + 2] & 0xC0) != 0x80 or (b[i + 3] & 0xC0) != 0x80:
				return false
			if (c == 0xF0 and c1 < 0x90) or (c == 0xF4 and c1 >= 0x90):
				return false
			i += 4
		else:
			return false
	return true


## True when the value (and everything inside it) can be saved.
static func is_supported_type(t: int) -> bool:
	return t == TYPE_NIL or _CODE_OF_TYPE.has(t)


## Godot's name of a type ("int", "Vector2", "PackedByteArray"); "Variant" for TYPE_NIL.
static func type_label(t: int) -> String:
	return _type_label(t)


func _begin() -> void:
	_depth_limit = clampi(max_depth, 1, 250)
	error = RSaveError.Code.OK
	error_detail = ""
	_reason = ""
	_segments.clear()
	_values = 0
	_deepest = 0


## Count n values written, as a load counts them. Saving refuses data that a load with the same
## max_values would refuse, so that every save can be read back.
func _count_written(n: int) -> bool:
	if _values > max_values or n > max_values - _values:
		return _fail(RSaveError.Code.TOO_LARGE, "the data holds more than %d values (RSaveLimits.max_values), more than a load accepts" % max_values)
	_values += n
	return true


func _fail(code: int, reason: String) -> bool:
	if error == RSaveError.Code.OK:
		error = code
		_reason = reason
	return false


func _decode_fail(reason: String, code: int = RSaveError.Code.DECODE_FAILED) -> Variant:
	_fail(code, reason)
	return null


func _finish_error() -> void:
	# Segments were collected innermost first while unwinding. Very deep paths keep their first and
	# last steps so that the message stays short.
	var path := "data"
	var count := _segments.size()
	for i in range(count - 1, -1, -1):
		var outer := count - 1 - i
		if count > 16 and outer >= 8 and i >= 6:
			if outer == 8:
				path += "...(%d more)..." % (count - 14)
			continue
		var seg := _segments[i]
		path += seg if seg.begins_with("[") or seg.begins_with("{") else "." + seg
	error_detail = "%s: %s" % [path, _reason]


static func _key_segment(k: Variant) -> String:
	if k is String or k is StringName:
		var s := String(k)
		if s.is_valid_identifier():
			return s
		return "[\"%s\"]" % s.left(40).c_escape()
	return "[%s]" % _short(k)


static func _short(v: Variant) -> String:
	var s := str(v)
	return s if s.length() <= 40 else s.left(37) + "..."


static func _refusal(v: Variant) -> String:
	var t := typeof(v)
	if t == TYPE_OBJECT:
		var o: Object = v
		var cls := "null" if o == null else o.get_class()
		return "an Object (%s) cannot be saved; save the data it holds instead" % cls
	return "%s cannot be saved" % _REFUSED.get(t, type_string(t))


static func _type_label(t: int) -> String:
	if t == TYPE_NIL:
		return "Variant"
	return type_string(t)


static func _invert(d: Dictionary[int, int]) -> Dictionary[int, int]:
	var out: Dictionary[int, int] = {}
	for k in d:
		out[d[k]] = k
	return out


static func _type_names() -> Dictionary[int, String]:
	var out: Dictionary[int, String] = {}
	for t in _CODE_OF_TYPE:
		out[t] = type_string(t)
	return out


static func _invert_names(d: Dictionary[int, String]) -> Dictionary[String, int]:
	var out: Dictionary[String, int] = {}
	for k in d:
		out[d[k]] = k
	return out
