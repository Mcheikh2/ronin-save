extends "res://tests/test_case.gd"
## Importing a game's own save files (written before it used Ronin Save) once: RSaveStore.import_legacy
## reads the old file, hands its bytes to a decoder the game supplies, saves the result into a slot,
## reads that slot back and compares, and records the import in a ledger so that a second call does
## nothing. The old file is only ever read.
##
## import_legacy and the new codes are called and looked up by name, so this file also loads against
## Ronin Save 0.1.x, where every test fails because the importer does not exist.


static func _code(name: String) -> int:
	return int(RSaveError.Code.get(name, -1000))


## A store of the game after the update, in this test's folder.
func _store(sub: String = "store") -> RSaveStore:
	var s := RSaveStore.new(dir.path_join(sub))
	s.schema_version = 1
	s.game_version = "2.0"
	return s


## An old save as a game wrote it with JSON.stringify: {"day": 12, "gold": 340, "party": [...]}.
func _legacy(name: String, state: Dictionary) -> String:
	var path := dir.path_join("old").path_join(name)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	write(path, JSON.stringify(state).to_utf8_buffer())
	return path


## The game's decoder: the old JSON to the state the game saves now. JSON numbers come back as floats,
## so whole numbers are turned back into ints, as the game's own old loader did.
static func _decode(bytes: PackedByteArray, _path: String) -> Variant:
	var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if not parsed is Dictionary or not (parsed as Dictionary).has("day"):
		return "not a save of this game"
	var p: Dictionary = parsed
	var party: Array[String] = []
	for who in p.get("party", []):
		party.append(str(who))
	return {"day": int(p["day"]), "gold": int(p.get("gold", 0)), "party": party}


static func _import(store: RSaveStore, slot_id: String, path: String, decode: Callable, info: Dictionary = {}) -> RSaveResult:
	if not store.has_method("import_legacy"):
		var r := RSaveResult.new()
		r.error = -2000 # not -1000, the stand-in for a code this version lacks, so no check passes by accident
		r.detail = "RSaveStore has no import_legacy in this version"
		return r
	return store.call("import_legacy", slot_id, path, decode, info)


func test_a_legacy_file_is_imported_once_verified_and_left_untouched() -> void:
	var store := _store()
	var old := _legacy("save_1.json", {"day": 12, "gold": 340, "party": ["Ines", "Tomas"]})
	var bytes_before := read(old)
	var modified_before := FileAccess.get_modified_time(old)
	var want := {"day": 12, "gold": 340, "party": ["Ines", "Tomas"] as Array[String]}
	var info := {"title": "Day 12 (imported)", "playtime_sec": 3600.0, "extra": {"day": 12}}
	var r := _import(store, "slot-1", old, _decode, info)
	ok(r.ok, "imported (%s: %s)" % [r.error_name(), r.detail])
	ok(r.slot_id == "slot-1" and r.path == store.slot_path("slot-1"), "into slot-1 (%s, %s)" % [r.slot_id, r.path])
	ok(exact(r.data, want), "the result carries the data read back from the new slot: %s" % str(r.data))
	ok(read(old) == bytes_before and FileAccess.get_modified_time(old) == modified_before, "the old file was only read")
	var back := store.load_slot("slot-1")
	ok(back.ok and exact(back.data, want), "the slot loads the imported data")
	ok(back.meta != null and back.meta.title == "Day 12 (imported)" and back.meta.playtime_sec == 3600.0, "with the title and playtime given")
	ok(back.meta != null and back.meta.run_id.length() == 16, "and a run id of its own (%s)" % (back.meta.run_id if back.meta != null else "-"))
	var file_before := read(store.slot_path("slot-1"))
	var again := _import(store, "slot-1", old, _decode, info)
	code(again.error, _code("ALREADY_IMPORTED"), "a second call does nothing")
	ok(again.slot_id == "slot-1", "and names the slot it went to (%s)" % again.slot_id)
	ok(read(store.slot_path("slot-1")) == file_before and not FileAccess.file_exists(store.slot_path("slot-1") + ".bak"), "the slot was not written again")
	var other := _import(store, "slot-9", old, _decode, info)
	code(other.error, _code("ALREADY_IMPORTED"), "nor into another slot")
	ok(store.list_slots().size() == 1, "one slot in the list")
	ok(read(old) == bytes_before, "the old file is still as it was")


