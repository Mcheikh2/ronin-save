extends "res://tests/test_case.gd"
## The typed codec: exact round trips of every supported type in both forms, refusals, limits, and
## hostile input that must fail cleanly.

## Negative zero. A -0.0 literal is folded to +0.0 by GDScript 4.5, so it is built from its bits.
var NZ := RSaveCodec.hex_to_float("8000000000000000")


func _every_type() -> Dictionary:
	var typed_vectors: Array[Vector2] = [Vector2(1, 2), Vector2(-0.5, 3.25)]
	var typed_dict: Dictionary[String, int] = {"a": 1, "b": -2}
	var names_to_arrays: Dictionary[StringName, Array] = {&"west": [1, 2], &"east": []}
	# "tiny" is the smallest subnormal, built from its bits: in Godot 4.5 a literal such as 5e-324 reads as 0.0.
	return {
		"nil": null, "yes": true, "no": false,
		"int": 42, "negative": -7, "int_max": 9223372036854775807, "int_min": -9223372036854775807 - 1,
		"float": 0.1, "whole_float": 12.0, "third": 1.0 / 3.0, "tiny": RSaveCodec.hex_to_float("0000000000000001"), "huge": 1.7976931348623157e308,
		"text": "Grüße, 東京, " + char(0x1F5FA) + " \"quoted\" \\ back\tslash\nnew line", "empty": "",
		"string_name": &"inventory", "node_path": NodePath("Party/Leader:position"),
		"v2": Vector2(1.5, -2.25), "v2i": Vector2i(-3, 4), "v3": Vector3(0.1, 0.2, 0.3), "v3i": Vector3i(1, 2, 3),
		"v4": Vector4(1, 2, 3, 4), "v4i": Vector4i(-1, -2, -3, -4), "rect": Rect2(1, 2, 3, 4),
		"rect_i": Rect2i(1, 2, 3, 4), "t2": Transform2D(0.5, Vector2(3, 4)), "plane": Plane(Vector3(0, 1, 0), 2.5),
		"quat": Quaternion(0.1, 0.2, 0.3, 0.9), "aabb": AABB(Vector3(1, 2, 3), Vector3(4, 5, 6)),
		"basis": Basis.from_euler(Vector3(0.1, 0.2, 0.3)),
		"t3": Transform3D(Basis.from_euler(Vector3(0.3, 0.2, 0.1)), Vector3(7, 8, 9)),
		"color": Color(0.1, 0.2, 0.3, 0.4),
		"array": [1, "two", 3.5, [4, [5]], {"six": 6}, null],
		"typed_vectors": typed_vectors,
		"typed_ints": Array([1, 2, 3], TYPE_INT, &"", null),
		"mixed_keys": {1: "one", Vector2i(2, 2): "two", &"three": 3, "four": 4.5, 5.5: [6]},
		"typed_dict": typed_dict,
		"names_to_arrays": names_to_arrays,
		"values_typed_only": Dictionary({"x": 1.5, 2: 2.5}, TYPE_NIL, &"", null, TYPE_FLOAT, &"", null),
		"bytes": PackedByteArray([0, 1, 254, 255]),
		"i32": PackedInt32Array([-2147483648, 0, 2147483647]),
		"i64": PackedInt64Array([-9223372036854775807 - 1, 0, 9223372036854775807]),
		"f32": PackedFloat32Array([0.1, NZ, 3.5]), "negative_zero": NZ,
		"f64": PackedFloat64Array([0.1, 1e300, -1e-300]),
		"strings": PackedStringArray(["a", "", "ü", "東"]),
		"pv2": PackedVector2Array([Vector2(1, 2), Vector2(0.1, 0.2)]),
		"pv3": PackedVector3Array([Vector3(1, 2, 3)]),
		"pv4": PackedVector4Array([Vector4(1, 2, 3, 4)]),
		"colors": PackedColorArray([Color.RED, Color(0.1, 0.2, 0.3, 0.4)]),
		"big_bytes": _bytes(5000),
		"big_floats": _floats(1000),
		"nested": {"deep": {"deeper": [{"deepest": [1, 2, {"x": Vector2(1, 1)}]}]}},
		"empty_array": [], "empty_dict": {}, "empty_packed": PackedInt32Array(),
	}


