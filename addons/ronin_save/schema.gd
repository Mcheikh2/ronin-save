class_name RSaveSchema
extends RefCounted
## A declared shape for save data, checked after a save is decoded and migrated and before it reaches
## the game. A save that does not match is refused with the path of every problem, instead of loading
## half and failing later in play (the defect the wave-1 RONIN games each fixed by hand).
##
## [codeblock]
## var schema := RSaveSchema.dict({
##     "day": RSaveSchema.integer().between(1, 100000),
##     "explorer": RSaveSchema.of_type(TYPE_VECTOR2I),
##     "inventory": RSaveSchema.dict_of(RSaveSchema.string_name(), RSaveSchema.integer().between(0, 999)),
##     "terrain": RSaveSchema.packed(TYPE_PACKED_BYTE_ARRAY).size(48 * 27).between(0, 5),
##     "journal": RSaveSchema.packed(TYPE_PACKED_STRING_ARRAY).size_between(0, 500),
##     "notes": RSaveSchema.text().max_length(2000).optional(),
## })
## var problems := schema.validate(data)   # PackedStringArray, empty when the data matches
## [/codeblock]

enum Kind { ANY, TYPE, NUMBER, DICT, DICT_OF, ARRAY_OF, ONE_OF }

const _PACKED_NUMERIC: Array[int] = [
	TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY,
	TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY,
]

var kind: int = Kind.ANY
var type: int = TYPE_NIL
var fields: Dictionary[String, RSaveSchema] = {}
var key_schema: RSaveSchema = null
var item_schema: RSaveSchema = null
var choices: Array = []
var is_optional: bool = false
var is_nullable: bool = false
var unknown_keys_allowed: bool = false
var finite_only: bool = true
var has_min: bool = false
var has_max: bool = false
var min_value: Variant = 0
var max_value: Variant = 0
var min_size: int = 0
var max_size: int = -1
var checks: Array[Callable] = []


# --------------------------------------------------------------------------------------------- builders

## Anything at all.
static func any() -> RSaveSchema:
	return RSaveSchema.new()


## Exactly this Variant type (TYPE_VECTOR2, TYPE_COLOR, TYPE_PACKED_INT32_ARRAY...).
static func of_type(t: int) -> RSaveSchema:
	var s := RSaveSchema.new()
	s.kind = Kind.TYPE
	s.type = t
	return s


static func boolean() -> RSaveSchema:
	return of_type(TYPE_BOOL)


static func integer() -> RSaveSchema:
	return of_type(TYPE_INT)


## A float; NaN and infinities are refused unless [method allow_non_finite] is called.
static func floating() -> RSaveSchema:
	return of_type(TYPE_FLOAT)


## An int or a float.
static func number() -> RSaveSchema:
	var s := RSaveSchema.new()
	s.kind = Kind.NUMBER
	return s


static func text() -> RSaveSchema:
	return of_type(TYPE_STRING)


static func string_name() -> RSaveSchema:
	return of_type(TYPE_STRING_NAME)


## A packed array of the given type ([method size], [method between] apply to it).
static func packed(t: int) -> RSaveSchema:
	return of_type(t)


## A Dictionary with these String keys. Every key is required unless its schema is
## [method optional]; keys not listed are refused unless [method allow_unknown_keys] is called.
static func dict(field_schemas: Dictionary) -> RSaveSchema:
	var s := RSaveSchema.new()
	s.kind = Kind.DICT
	s.type = TYPE_DICTIONARY
	for k: Variant in field_schemas:
		s.fields[String(k)] = field_schemas[k]
	return s


## A Dictionary whose keys and values match the given schemas (null: anything).
static func dict_of(keys: RSaveSchema, values: RSaveSchema) -> RSaveSchema:
	var s := RSaveSchema.new()
	s.kind = Kind.DICT_OF
	s.type = TYPE_DICTIONARY
	s.key_schema = keys
	s.item_schema = values
	return s


## An Array whose elements match the given schema.
static func array_of(items: RSaveSchema) -> RSaveSchema:
	var s := RSaveSchema.new()
	s.kind = Kind.ARRAY_OF
	s.type = TYPE_ARRAY
	s.item_schema = items
	return s


## One of the listed values (compared exactly, type included).
static func one_of(values: Array) -> RSaveSchema:
	var s := RSaveSchema.new()
	s.kind = Kind.ONE_OF
	s.choices = values.duplicate()
	return s


# -------------------------------------------------------------------------------------------- modifiers

## The key may be missing from its parent dictionary.
func optional() -> RSaveSchema:
	is_optional = true
	return self


## The value may be null.
func nullable() -> RSaveSchema:
	is_nullable = true
	return self


## Numbers (and every element of a packed numeric array) must lie in [lo, hi].
func between(lo: Variant, hi: Variant) -> RSaveSchema:
	return at_least(lo).at_most(hi)


func at_least(lo: Variant) -> RSaveSchema:
	has_min = true
	min_value = lo
	return self


func at_most(hi: Variant) -> RSaveSchema:
	has_max = true
	max_value = hi
	return self


func allow_non_finite() -> RSaveSchema:
	finite_only = false
	return self


## Exact number of elements (arrays, packed arrays, dictionaries) or characters (text).
func size(n: int) -> RSaveSchema:
	return size_between(n, n)


func size_between(lo: int, hi: int) -> RSaveSchema:
	min_size = lo
	max_size = hi
	return self


func max_length(n: int) -> RSaveSchema:
	max_size = n
	return self