func test_an_import_never_overwrites_a_slot_in_use() -> void:
	var store := _store()
	store.save_slot("slot-1", {"day": 99, "gold": 1, "party": [] as Array[String]}, {"title": "Played after the update"})
	var kept := read(store.slot_path("slot-1"))
	var old := _legacy("save_1.json", {"day": 12, "gold": 340, "party": ["Ines"]})
	var r := _import(store, "slot-1", old, _decode)
	code(r.error, _code("SLOT_IN_USE"), "slot-1 already holds a save")
	ok(read(store.slot_path("slot-1")) == kept, "which is untouched")
	var elsewhere := _import(store, "imported-1", old, _decode)
	ok(elsewhere.ok and elsewhere.data["day"] == 12, "the same file imports into a free slot (%s)" % elsewhere.error_name())
	# A slot that only has a backup or an unfinished write is in use too.
	store.save_slot("slot-2", {"day": 1, "gold": 0, "party": [] as Array[String]})
	store.save_slot("slot-2", {"day": 2, "gold": 0, "party": [] as Array[String]})
	DirAccess.remove_absolute(store.slot_path("slot-2"))
	var old2 := _legacy("save_2.json", {"day": 30})
	code(_import(store, "slot-2", old2, _decode).error, _code("SLOT_IN_USE"), "a slot with only its backup left")


func test_a_legacy_file_the_decoder_refuses_changes_nothing() -> void:
	var store := _store()
	var old := _legacy("save_1.json", {"version": 1, "turns": 4})
	var r := _import(store, "slot-1", old, _decode)
	code(r.error, RSaveError.Code.DECODE_FAILED, "the decoder said no")
	ok(r.detail.contains("not a save of this game"), "its reason is in the detail: %s" % r.detail)
	var odd := _import(store, "slot-1", old, func(_b: PackedByteArray, _p: String) -> Variant: return 42)
	code(odd.error, RSaveError.Code.DECODE_FAILED, "a decoder that returns something else than a Dictionary or a String")
	var unsavable := _import(store, "slot-1", old, func(_b: PackedByteArray, _p: String) -> Variant: return {"node": Node2D})
	code(unsavable.error, RSaveError.Code.UNSUPPORTED_TYPE, "data that cannot be saved")
	store.schema = RSaveSchema.dict({"day": RSaveSchema.integer(), "gold": RSaveSchema.integer(), "party": RSaveSchema.array_of(RSaveSchema.text())})
	var wrong := _import(store, "slot-1", old, func(_b: PackedByteArray, _p: String) -> Variant: return {"day": "twelve", "gold": 0, "party": [] as Array[String]})
	code(wrong.error, RSaveError.Code.SCHEMA_MISMATCH, "data that breaks the schema")
	ok(files_in(store.slots_dir()).is_empty(), "no slot was written by any of them")
	ok(not FileAccess.file_exists(store.root.path_join("legacy_imports.json")), "and no import was recorded")
	var fixed := _import(store, "slot-1", _legacy("save_2.json", {"day": 3, "gold": 5, "party": ["A"]}), _decode)
	ok(fixed.ok, "a good file imports afterwards (%s: %s)" % [fixed.error_name(), fixed.detail])


func test_an_import_that_does_not_read_back_is_removed() -> void:
	# With validate_on_save off, a save that breaks the schema is written, and the check on reading it
	# back fails: the importer removes what it wrote and records nothing, so the game can fix its decoder.
	var store := _store()
	store.validate_on_save = false
	store.schema = RSaveSchema.dict({"day": RSaveSchema.integer(), "gold": RSaveSchema.integer(), "party": RSaveSchema.array_of(RSaveSchema.text())})
	var old := _legacy("save_1.json", {"day": 12})
	var r := _import(store, "slot-1", old, func(_b: PackedByteArray, _p: String) -> Variant: return {"day": "twelve", "gold": 0, "party": [] as Array[String]})
	code(r.error, RSaveError.Code.SCHEMA_MISMATCH, "the read-back failed its schema check")
	ok(r.detail.contains("read back"), "the detail says where: %s" % r.detail)
	ok(files_in(store.slots_dir()).is_empty(), "the slot's files were removed (%s)" % ", ".join(files_in(store.slots_dir())))
	ok(not FileAccess.file_exists(store.root.path_join("legacy_imports.json")), "nothing was recorded")
	ok(read(old) == JSON.stringify({"day": 12}).to_utf8_buffer(), "the old file is untouched")


func test_a_legacy_file_can_go_to_the_autosave_ring() -> void:
	var store := _store()
	store.run_id = "run-now"
	var old := _legacy("continue.json", {"day": 40, "gold": 2, "party": ["Ines"]})
	var r := _import(store, "autosave", old, _decode, {"run_id": "run-old"})
	ok(r.ok and r.slot_id == "autosave-0", "imported as the first autosave (%s, %s)" % [r.error_name(), r.slot_id])
	var cont := store.load_autosave()
	ok(cont.ok and cont.data["day"] == 40 and cont.meta.run_id == "run-old", "load_autosave continues from it, with the run id given")
	ok(store.run_id == "run-now", "the store's own run id is unchanged")
	code(_import(store, "autosave", _legacy("continue2.json", {"day": 41}), _decode).error, _code("SLOT_IN_USE"), "a ring that holds an autosave is in use")


