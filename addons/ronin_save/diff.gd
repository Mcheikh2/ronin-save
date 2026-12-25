class_name RSaveDiff
extends RefCounted
## Exact comparison of save data, and a readable list of what differs (used by migration reports).
##
## "Equal" here is stricter than GDScript's [code]==[/code]: the types must match (42 is not 42.0, a
## typed Array is not an untyped one), dictionary keys must be in the same order (iteration order changes
## what a game does), and floats compare by their bits (NaN equals the same NaN, -0.0 differs from 0.0).


## True when both values encode to the same bytes in the binary form. Values that cannot be saved
## (Objects, Callables...) are never equal. The comparison has no value-count limit.
static func equal(a: Variant, b: Variant) -> bool:
	var codec := RSaveCodec.new()
	codec.max_values = 1 << 62
	var ea := codec.to_binary(a)
	if codec.error != RSaveError.Code.OK:
		return false
	var eb := codec.to_binary(b)
	if codec.error != RSaveError.Code.OK:
		return false
	return ea == eb


## The path of the first difference between two values ("data.player.hp: 42 -> 42.0"), or "" when they
## are equal.
static func first_difference(a: Variant, b: Variant) -> String:
	var found := diff(a, b, 1)
	if found.is_empty():
		return "" if equal(a, b) else "data: the values differ"
	var d: Dictionary = found[0]
	return "%s: %s %s -> %s" % [d["path"], d["change"], d["before"], d["after"]]


## Differences between two values, at most max_entries of them. Each entry is
## {"path": String, "change": "added" | "removed" | "changed" | "retyped" | "reordered",
##  "before": String, "after": String} with short previews of the values.
static func diff(before: Variant, after: Variant, max_entries: int = 200) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_walk(before, after, "data", out, max_entries)
	return out


static func _walk(a: Variant, b: Variant, path: String, out: Array[Dictionary], limit: int) -> void:
	if out.size() >= limit:
		return
	var ta := typeof(a)
	var tb := typeof(b)
	if ta != tb:
		out.append(_entry(path, "retyped", a, b))
		return
	if ta == TYPE_DICTIONARY:
		var da: Dictionary = a
		var db: Dictionary = b
		if da.is_typed() != db.is_typed() or da.get_typed_key_builtin() != db.get_typed_key_builtin() \
				or da.get_typed_value_builtin() != db.get_typed_value_builtin():
			out.append(_entry(path, "retyped", a, b))
			return
		for k: Variant in da:
			if not db.has(k):
				_add(out, limit, {"path": path + _segment(k), "change": "removed", "before": preview(da[k]), "after": ""})
		for k: Variant in db:
			if not da.has(k):
				_add(out, limit, {"path": path + _segment(k), "change": "added", "before": "", "after": preview(db[k])})
		for k: Variant in da:
			if db.has(k):
				_walk(da[k], db[k], path + _segment(k), out, limit)
		var shared_a: Array = da.keys().filter(func(k: Variant) -> bool: return db.has(k))
		var shared_b: Array = db.keys().filter(func(k: Variant) -> bool: return da.has(k))
		if not equal(shared_a, shared_b):
			_add(out, limit, {"path": path, "change": "reordered", "before": "keys in an earlier order", "after": "keys in a new order"})
		return
	if ta == TYPE_ARRAY:
		var aa: Array = a
		var ab: Array = b
		if aa.is_typed() != ab.is_typed() or aa.get_typed_builtin() != ab.get_typed_builtin():
			out.append(_entry(path, "retyped", a, b))
			return
		for i in mini(aa.size(), ab.size()):
			_walk(aa[i], ab[i], "%s[%d]" % [path, i], out, limit)
		for i in range(ab.size(), aa.size()):
			_add(out, limit, {"path": "%s[%d]" % [path, i], "change": "removed", "before": preview(aa[i]), "after": ""})
		for i in range(aa.size(), ab.size()):
			_add(out, limit, {"path": "%s[%d]" % [path, i], "change": "added", "before": "", "after": preview(ab[i])})
		return
	if not equal(a, b):
		out.append(_entry(path, "changed", a, b))


static func _add(out: Array[Dictionary], limit: int, entry: Dictionary) -> void:
	if out.size() < limit:
		out.append(entry)


static func _entry(path: String, change: String, a: Variant, b: Variant) -> Dictionary:
	return {"path": path, "change": change, "before": preview(a), "after": preview(b)}


static func _segment(k: Variant) -> String:
	if k is String and (k as String).is_valid_identifier():
		return "." + String(k)
	return "[%s]" % preview(k)


## A short, typed preview of a value: 42, 42.0, "text", &"name", Vector2(1, 2), Array(3), {4 keys}.
static func preview(v: Variant, max_length: int = 48) -> String:
	var s := ""
	match typeof(v):
		TYPE_NIL:
			s = "null"
		TYPE_STRING:
			s = "\"%s\"" % String(v).c_escape()
		TYPE_STRING_NAME:
			s = "&\"%s\"" % String(v).c_escape()
		TYPE_NODE_PATH:
			s = "^\"%s\"" % String(v).c_escape()
		TYPE_FLOAT:
			var f: float = v
			s = str(f) if f != floorf(f) or not is_finite(f) else "%.1f" % f
		TYPE_ARRAY:
			var a: Array = v
			s = ("Array[%s](%d)" % [RSaveCodec.type_label(a.get_typed_builtin()), a.size()]) if a.is_typed() else "Array(%d)" % a.size()
			if a.size() <= 4 and not a.is_typed():
				var parts := PackedStringArray()
				for e: Variant in a:
					parts.append(preview(e, 16))
				s = "[%s]" % ", ".join(parts)
		TYPE_DICTIONARY:
			s = "{%d keys}" % (v as Dictionary).size()
		TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, \
				TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, \
				TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_VECTOR4_ARRAY:
			s = "%s(%d)" % [type_string(typeof(v)), v.size()]
		_:
			s = "%s%s" % [type_string(typeof(v)) if typeof(v) > TYPE_FLOAT else "", str(v)]
	if s.length() > max_length:
		s = s.left(max_length - 3) + "..."
	return s