static func _bytes(n: int) -> PackedByteArray:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var b := PackedByteArray()
	b.resize(n)
	for i in n:
		b[i] = rng.randi() & 0xFF
	return b


static func _floats(n: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var f := PackedFloat32Array()
	for i in n:
		f.append(rng.randf_range(-1000.0, 1000.0))
	return f


func _round_trip_all_forms(value: Variant, label: String) -> void:
	var codec := RSaveCodec.new()
	var bytes := codec.to_binary(value)
	if code(codec.error, RSaveError.Code.OK, label + " binary encode " + codec.error_detail):
		var back: Variant = codec.from_binary(bytes)
		code(codec.error, RSaveError.Code.OK, label + " binary decode " + codec.error_detail)
		same(back, value, label + " binary round trip")
		ok(codec.to_binary(back) == bytes, label + " binary re-encode gives the same bytes")
	for indent in ["\t", ""]:
		var text := codec.to_json(value, indent)
		if not code(codec.error, RSaveError.Code.OK, label + " JSON encode " + codec.error_detail):
			continue
		var back: Variant = codec.from_json(text)
		code(codec.error, RSaveError.Code.OK, label + " JSON decode " + codec.error_detail)
		same(back, value, label + " JSON round trip (indent %s)" % ("tab" if indent != "" else "none"))


func test_reference_comparison_is_strict() -> void:
	# The checks below rely on exact(): make sure it tells apart what a save must keep apart.
	ok(not exact(0.0, NZ), "0.0 and -0.0 differ")
	ok(not exact(Vector2(0, 0), Vector2(NZ, 0)), "a -0.0 component differs")
	ok(not exact(1, 1.0), "int and float differ")
	ok(not exact("a", &"a"), "String and StringName differ")
	ok(not exact([1], Array([1], TYPE_INT, &"", null)), "untyped and typed arrays differ")
	var typed: Dictionary[String, int] = {"a": 1}
	ok(not exact({"a": 1}, typed), "untyped and typed dictionaries differ")
	ok(not exact({"a": 1, "b": 2}, {"b": 2, "a": 1}), "key order matters")
	ok(not exact(RSaveCodec.hex_to_float("7ff8000000000001"), RSaveCodec.hex_to_float("7ff8000000000002")), "NaN payloads differ")
	ok(exact({"a": [1, Vector2(1, 2)]}, {"a": [1, Vector2(1, 2)]}), "equal values compare equal")


func test_every_type_round_trips_in_both_forms() -> void:
	_round_trip_all_forms(_every_type(), "every type")


func test_special_floats_keep_their_bits() -> void:
	var specials := ["7ff8000000000000", "7ff0000000000001", "fff8000000000123", "7ff4000000000000",
		"7ff0000000000000", "fff0000000000000", "8000000000000000", "0000000000000000", "0000000000000001",
		"000fffffffffffff", "0010000000000000", "7fefffffffffffff", "ffefffffffffffff", "3fb999999999999a",
		"3fd5555555555555", "bff0000000000000"]
	var scalars: Array = []
	var packed := PackedFloat64Array()
	for h: String in specials:
		var x := RSaveCodec.hex_to_float(h)
		ok(RSaveCodec.float_bits_hex(x) == h, "the test can build the bits %s" % h)
		scalars.append(x)
		packed.append(x)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261225
	for i in 2000:
		var b := PackedByteArray()
		b.resize(8)
		b.encode_u32(0, rng.randi())
		b.encode_u32(4, rng.randi())
		var x := b.decode_double(0)
		scalars.append(x)
		packed.append(x)
	_round_trip_all_forms(scalars, "special and random-bit floats as values")
	_round_trip_all_forms(packed, "special and random-bit floats in a PackedFloat64Array")
	var f32 := PackedByteArray()
	for h: String in ["7fc00000", "7f800001", "ffc00123", "7f800000", "ff800000", "80000000", "00000001",
			"007fffff", "7f7fffff", "3dcccccd"]:
		var word := h.hex_decode()
		word.reverse()
		f32.append_array(word)
	_round_trip_all_forms(f32.to_float32_array(), "float32 bit patterns in a PackedFloat32Array")
	var vectors := [Vector2(NZ, INF), Vector3(-INF, 1e-45, NZ), Color(NAN, 0.0, NZ, 1.0), Vector2(NAN, -NAN)]
	_round_trip_all_forms(vectors, "special components of math types")


func test_int_extremes_round_trip_in_json() -> void:
	var ints := [0, -1, 1, 9007199254740991, 9007199254740992, 9007199254740993, -9007199254740993,
		9223372036854775807, -9223372036854775807 - 1, 4294967296]
	_round_trip_all_forms(ints, "int extremes")
	var codec := RSaveCodec.new()
	var text := codec.to_json([9223372036854775807, 42], "")
	ok(text.contains("{\"int\": \"9223372036854775807\"}"), "ints beyond 2^53 are written as text: " + text)
	ok(text.contains(", 42]"), "small ints stay plain numbers: " + text)
	_round_trip_all_forms(PackedInt64Array(ints), "int extremes in a PackedInt64Array")


func test_json_form_is_plain_where_it_can_be() -> void:
	var codec := RSaveCodec.new()
	var text := codec.to_json({"hp": 42, "speed": 2.5, "whole": 3.0, "name": "Ada", "tags": ["a", "b"]}, "")
	ok(text.contains("\"hp\": 42"), "ints are bare: " + text)
	ok(text.contains("\"speed\": 2.5"), "fractional floats are bare: " + text)
	ok(text.contains("\"whole\": {\"float\": 3.0}"), "whole floats are tagged so they stay floats: " + text)
	ok(text.contains("\"tags\": [\"a\", \"b\"]"), "plain arrays stay plain: " + text)
	# A game dictionary whose only key looks like a tag is wrapped, so it is not read as a tag.
	_round_trip_all_forms({"float": 3}, "a dictionary with the key \"float\"")
	_round_trip_all_forms({"Vector2": [1, 2]}, "a dictionary with the key \"Vector2\"")
	_round_trip_all_forms({"int": "x", "other": 1}, "a two-key dictionary with a tag-like key")
	_round_trip_all_forms([{}, [], {"": ""}], "empty containers and empty keys")


func test_strings_round_trip_exactly() -> void:
	var long := "abc" + "é".repeat(50000) + "end"
	var bom := char(0xFEFF) + "starts with a byte-order mark"
	var tricky := "\r\n\t\\\"'" + char(0x7F) + char(0x80) + char(0x2028) + char(0x10FFFF)
	# Every control character, U+000B among them (JSON.stringify writes it as "\v", which JSON does not
	# have), and text that only looks like an escape.
	var controls := "\\u0000 \\v "
	for c in range(1, 32):
		controls += char(c)
	_round_trip_all_forms([long, bom, tricky, controls, "", " ", "東京" + char(0x1F600)], "strings")
	_round_trip_all_forms({long: 1, bom: 2, tricky: 3, controls: 4}, "strings as keys")
	_round_trip_all_forms(PackedStringArray([long, bom, tricky, controls]), "strings in a PackedStringArray")
	# The JSON form is plain JSON for any reader: no raw control character and no "\v" escape.
	var text := RSaveCodec.new().to_json({controls: [controls, char(0x0B)]}, "")
	ok(RegEx.create_from_string("[\\x{01}-\\x{1F}]").search(text) == null, "no raw control character in the JSON form")
	ok(not text.replace("\\\\", "").contains("\\v"), "no \\v escape in the JSON form")


func test_objects_callables_and_rids_are_refused_with_their_path() -> void:
	var node := Node.new()
	var cases := [
		[{"a": [1, {"b": node}]}, "data.a[1].b", "Object (Node)"],
		[{"res": Resource.new()}, "data.res", "Object (Resource)"],
		[{"ref": RefCounted.new()}, "data.ref", "Object (RefCounted)"],
		[{"f": func() -> void: pass}, "data.f", "Callable"],
		[{"s": node.ready}, "data.s", "Signal"],
		[{"r": RID()}, "data.r", "RID"],
		[{"p": Projection.IDENTITY}, "data.p", "Projection"],
		[[Array([], TYPE_OBJECT, &"Node", null)], "data[0]", "typed Array"],
		[{Node2D: 1}, "data{key", "Object"],
	]
	var codec := RSaveCodec.new()
	for c: Array in cases:
		for form in ["binary", "json"]:
			if form == "binary":
				codec.to_binary(c[0])
			else:
				codec.to_json(c[0])
			code(codec.error, RSaveError.Code.UNSUPPORTED_TYPE, "%s refuses %s" % [form, c[2]])
			ok(codec.error_detail.begins_with(c[1]), "%s names the path %s: %s" % [form, c[1], codec.error_detail])
			ok(codec.error_detail.contains(c[2]), "%s says what it is (%s): %s" % [form, c[2], codec.error_detail])
	node.free()


func test_nesting_and_self_reference_hit_the_depth_limit() -> void:
	var codec := RSaveCodec.new()
	var deep: Variant = 1
	for i in 80:
		deep = [deep]
	codec.to_binary(deep)
	code(codec.error, RSaveError.Code.TOO_DEEP, "encoding 80 levels")
	var loop: Array = []
	loop.append(loop)
	codec.to_binary(loop)
	code(codec.error, RSaveError.Code.TOO_DEEP, "an array that contains itself")
	ok(codec.error_detail.length() < 400, "the path of a deep failure is kept short (%d chars)" % codec.error_detail.length())
	codec.to_json(loop)
	code(codec.error, RSaveError.Code.TOO_DEEP, "JSON of an array that contains itself")
	loop.clear()
	# A crafted binary value nested 100000 times must stop at the limit, not overflow the stack.
	var b := PackedByteArray([1, 4])
	for i in 100000:
		b.append_array([RSaveCodec.T_ARRAY, 1, 0, 0, 0])
	b.append(RSaveCodec.T_NIL)
	codec.from_binary(b)
	code(codec.error, RSaveError.Code.TOO_DEEP, "decoding 100000 crafted levels")
	codec.from_json('{"ronin_save_json": 1, "real_width": 4, "value": ' + "[".repeat(100000) + "]".repeat(100000) + "}")
	ok(codec.error != RSaveError.Code.OK, "JSON nested 100000 times is refused (%s)" % RSaveError.name_of(codec.error))
	codec.max_depth = 100000
	codec.from_binary(b)
	code(codec.error, RSaveError.Code.TOO_DEEP, "a max_depth above 250 is capped, so the stack still holds")


func test_hostile_binary_input_fails_cleanly() -> void:
	var codec := RSaveCodec.new()
	var good := codec.to_binary(_every_type())
	var cases := {
		"empty": PackedByteArray(),
		"one byte": PackedByteArray([1]),
		"unknown version": PackedByteArray([9, 4, RSaveCodec.T_NIL]),
		"unknown real width": PackedByteArray([1, 5, RSaveCodec.T_NIL]),
		"unknown tag": PackedByteArray([1, 4, 200]),
		"trailing byte": PackedByteArray([1, 4, RSaveCodec.T_NIL, 0]),
		"array count past the end": PackedByteArray([1, 4, RSaveCodec.T_ARRAY, 255, 255, 255, 255]),
		"string count past the end": PackedByteArray([1, 4, RSaveCodec.T_STRING, 10, 0, 0, 0, 65]),
		"packed count past the end": PackedByteArray([1, 4, RSaveCodec.T_PACKED_FLOAT64, 255, 255, 255, 127]),
		"invalid UTF-8": PackedByteArray([1, 4, RSaveCodec.T_STRING, 2, 0, 0, 0, 0xC3, 0x28]),
		"overlong UTF-8": PackedByteArray([1, 4, RSaveCodec.T_STRING, 2, 0, 0, 0, 0xC0, 0xAF]),
		"encoded surrogate": PackedByteArray([1, 4, RSaveCodec.T_STRING, 3, 0, 0, 0, 0xED, 0xA0, 0x80]),
		"NUL in a string": PackedByteArray([1, 4, RSaveCodec.T_STRING, 3, 0, 0, 0, 65, 0, 66]),
		"typed array with a wrong element": PackedByteArray([1, 4, RSaveCodec.T_TYPED_ARRAY, RSaveCodec.T_INT, 1, 0, 0, 0, RSaveCodec.T_TRUE]),
		"typed array of an unknown type": PackedByteArray([1, 4, RSaveCodec.T_TYPED_ARRAY, 99, 0, 0, 0, 0]),
		"typed dictionary with no types": PackedByteArray([1, 4, RSaveCodec.T_TYPED_DICTIONARY, 0, 0, 0, 0, 0, 0]),
		"repeated key": PackedByteArray([1, 4, RSaveCodec.T_DICTIONARY, 2, 0, 0, 0, RSaveCodec.T_TRUE, RSaveCodec.T_NIL, RSaveCodec.T_TRUE, RSaveCodec.T_NIL]),
	}
	for label: String in cases:
		var v: Variant = codec.from_binary(cases[label])
		ok(codec.error != RSaveError.Code.OK and v == null, "%s is refused (got %s)" % [label, RSaveError.name_of(codec.error)])
		ok(codec.error_detail != "", "%s has a reason" % label)
	var refused := 0
	for n in good.size():
		codec.from_binary(good.slice(0, n))
		if codec.error != RSaveError.Code.OK:
			refused += 1
	ok(refused == good.size(), "every one of the %d truncations is refused (%d were)" % [good.size(), refused])
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var survived := 0
	for i in 300:
		var junk := PackedByteArray([1, 4])
		for j in rng.randi_range(1, 400):
			junk.append(rng.randi() & 0xFF)
		codec.from_binary(junk)
		survived += 1
	ok(survived == 300, "300 random payloads decoded without stopping the run")
	note("binary decoder: %d hand-made hostile inputs, %d truncations and 300 random payloads refused or decoded without an engine error" % [cases.size(), good.size()])


func test_value_count_limit_bounds_allocation() -> void:
	var codec := RSaveCodec.new()
	codec.max_values = 1000
	var big: Array = []
	big.resize(5000)
	var bytes := RSaveCodec.new().to_binary(big)
	codec.from_binary(bytes)
	code(codec.error, RSaveError.Code.TOO_LARGE, "an array of 5000 values over a limit of 1000")
	var text := RSaveCodec.new().to_json(big)
	codec.from_json(text)
	code(codec.error, RSaveError.Code.TOO_LARGE, "the JSON form is bounded before Godot parses it")
	# The count is checked before the array is allocated: a claim of 4 billion elements fails at once.
	var claim := PackedByteArray([1, 4, RSaveCodec.T_ARRAY, 255, 255, 255, 255])
	claim.resize(claim.size() + 64)
	codec.max_values = 1_000_000
	codec.from_binary(claim)
	ok(codec.error != RSaveError.Code.OK, "a 4-billion element claim is refused (%s)" % RSaveError.name_of(codec.error))


func test_saving_and_loading_count_values_alike() -> void:
	# A save may hold no more values than a load accepts, so both directions and both forms must count
	# a value the same way. 14 = outer array 1, int 1, [2, 3] 3, dictionary 1 + 2 keys + 2 values,
	# PackedStringArray 1 + 3 strings.
	var small: Array = [1, [2, 3], {"a": 4, 5: "five"}, PackedStringArray(["x", "y", "z"])]
	var counter := RSaveCodec.new()
	counter.to_binary(small)
	same(counter.value_count(), 14, "the documented count of a small value")
	var samples := {
		"every type": _every_type(),
		"small": small,
		"a key that reads as a tag": {"float": 1.5},
		"String-keyed Dictionary[String, int]": Dictionary({"a": 1, "b": 2}, TYPE_STRING, &"", null, TYPE_INT, &"", null),
		"long PackedStringArray": PackedStringArray(Array(range(600)).map(func(i: int) -> String: return str(i))),
	}
	for label: String in samples:
		var value: Variant = samples[label]
		var enc := RSaveCodec.new()
		var dec := RSaveCodec.new()
		var bytes := enc.to_binary(value)
		var written := enc.value_count()
		ok(written > 0 and enc.error == RSaveError.Code.OK, "%s: encodes (%d values)" % [label, written])
		dec.from_binary(bytes)
		same(dec.value_count(), written, "%s: the binary form reads back as many values as it wrote" % label)
		var text := enc.to_json(value)
		same(enc.value_count(), written, "%s: the JSON form counts as many values as the binary form" % label)
		dec.from_json(text)
		same(dec.value_count(), written, "%s: the JSON form reads back as many values as it wrote" % label)


func test_hostile_json_fails_cleanly() -> void:
	var codec := RSaveCodec.new()
	var head := '{"ronin_save_json": 1, "real_width": 4, "value": '
	var cases := {
		"not JSON": "{{{",
		"JSON but not a document": "[1, 2]",
		"unknown version": '{"ronin_save_json": 2, "real_width": 4, "value": 1}',
		"unknown width": '{"ronin_save_json": 1, "real_width": 3, "value": 1}',
		"int as words": head + '{"int": "forty"}}',
		"int with a fraction": head + '{"int": 1.5}}',
		"int too large": head + '{"int": "99999999999999999999"}}',
		"float with wrong bits": head + '{"float": "0.5 (0x3ff0000000000000)"}}',
		"float with short bits": head + '{"float": "1.0 (0x3ff)"}}',
		"vector with 3 parts": head + '{"Vector2": [1, 2, 3]}}',
		"vector of words": head + '{"Vector2": ["a", "b"]}}',
		"Vector2i too large": head + '{"Vector2i": [1, 4294967296]}}',
		"bad base64": head + '{"PackedByteArray": "@@@@"}}',
		"base64 of a wrong length": head + '{"PackedInt32Array": "AAA="}}',
		"typed array with a wrong element": head + '{"Array[int]": [1, "two"]}}',
		"unknown typed array": head + '{"Array[Node]": []}}',
		"typed dictionary with a wrong value": head + '{"Dictionary[String, int]": {"a": "b"}}}',
		"pairs that are not pairs": head + '{"Dictionary": [[1]]}}',
		"repeated key in pairs": head + '{"Dictionary": [[1, 2], [1, 3]]}}',
		"StringName of a number": head + '{"StringName": 5}}',
		# A Godot String cannot hold U+0000; the engine's parser would print an error and change it.
		"escaped NUL": head + '"a\\u0000b"}',
		"escaped NUL after an escaped backslash": head + '"a\\\\\\u0000b"}',
	}
	for label: String in cases:
		var v: Variant = codec.from_json(cases[label])
		ok(codec.error != RSaveError.Code.OK and v == null, "%s is refused (got %s)" % [label, RSaveError.name_of(codec.error)])
	var plain: Variant = codec.from_json(head + '"a\\\\u0000b"}')
	ok(codec.error == RSaveError.Code.OK and plain is String and plain == "a\\u0000b", "an escaped backslash before u0000 is plain text")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var text := codec.to_json(_every_type())
	for i in 300:
		var chars := text.to_utf8_buffer()
		for j in rng.randi_range(1, 6):
			chars[rng.randi_range(0, chars.size() - 1)] = rng.randi_range(32, 126)
		var mutated: Variant = RSaveCodec.utf8_to_string(chars)
		if mutated is String:
			codec.from_json(mutated)
	note("JSON decoder: %d hand-made hostile documents refused, 300 mutated documents decoded or refused without an engine error" % cases.size())


func test_utf8_checks_match_the_engine_on_valid_text() -> void:
	var samples := ["", "plain", "Grüße", "東京", char(0x1F600), char(0xFEFF) + "bom", "mixed é 東 " + char(0x1F600)]
	for s: String in samples:
		var raw := s.to_utf8_buffer()
		ok(RSaveCodec.is_strict_utf8(raw), "valid UTF-8 accepted: " + s)
		same(RSaveCodec.utf8_to_string(raw), s, "decoded text of " + s)