func test_missing_or_oversized_files_and_bad_arguments() -> void:
	var store := _store()
	code(_import(store, "slot-1", dir.path_join("old/none.json"), _decode).error, RSaveError.Code.NOT_FOUND, "no old file")
	var old := _legacy("save_1.json", {"day": 12, "gold": 340, "party": ["Ines"]})
	store.limits.max_file_bytes = 10
	var big := _import(store, "slot-1", old, _decode)
	code(big.error, _code("OVER_LIMITS"), "an old file over max_file_bytes is not read")
	ok(big.get("over_limit") == "max_file_bytes", "and the limit is named (%s)" % big.get("over_limit"))
	store.limits = RSaveLimits.new()
	code(_import(store, "con", old, _decode).error, RSaveError.Code.INVALID_SLOT, "a device name")
	code(_import(store, "autosave-1", old, _decode).error, RSaveError.Code.INVALID_SLOT, "one entry of the ring")
	code(_import(store, "slot-1", old, Callable()).error, RSaveError.Code.INVALID_ARGUMENT, "no decoder")
	ok(files_in(store.slots_dir()).is_empty() and read(old) == JSON.stringify({"day": 12, "gold": 340, "party": ["Ines"]}).to_utf8_buffer(), "nothing written, nothing changed")


func test_a_legacy_file_changed_since_its_import_is_not_imported_over_the_slot() -> void:
	var store := _store()
	var old := _legacy("save_1.json", {"day": 12, "gold": 340, "party": ["Ines"]})
	ok(_import(store, "slot-1", old, _decode).ok, "first import")
	var first := read(store.slot_path("slot-1"))
	# The player ran the old build once more and it saved again.
	write(old, JSON.stringify({"day": 13, "gold": 350, "party": ["Ines"]}).to_utf8_buffer())
	var r := _import(store, "slot-1", old, _decode)
	code(r.error, _code("SLOT_IN_USE"), "the changed file is not written over the first import")
	ok(read(store.slot_path("slot-1")) == first, "slot-1 holds the first import")
	ok(_import(store, "slot-1-later", old, _decode).ok, "the game can import the newer file into another slot")


func test_the_ledger_survives_damage() -> void:
	var store := _store()
	var a := _legacy("a.json", {"day": 1, "gold": 0, "party": []})
	var b := _legacy("b.json", {"day": 2, "gold": 0, "party": []})
	ok(_import(store, "a", a, _decode).ok and _import(store, "b", b, _decode).ok, "two imports")
	var ledger := store.root.path_join("legacy_imports.json")
	if not ok(FileAccess.file_exists(ledger) and FileAccess.file_exists(ledger + ".bak"), "the ledger and its backup"):
		return
	write(ledger, flip(read(ledger), 40))
	code(_import(store, "a", a, _decode).error, _code("ALREADY_IMPORTED"), "a damaged ledger falls back to its backup")
	write(ledger, "garbage".to_utf8_buffer())
	write(ledger + ".bak", "more garbage".to_utf8_buffer())
	var r := _import(store, "b", b, _decode)
	code(r.error, _code("SLOT_IN_USE"), "with both copies unreadable, the slot in use still stops a second import")
	ok(store.load_slot("b").ok, "slot b is intact")


func test_older_legacy_data_runs_through_the_game_migrations() -> void:
	# A decoder may return data in an older schema version (info.schema_version): the store's migrations
	# bring it to the current version before it is saved.
	var store := _store()
	store.schema_version = 2
	store.migrations.add(1, "gold -> coins", func(d: Dictionary) -> Variant:
		d["coins"] = d["gold"]
		d.erase("gold")
		return d)
	var old := _legacy("save_1.json", {"day": 12, "gold": 340, "party": ["Ines"]})
	var info := {"schema_version": 1}
	var r := _import(store, "slot-1", old, _decode, info)
	ok(r.ok and r.data.get("coins") == 340 and not r.data.has("gold"), "migrated before saving (%s: %s)" % [r.error_name(), r.data])
	ok(store.slot_info("slot-1").schema_version == 2, "saved at the current schema version")
	ok(r.migrated_from == 1, "migrated_from says so (%d)" % r.migrated_from)


func test_two_imports_get_different_run_ids() -> void:
	var store := _store()
	ok(_import(store, "a", _legacy("a.json", {"day": 1}), _decode).ok and _import(store, "b", _legacy("b.json", {"day": 2}), _decode).ok, "two imports")
	var ma := store.slot_info("a").meta
	var mb := store.slot_info("b").meta
	var ra := ma.run_id if ma != null else ""
	var rb := mb.run_id if mb != null else ""
	ok(ra != "" and rb != "" and ra != rb, "each imported save is its own playthrough (%s, %s)" % [ra, rb])