func allow_unknown_keys() -> RSaveSchema:
	unknown_keys_allowed = true
	return self


## A custom rule: callable(value) -> String, "" when the value is fine, otherwise the problem. Use it
## for cross-references ("every home index points at a settlement").
func check(rule: Callable) -> RSaveSchema:
	checks.append(rule)
	return self


# ------------------------------------------------------------------------------------------- validation

## Problems with the value, each "path: what is wrong". Empty when the value matches.
func validate(value: Variant, max_problems: int = 20) -> PackedStringArray:
	var out := PackedStringArray()
	_check(value, "data", out, max_problems)
	return out


func _check(v: Variant, path: String, out: PackedStringArray, limit: int) -> void:
	if out.size() >= limit:
		return
	var t := typeof(v)
	if t == TYPE_NIL and is_nullable:
		return
	match kind:
		Kind.TYPE, Kind.DICT, Kind.DICT_OF, Kind.ARRAY_OF:
			if t != type:
				out.append("%s: expected %s, found %s" % [path, RSaveCodec.type_label(type), _found(v)])
				return
		Kind.NUMBER:
			if t != TYPE_INT and t != TYPE_FLOAT:
				out.append("%s: expected a number, found %s" % [path, _found(v)])
				return
		Kind.ONE_OF:
			for c: Variant in choices:
				if RSaveDiff.equal(c, v):
					return
			out.append("%s: %s is not one of the allowed values" % [path, RSaveDiff.preview(v)])
			return
	if t == TYPE_INT or t == TYPE_FLOAT:
		_check_number(v, path, out)
	elif _PACKED_NUMERIC.has(t):
		_check_packed_numbers(v, path, out)
	_check_size(v, path, out)
	match kind:
		Kind.DICT:
			var d: Dictionary = v
			for k: String in fields:
				var fs: RSaveSchema = fields[k]
				if d.has(k):
					fs._check(d[k], _join(path, k), out, limit)
				elif not fs.is_optional:
					out.append("%s: missing" % _join(path, k))
			if not unknown_keys_allowed:
				for k: Variant in d:
					if not (k is String and fields.has(k)):
						out.append("%s: not expected here" % _join(path, k))
						if out.size() >= limit:
							return
		Kind.DICT_OF:
			var d: Dictionary = v
			for k: Variant in d:
				if key_schema != null:
					key_schema._check(k, "%s{key %s}" % [path, RSaveDiff.preview(k)], out, limit)
				if item_schema != null:
					item_schema._check(d[k], _join(path, k), out, limit)
				if out.size() >= limit:
					return
		Kind.ARRAY_OF:
			var a: Array = v
			if item_schema != null:
				for i in a.size():
					item_schema._check(a[i], "%s[%d]" % [path, i], out, limit)
					if out.size() >= limit:
						return
	for rule in checks:
		if out.size() >= limit:
			return
		var problem: Variant = rule.call(v)
		if problem is String and problem != "":
			out.append("%s: %s" % [path, problem])


func _check_number(v: Variant, path: String, out: PackedStringArray) -> void:
	if v is float and finite_only and not is_finite(v):
		out.append("%s: %s is not a finite number" % [path, str(v)])
		return
	if has_min and _less(v, min_value):
		out.append("%s: %s is below the minimum %s" % [path, RSaveDiff.preview(v), str(min_value)])
	elif has_max and _less(max_value, v):
		out.append("%s: %s is above the maximum %s" % [path, RSaveDiff.preview(v), str(max_value)])


func _check_packed_numbers(v: Variant, path: String, out: PackedStringArray) -> void:
	var is_float := typeof(v) == TYPE_PACKED_FLOAT32_ARRAY or typeof(v) == TYPE_PACKED_FLOAT64_ARRAY
	if not has_min and not has_max and not (is_float and finite_only):
		return
	for i in v.size():
		var x: Variant = v[i]
		if is_float and finite_only and not is_finite(x):
			out.append("%s[%d]: %s is not a finite number" % [path, i, str(x)])
			return
		if (has_min and _less(x, min_value)) or (has_max and _less(max_value, x)):
			out.append("%s[%d]: %s is outside [%s, %s]" % [path, i, str(x), str(min_value) if has_min else "-", str(max_value) if has_max else "-"])
			return


func _check_size(v: Variant, path: String, out: PackedStringArray) -> void:
	var n := -1
	var t := typeof(v)
	if t == TYPE_STRING or t == TYPE_STRING_NAME:
		n = String(v).length()
	elif t == TYPE_ARRAY or t == TYPE_DICTIONARY or (t >= TYPE_PACKED_BYTE_ARRAY and t <= TYPE_PACKED_VECTOR4_ARRAY):
		n = v.size()
	if n < 0:
		return
	if n < min_size:
		out.append("%s: %d elements, fewer than %d" % [path, n, min_size])
	elif max_size >= 0 and n > max_size:
		out.append("%s: %d elements, more than %d" % [path, n, max_size])


static func _less(a: Variant, b: Variant) -> bool:
	if a is int and b is int:
		return (a as int) < (b as int)
	return float(a) < float(b)


static func _join(path: String, k: Variant) -> String:
	if k is String and (k as String).is_valid_identifier():
		return "%s.%s" % [path, k]
	return "%s[%s]" % [path, RSaveDiff.preview(k)]


static func _found(v: Variant) -> String:
	if typeof(v) == TYPE_NIL:
		return "null"
	return "%s (%s)" % [RSaveCodec.type_label(typeof(v)), RSaveDiff.preview(v, 32)]
