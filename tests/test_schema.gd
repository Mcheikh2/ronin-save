extends "res://tests/test_case.gd"
## Schemas: wrong types, ranges, sizes, unknown and missing keys, non-finite floats, custom checks.


func test_the_demo_state_matches_its_schema() -> void:
	var s := Expedition.sample_v3(300)
	var problems := Expedition.schema().validate(s)
	ok(problems.is_empty(), "a simulated state matches: %s" % str(problems))


func test_wrong_types_and_values_are_reported_with_paths() -> void:
	var schema := Expedition.schema()
	var cases := [
		["data.party.health", func(s: Dictionary) -> void: s["party"]["health"] = "full"],
		["data.party.health", func(s: Dictionary) -> void: s["party"]["health"] = 1],
		["data.party.health", func(s: Dictionary) -> void: s["party"]["health"] = 1.5],
		["data.party.health", func(s: Dictionary) -> void: s["party"]["health"] = NAN],
		["data.party.pos", func(s: Dictionary) -> void: s["party"]["pos"] = Vector2(1, 2)],
		["data.party.pos", func(s: Dictionary) -> void: s["party"]["pos"] = Vector2i(99, 2)],
		["data.party.name", func(s: Dictionary) -> void: s["party"]["name"] = ""],
		["data.party.mood", func(s: Dictionary) -> void: s["party"]["mood"] = "cheerful"],
		["data.party.banner", func(s: Dictionary) -> void: s["party"].erase("banner")],
		["data.inventory", func(s: Dictionary) -> void: s["inventory"] = []],
		["data.inventory.rope", func(s: Dictionary) -> void: s["inventory"] = {"rope": -1}],
		["data.inventory{key", func(s: Dictionary) -> void: s["inventory"] = {7: 1}],
		["data.journal[0]", func(s: Dictionary) -> void: s["journal"] = [42]],
		["data.explored", func(s: Dictionary) -> void: s["explored"] = PackedByteArray([0, 1])],
		["data.explored[", func(s: Dictionary) -> void: s["explored"] = _with_byte(s["explored"], 5, 9)],
		["data.clock.day", func(s: Dictionary) -> void: s["clock"]["day"] = 0],
		["data.map_size", func(s: Dictionary) -> void: s["map_size"] = Vector2i(10, 10)],
		["data", func(s: Dictionary) -> void: s.clear()],
	]
	for c: Array in cases:
		var s := Expedition.sample_v3(10)
		(c[1] as Callable).call(s)
		var problems := schema.validate(s)
		var found := false
		for p in problems:
			if p.begins_with(c[0]):
				found = true
		ok(found, "a problem at %s is reported: %s" % [c[0], str(problems)])


static func _with_byte(b: PackedByteArray, at: int, value: int) -> PackedByteArray:
	var out := b.duplicate()
	out[at] = value
	return out


func test_builders_cover_their_rules() -> void:
	var S := RSaveSchema
	ok(S.integer().validate(3).is_empty(), "an int is an int")
	ok(not S.integer().validate(3.0).is_empty(), "a float is not an int")
	ok(S.number().validate(3.0).is_empty() and S.number().validate(3).is_empty(), "number takes both")
	ok(not S.floating().validate(INF).is_empty(), "infinity is refused by default")
	ok(S.floating().allow_non_finite().validate(INF).is_empty(), "infinity can be allowed")
	ok(S.text().optional().is_optional, "optional marks the field")
	ok(S.dict({"a": S.integer().optional()}).validate({}).is_empty(), "an optional key may be missing")
	ok(not S.dict({"a": S.integer()}).validate({}).is_empty(), "a required key may not")
	ok(S.dict({"a": S.integer()}).allow_unknown_keys().validate({"a": 1, "b": 2}).is_empty(), "unknown keys can be allowed")
	ok(S.integer().nullable().validate(null).is_empty(), "nullable takes null")
	ok(not S.integer().validate(null).is_empty(), "null is refused by default")
	ok(S.one_of(["a", "b"]).validate("b").is_empty() and not S.one_of(["a", "b"]).validate("c").is_empty(), "one_of")
	ok(not S.one_of([1]).validate(1.0).is_empty(), "one_of compares types too")
	ok(S.array_of(S.integer()).size_between(1, 2).validate([1, 2]).is_empty(), "array size in range")
	ok(not S.array_of(S.integer()).size_between(1, 2).validate([1, 2, 3]).is_empty(), "array size over range")
	ok(not S.packed(TYPE_PACKED_FLOAT32_ARRAY).validate(PackedFloat32Array([1.0, NAN])).is_empty(), "NaN inside a packed array is refused")
	ok(not S.packed(TYPE_PACKED_INT32_ARRAY).between(0, 5).validate(PackedInt32Array([1, 6])).is_empty(), "packed element range")
	var even := S.integer().check(func(v: Variant) -> String: return "" if int(v) % 2 == 0 else "odd")
	ok(even.validate(4).is_empty() and even.validate(3) == PackedStringArray(["data: odd"]), "custom checks")
	var many := S.array_of(S.integer()).validate(["a", "b", "c", "d", "e"], 3)
	ok(many.size() == 3, "max_problems caps the report (%d)" % many.size())
