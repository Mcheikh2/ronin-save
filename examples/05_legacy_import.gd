## Example 5: a game that saved to its own JSON file before it used Ronin Save moves that file into a
## slot, once. The game supplies the decoder (its old reader); the store saves what it returns, reads
## the slot back and compares it, records the import in a ledger, and never changes the old file.
##   bash "$GODOT_ISO" --headless --path . -s res://examples/05_legacy_import.gd
extends SceneTree

const Util := preload("res://examples/example_util.gd")
const DIR := "user://examples/legacy"


## The game's old reader: the file's bytes in, the state as the game saves it now out, or a String
## that says why the file cannot be used. It prints nothing for a bad file (RSaveCodec.utf8_to_string
## and JSON.new().parse report instead of printing), and JSON gives every number as a float, so the
## decoder turns the counts back into ints.
static func decode_old_save(bytes: PackedByteArray, path: String) -> Variant:
	var text: Variant = RSaveCodec.utf8_to_string(bytes)
	if text == null:
		return "%s is not UTF-8 text" % path.get_file()
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return "%s is not a JSON object" % path.get_file()
	var doc: Dictionary = json.data
	if not doc.has("gold") or not doc.has("level") or not doc.get("seen", []) is Array:
		return "%s is not a save of this game" % path.get_file()
	var seen: Array[int] = []
	for v in doc.get("seen", []):
		seen.append(int(v))
	return {"gold": int(doc["gold"]), "level": str(doc["level"]), "seen": seen}


func _initialize() -> void:
	Util.clear(DIR)
	DirAccess.make_dir_recursive_absolute(DIR.path_join("old"))
	var old_path := DIR.path_join("old/savegame.json")
	var f := FileAccess.open(old_path, FileAccess.WRITE)
	f.store_string("{\"gold\": 120, \"level\": \"harbour\", \"seen\": [1, 2, 5]}")
	f.close()
	var old_sha := FileAccess.get_sha256(old_path)

	var store := RSaveStore.new(DIR.path_join("saves"))
	store.schema_version = 1
	store.game_version = "2.0.0"

	var r := store.import_legacy("slot-1", old_path, decode_old_save, {"title": "Imported from savegame.json"})
	print("import: %s, slot %s, detail \"%s\"" % [r.error_name(), r.slot_id, r.detail])
	print("the slot holds what the decoder returned: %s" % JSON.stringify(r.data))
	print("old file unchanged: %s" % (FileAccess.get_sha256(old_path) == old_sha))

	var again := store.import_legacy("slot-1", old_path, decode_old_save)
	print("second import: %s (\"%s\"); tell the player nothing, the save is in %s" % [again.error_name(), again.detail, again.slot_id])

	var loaded := store.load_slot("slot-1")
	print("load_slot: %s, gold %d, title \"%s\"" % [loaded.error_name(), loaded.data["gold"], loaded.meta.title])
	for path in store.legacy_imports():
		var entry: Dictionary = store.legacy_imports()[path]
		print("ledger: %s -> %s, %d bytes, sha256 %s..." % [str(path).get_file(), entry["slot"], entry["bytes"], str(entry["sha256"]).left(12)])

	# A file the decoder refuses: nothing is written, the old file stays where it is.
	var junk_path := DIR.path_join("old/notes.json")
	f = FileAccess.open(junk_path, FileAccess.WRITE)
	f.store_string("[\"not a save\"]")
	f.close()
	var refused := store.import_legacy("slot-2", junk_path, decode_old_save)
	print("refused: %s (\"%s\"); slot-2 exists: %s" % [refused.error_name(), refused.detail, FileAccess.file_exists(store.slot_path("slot-2"))])
	quit(0)
