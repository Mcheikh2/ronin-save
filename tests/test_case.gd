extends RefCounted
## Base of the test suites: checks that record a failure and carry on, a fresh folder per test, and
## helpers the suites share. Every test_* method runs on a new instance.

const Expedition := preload("res://demo/expedition.gd")
const FIXTURES := "res://tests/fixtures/"
const TEST_ROOT := "user://ronin_save_tests"

var failures := PackedStringArray()
var notes := PackedStringArray()
## Engine errors this test provokes on purpose; more than this fails the test.
var allowed_engine_errors: int = 0
## A fresh, empty folder for this test (under user://ronin_save_tests/).
var dir: String = ""


func ok(condition: bool, what: String) -> bool:
	if not condition:
		failures.append(what)
	return condition


## Exact equality: same type, same typed-container types, same key order, same bits of every float.
func same(got: Variant, want: Variant, what: String) -> bool:
	var where := first_difference(got, want, "data")
	if where == "":
		return true
	failures.append("%s: first difference at %s (got %s, want %s)" % [what, where, RSaveDiff.preview(got, 60), RSaveDiff.preview(want, 60)])
	return false


func code(got: int, want: int, what: String) -> bool:
	if got == want:
		return true
	failures.append("%s: got %s, want %s" % [what, RSaveError.name_of(got), RSaveError.name_of(want)])
	return false


func note(text: String) -> void:
	notes.append(text)


## Exact equality, written independently of the library: same types, same element and key types of
## typed containers, same dictionary order, and the same bits of every float (leaf values are compared
## through the engine's var_to_bytes, raw packed bytes, or string equality).
static func exact(a: Variant, b: Variant) -> bool:
	return first_difference(a, b, "data") == ""


## The path of the first difference between two values, or "" when they are exactly equal.
static func first_difference(a: Variant, b: Variant, path: String) -> String:
	var t := typeof(a)
	if t != typeof(b):
		return "%s (type %s vs %s)" % [path, type_string(t), type_string(typeof(b))]
	match t:
		TYPE_NIL:
			return ""
		TYPE_ARRAY:
			var x: Array = a
			var y: Array = b
			if x.is_typed() != y.is_typed() or x.get_typed_builtin() != y.get_typed_builtin():
				return path + " (array element type)"
			if x.size() != y.size():
				return "%s (size %d vs %d)" % [path, x.size(), y.size()]
			for i in x.size():
				var d := first_difference(x[i], y[i], "%s[%d]" % [path, i])
				if d != "":
					return d
			return ""
		TYPE_DICTIONARY:
			var x: Dictionary = a
			var y: Dictionary = b
			if x.is_typed() != y.is_typed() or x.get_typed_key_builtin() != y.get_typed_key_builtin() \
					or x.get_typed_value_builtin() != y.get_typed_value_builtin():
				return path + " (dictionary key or value type)"
			if x.size() != y.size():
				return "%s (size %d vs %d)" % [path, x.size(), y.size()]
			var kx := x.keys()
			var ky := y.keys()
			for i in kx.size():
				var dk := first_difference(kx[i], ky[i], "%s{key %d}" % [path, i])
				if dk != "":
					return dk
				var dv := first_difference(x[kx[i]], y[ky[i]], "%s[%s]" % [path, str(kx[i])])
				if dv != "":
					return dv
			return ""
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_BYTE_ARRAY:
			# var_to_bytes pads strings with bytes it does not always clear, so compare these directly.
			return "" if a == b and str(a) == str(b) else path
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, \
				TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_VECTOR4_ARRAY:
			return "" if a.to_byte_array() == b.to_byte_array() else path
	return "" if var_to_bytes(a) == var_to_bytes(b) else path


## A store in this test's folder, set up as the demo game (schema 3, its migrations and schema).
func make_store(version: int = Expedition.VERSION, sub: String = "store") -> RSaveStore:
	var s := RSaveStore.new(dir.path_join(sub))
	s.schema_version = version
	s.game_version = "test-%d" % version
	s.migrations = Expedition.migrations()
	s.schema = Expedition.schema() if version == Expedition.VERSION else null
	s.run_id = "run-test"
	return s


static func read(path: String) -> PackedByteArray:
	if not FileAccess.file_exists(path):
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(path)


static func write(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


static func flip(bytes: PackedByteArray, bit: int) -> PackedByteArray:
	var out := bytes.duplicate()
	out[bit >> 3] ^= 1 << (bit & 7)
	return out


static func fixture(file: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(FIXTURES + file)


static func golden(file: String) -> Variant:
	return RSaveCodec.new().from_json(FileAccess.get_file_as_string(FIXTURES + file))


static func files_in(path: String) -> PackedStringArray:
	var d := DirAccess.open(path)
	return d.get_files() if d != null else PackedStringArray()


## Delete a folder of test files. Refuses anything outside user://ronin_save_tests.
static func wipe(path: String) -> void:
	if not path.begins_with(TEST_ROOT):
		return
	var d := DirAccess.open(path)
	if d == null:
		return
	d.include_hidden = true
	for sub in d.get_directories():
		wipe(path.path_join(sub))
	for f in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)


## A valid file of the demo game (schema 3) built in memory: [bytes, data].
func sample_file(steps: int = 40, encoding: int = RSaveContainer.Encoding.BINARY,
		compression: int = RSaveContainer.Compression.ZSTD, with_thumbnail: bool = false) -> Array:
	var data := Expedition.sample_v3(steps)
	var codec := RSaveCodec.new()
	var meta := RSaveMeta.new()
	meta.title = "Sample"
	meta.schema_version = Expedition.VERSION
	meta.run_id = "run-test"
	meta.saved_unix = 1797000000.0
	meta.created_unix = 1797000000.0
	var raw := codec.to_json(data).to_utf8_buffer() if encoding == RSaveContainer.Encoding.JSON else codec.to_binary(data)
	var png := RSaveThumbnail.encode(Expedition.render_image(data)) if with_thumbnail else PackedByteArray()
	return [RSaveContainer.pack(Expedition.VERSION, encoding, compression, codec.to_binary(meta.to_dict()), png, raw), data]
