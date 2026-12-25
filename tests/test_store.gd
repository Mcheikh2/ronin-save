extends "res://tests/test_case.gd"
## Slots, metadata, autosaves, listing, copying, deleting, recovery, quarantine, JSON export and
## import, and a loaded game that continues exactly as the original.


func test_slot_ids_are_checked_and_case_insensitive() -> void:
	for good in ["slot-1", "Chapter 3: no", "Ines Vale's map", "東京", "a", "x".repeat(64)]:
		var n := RSaveSlotNames.normalize(good)
		if good.contains(":"):
			ok(n == "", "a colon is refused: " + good)
		else:
			ok(n == good.to_lower(), "allowed: " + good)
	for bad in ["", " lead", "trail ", ".hidden", "end.", "a/b", "a\\b", "what?", "star*", "con", "NUL", "com1.txt",
			"x".repeat(65), "tab\there", "a|b", "<a>", "\"q\""]:
		ok(RSaveSlotNames.normalize(bad) == "", "refused: " + bad.c_escape())
	ok(not RSaveSlotNames.is_valid("autosave-1") and not RSaveSlotNames.is_valid("AutoSave"), "the autosave prefix is reserved")
	ok(RSaveSlotNames.is_valid(RSaveSlotNames.from_title("Chapter 3: Lanterns / Final?")), "from_title makes a valid id")
	ok(RSaveSlotNames.from_title("autosave") == "save-autosave", "from_title steers clear of the reserved prefix")
	ok(RSaveSlotNames.from_title("") == "save", "from_title of nothing")
	# A device name before a dot is still a device name on Windows: the mark goes after the name.
	for title: String in ["con", "CON.txt", "nul.anything", "Aux.save", "com1.x", "lpt9.chapter.two"]:
		var made := RSaveSlotNames.from_title(title)
		ok(RSaveSlotNames.is_valid(made), "from_title of a device name makes a valid id: %s -> %s" % [title, made])
	ok(RSaveSlotNames.from_title("CON.txt") == "CON-save.txt", "from_title marks the device name itself")
	var store := make_store()
	store.save_slot("Harbour", Expedition.sample_v3(3))
	ok(store.load_slot("HARBOUR").ok, "ids are case-insensitive")
	code(store.save_slot("autosave-0", {}).error, RSaveError.Code.INVALID_SLOT, "a manual save cannot take an autosave id")
	code(store.save_slot("../escape", {}).error, RSaveError.Code.INVALID_SLOT, "no path tricks")
	code(store.load_slot("con").error, RSaveError.Code.INVALID_SLOT, "device names")


func test_every_reserved_windows_name_is_refused() -> void:
	# Microsoft's list of reserved file names also has COM0, LPT0 and the superscript digits (COM¹, LPT³),
	# and Windows 10 takes a device name followed by spaces before the extension ("con .txt") as the
	# device. Godot 4.5 itself refuses to open com0 and lpt0 on Windows (probe, VERIFICATION.md).
	for bad in ["com0", "LPT0", "com0.save", "com¹", "COM²", "com³", "lpt¹", "LPT²", "lpt³.x", "con .txt",
			"nul  .save", "Aux .x", "com1 .x", "lpt0 .x", "prn ."]:
		ok(RSaveSlotNames.normalize(bad) == "", "refused: \"%s\"" % bad)
	for fine in ["com10", "com", "lpt", "console", "con-save", "com1x", "nulled", "lpt⁴", "con_", "auxiliary.save"]:
		ok(RSaveSlotNames.normalize(fine) == fine.to_lower(), "still allowed: \"%s\"" % fine)
	for title: String in ["COM0", "lpt0.chapter", "com¹", "LPT³.x", "con .txt", "nul  .save"]:
		var made := RSaveSlotNames.from_title(title)
		ok(RSaveSlotNames.is_valid(made), "from_title makes a valid id: \"%s\" -> \"%s\"" % [title, made])
	ok(RSaveSlotNames.from_title("COM0") == "COM0-save" and RSaveSlotNames.from_title("con .txt") == "con-save .txt",
		"from_title marks the device word itself (%s, %s)" % [RSaveSlotNames.from_title("COM0"), RSaveSlotNames.from_title("con .txt")])
	var store := make_store()
	code(store.save_slot("com0", {"n": 1}).error, RSaveError.Code.INVALID_SLOT, "a save to com0 is refused by its name, before the disk is touched")
	code(store.save_slot("lpt0", {"n": 1}).error, RSaveError.Code.INVALID_SLOT, "a save to lpt0 too")


func test_a_save_file_locked_for_a_moment_is_read_again_not_replaced_by_its_backup() -> void:
	# A virus scanner or a cloud sync client can hold a save file open for a moment. The load must wait
	# and read it again (read_retries), not fall back to the older backup as if the file were damaged.
	if OS.get_name() != "Windows":
		note("skipped: the lock is taken with a Windows sharing mode (FileShare.None) through PowerShell")
		return
	var store := make_store()
	var older := Expedition.sample_v3(3)
	var newer := Expedition.sample_v3(6)
	store.save_slot("slot", older)
	store.save_slot("slot", newer)
	var path := store.slot_path("slot")
	var held := _hold_locked(path, 1500)
	if held < 0:
		return
	store.set("read_retries", 40)
	store.set("read_retry_delay_msec", 100)
	var r := store.load_slot("slot")
	ok(r.ok and r.recovered_from == "" and exact(r.data, newer), "the newest save was read once the lock was gone (%s, recovered from \"%s\")" % [r.error_name(), r.recovered_from])
	ok(r.quarantined.is_empty(), "nothing was quarantined")
	note("a save file held locked by another process: load_slot waited %.0f ms and read it (%s)" % [r.elapsed_usec / 1000.0, r.attempts[0]["detail"]])
	_wait_for(held)
	# With retries switched off, the same lock gives the old behaviour: the backup is loaded and says so.
	held = _hold_locked(path, 1500)
	if held < 0:
		return
	store.set("read_retries", 0)
	var direct := store.load_slot("slot")
	ok(direct.ok and direct.recovered_from == "backup" and exact(direct.data, older), "read_retries = 0 falls back at once (%s)" % direct.recovered_from)
	ok(int(direct.attempts[0]["error"]) == RSaveError.Code.IO_ERROR, "the slot's file failed with IO_ERROR (%s)" % str(direct.attempts[0]))
	_wait_for(held)
	var after := store.load_slot("slot")
	ok(after.ok and after.recovered_from == "" and exact(after.data, newer), "once the lock is gone the slot's own file loads, untouched")


## Start a PowerShell process that holds path open with no sharing for msec milliseconds, and wait until
## a read is refused. Returns the process id, or -1 (and fails the test) when the lock was never seen.
func _hold_locked(path: String, msec: int) -> int:
	var os_path := ProjectSettings.globalize_path(path).replace("'", "''")
	var script := "$f = [System.IO.File]::Open('%s', 'Open', 'Read', 'None'); Start-Sleep -Milliseconds %d; $f.Close()" % [os_path, msec]
	var pid := OS.create_process("powershell.exe", ["-NoProfile", "-NonInteractive", "-Command", script])
	if pid <= 0:
		ok(false, "could not start powershell.exe")
		return -1
	var deadline := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			return pid
		f.close()
		OS.delay_msec(10)
	ok(false, "the file was never locked (PowerShell took more than 15 s)")
	_wait_for(pid)
	return -1


## Wait for a process started by this test to end (it ends by itself); stop it after 15 s.
static func _wait_for(pid: int) -> void:
	var deadline := Time.get_ticks_msec() + 15000
	while OS.is_process_running(pid) and Time.get_ticks_msec() < deadline:
		OS.delay_msec(20)
	if OS.is_process_running(pid):
		OS.kill(pid)


func test_metadata_is_recorded_and_kept() -> void:
	var store := make_store()
	var img := Expedition.render_image(Expedition.sample_v3(30))
	var first := store.save_slot("one", Expedition.sample_v3(30), {"title": "Harbour, day 2", "playtime_sec": 754.25,
		"thumbnail": img, "extra": {"location": "Harbour", "day": 2}})
	code(first.error, RSaveError.Code.OK, "first save")
	var r := store.load_slot("one")
	ok(r.meta.title == "Harbour, day 2", "title")
	ok(r.meta.playtime_sec == 754.25 and r.meta.playtime_text() == "0:12:34", "playtime %s" % r.meta.playtime_text())
	ok(r.meta.game_version == "test-3" and r.meta.schema_version == 3, "versions")
	ok(r.meta.kind == RSaveMeta.KIND_MANUAL and r.meta.save_count == 1, "kind and count")
	ok(r.meta.run_id == "run-test", "run id")
	same(r.meta.extra, {"location": "Harbour", "day": 2}, "extra summary")
	ok(absf(r.meta.saved_unix - Time.get_unix_time_from_system()) < 60.0, "saved time is now")
	var info := store.slot_info("one")
	ok(RSaveThumbnail.decode(info.thumbnail) != null, "the thumbnail is listed and decodes")
	var created := r.meta.created_unix
	OS.delay_msec(20)
	store.save_slot("one", Expedition.sample_v3(31), {"title": "Harbour, day 3", "playtime_sec": 800.0})
	var again := store.load_slot("one")
	ok(again.meta.created_unix == created, "the creation time is kept across saves")
	ok(again.meta.saved_unix > created, "the save time moves")
	ok(again.meta.save_count == 2, "the save count grows (%d)" % again.meta.save_count)
	ok(store.slot_info("one").thumbnail.is_empty(), "a save without a thumbnail lists none")
	for bad_thumb: Variant in ["picture".to_utf8_buffer(), PackedByteArray([0x89, 0x50, 0x4E, 0x47])]:
		code(store.save_slot("one", Expedition.sample_v3(3), {"thumbnail": bad_thumb}).error, RSaveError.Code.INVALID_ARGUMENT, "a thumbnail that is not a PNG")
	code(store.save_slot("one", Expedition.sample_v3(3), {"extra": {"bad": Node}}).error, RSaveError.Code.INVALID_ARGUMENT, "metadata that cannot be saved")
	ok(store.load_slot("one").meta.title == "Harbour, day 3", "refused saves left the slot alone")


func test_data_that_breaks_the_schema_or_cannot_be_saved_is_refused() -> void:
	var store := make_store()
	store.save_slot("slot", Expedition.sample_v3(10))
	var before := read(store.slot_path("slot"))
	var bad := Expedition.sample_v3(10)
	bad["party"]["health"] = "full"
	var r := store.save_slot("slot", bad)
	code(r.error, RSaveError.Code.SCHEMA_MISMATCH, "wrong type refused at save time")
	ok(r.detail.contains("data.party.health"), "with the path: " + r.detail)
	var node := Node.new()
	var with_node := Expedition.sample_v3(10)
	with_node["party"]["leader"] = node
	store.validate_on_save = false
	code(store.save_slot("slot", with_node).error, RSaveError.Code.UNSUPPORTED_TYPE, "an Object is refused even without the schema")
	node.free()
	ok(read(store.slot_path("slot")) == before, "the slot's file is untouched by refused saves")


func test_a_save_that_a_load_would_refuse_is_never_written() -> void:
	# The limits of a load also apply when saving, so a game can never write a save that the same store
	# then refuses to read.
	var store := make_store()
	store.schema = null
	store.save_slot("slot", {"items": [1, 2, 3]})
	var before := read(store.slot_path("slot"))
	store.limits.max_values = 1000
	var many: Array = []
	many.resize(2000)
	for encoding in [RSaveContainer.Encoding.BINARY, RSaveContainer.Encoding.JSON]:
		store.encoding = encoding
		var r := store.save_slot("slot", {"items": many})
		code(r.error, RSaveError.Code.TOO_LARGE, "%s: 2,000 values over a limit of 1,000" % RSaveContainer.encoding_name(encoding))
	var names := PackedStringArray()
	names.resize(1500)
	store.encoding = RSaveContainer.Encoding.BINARY
	code(store.save_slot("slot", {"names": names}).error, RSaveError.Code.TOO_LARGE, "each string of a PackedStringArray counts")
	# The JSON form is also bounded by its commas and brackets, which a load counts before parsing:
	# 300 Vector2i are about 300 values but about 1,200 commas and brackets.
	var cells: Array = []
	for i in 300:
		cells.append(Vector2i(i, i))
	store.encoding = RSaveContainer.Encoding.JSON
	code(store.save_slot("slot", {"cells": cells}).error, RSaveError.Code.TOO_LARGE, "the JSON form's commas and brackets are counted too")
	ok(read(store.slot_path("slot")) == before, "the slot's file is untouched by refused saves")
	store.limits.max_depth = 4
	store.encoding = RSaveContainer.Encoding.BINARY
	code(store.save_slot("slot", {"a": {"b": {"c": {"d": {"e": 1}}}}}).error, RSaveError.Code.TOO_DEEP, "nesting over max_depth")
	# Data under the limits saves and loads back in both forms.
	store.limits.max_depth = 64
	var fits: Array = []
	fits.resize(900)
	for encoding in [RSaveContainer.Encoding.BINARY, RSaveContainer.Encoding.JSON]:
		store.encoding = encoding
		var saved := store.save_slot("fits-%d" % encoding, {"items": fits})
		var back := store.load_slot("fits-%d" % encoding)
		ok(saved.ok and back.ok and exact(back.data, {"items": fits}), "%s: 900 values save and load under a limit of 1,000" % RSaveContainer.encoding_name(encoding))


func test_autosaves_rotate_and_never_touch_manual_slots() -> void:
	var store := make_store()
	store.autosave_count = 3
	store.save_slot("manual", Expedition.sample_v3(5), {"title": "keep me"})
	var manual_bytes := read(store.slot_path("manual"))
	var seen := []
	for i in 7:
		var s := Expedition.sample_v3(5)
		s["clock"]["day"] = 100 + i
		var r := store.autosave(s, {"title": "Autosave %d" % i})
		code(r.error, RSaveError.Code.OK, "autosave %d" % i)
		ok(r.meta.sequence == i + 1, "sequence %d" % r.meta.sequence)
		seen.append(r.slot_id)
	same(seen, ["autosave-0", "autosave-1", "autosave-2", "autosave-0", "autosave-1", "autosave-2", "autosave-0"], "the ring order")
	ok(read(store.slot_path("manual")) == manual_bytes, "the manual slot is byte for byte untouched")
	var newest := store.load_autosave()
	ok(newest.ok and int(newest.data["clock"]["day"]) == 106, "load_autosave gives the newest (day %d)" % int(newest.data["clock"]["day"]))
	ok(newest.recovered_from == "", "from the newest file itself")
	var files := files_in(store.autosave_dir())
	ok(files.size() <= 6, "at most a file and a backup per ring entry (%s)" % str(files))
	# A damaged newest autosave: load_autosave falls back to the next newest; the next autosave goes to
	# the damaged entry first.
	var p := store.slot_path("autosave-0")
	var ab := read(p)
	write(p, flip(ab, (ab.size() - 4) * 8))
	var fallback := store.load_autosave()
	ok(fallback.ok and int(fallback.data["clock"]["day"]) == 105, "fell back to day 105 (got %d)" % (int(fallback.data["clock"]["day"]) if fallback.ok else -1))
	ok(fallback.recovered_from == "autosave-2", "from autosave-2 (%s)" % fallback.recovered_from)
	var next := store.autosave(Expedition.sample_v3(5))
	ok(next.slot_id == "autosave-0", "the damaged entry is replaced first (%s)" % next.slot_id)
	ok(next.quarantined.size() == 1, "and the damaged file was moved to the quarantine")


func test_list_sort_copy_and_delete() -> void:
	var store := make_store()
	var titles := {"b-slot": ["Bravo", 300.0], "a-slot": ["alpha", 100.0], "c-slot": ["Charlie", 200.0]}
	for id: String in titles:
		store.save_slot(id, Expedition.sample_v3(4), {"title": titles[id][0], "playtime_sec": titles[id][1]})
		OS.delay_msec(15)
	store.autosave(Expedition.sample_v3(4))
	var ids := func(list: Array[RSaveSlotInfo]) -> Array:
		var out := []
		for e in list:
			out.append(e.slot_id)
		return out
	same(ids.call(store.list_slots(RSaveStore.Sort.SAVED_NEWEST)), ["autosave-0", "c-slot", "a-slot", "b-slot"], "newest first")
	same(ids.call(store.list_slots(RSaveStore.Sort.SAVED_OLDEST, false)), ["b-slot", "a-slot", "c-slot"], "oldest first, no autosaves")
	same(ids.call(store.list_slots(RSaveStore.Sort.TITLE, false)), ["a-slot", "b-slot", "c-slot"], "by title, case-insensitive")
	same(ids.call(store.list_slots(RSaveStore.Sort.PLAYTIME, false)), ["b-slot", "c-slot", "a-slot"], "longest playtime first")
	same(ids.call(store.list_slots(RSaveStore.Sort.SLOT_ID, false)), ["a-slot", "b-slot", "c-slot"], "by id")
	for e in store.list_slots():
		ok(e.status == RSaveSlotInfo.Status.OK and e.meta != null, "%s lists as OK with metadata" % e.slot_id)
	# Saving a slot again moves its save time, not its creation time.
	OS.delay_msec(15)
	store.save_slot("b-slot", Expedition.sample_v3(5), {"title": "Bravo", "playtime_sec": 300.0})
	same(ids.call(store.list_slots(RSaveStore.Sort.SAVED_NEWEST, false)), ["b-slot", "c-slot", "a-slot"], "a slot saved again is the newest saved")
	same(ids.call(store.list_slots(RSaveStore.Sort.CREATED_NEWEST, false)), ["c-slot", "a-slot", "b-slot"], "newest created first")
	var c := store.copy_slot("a-slot", "d-slot")
	code(c.error, RSaveError.Code.OK, "copy")
	var copy := store.load_slot("d-slot")
	same(copy.data, store.load_slot("a-slot").data, "the copy holds the same data")
	ok(copy.meta.title == "alpha (copy)", "the copy is titled (copy): " + copy.meta.title)
	ok(store.slot_info("d-slot").payload_sha256 == store.slot_info("a-slot").payload_sha256, "the payload is copied byte for byte")
	code(store.copy_slot("a-slot", "a-slot").error, RSaveError.Code.INVALID_ARGUMENT, "copy onto itself")
	code(store.copy_slot("missing", "e-slot").error, RSaveError.Code.NOT_FOUND, "copy of nothing")
	code(store.copy_slot("autosave-0", "from-auto", "Kept autosave").error, RSaveError.Code.OK, "an autosave can be kept as a manual slot")
	ok(store.load_slot("from-auto").meta.kind == RSaveMeta.KIND_MANUAL, "the kept autosave is a manual slot")
	store.save_slot("a-slot", Expedition.sample_v3(5))
	code(store.delete_slot("a-slot"), RSaveError.Code.OK, "delete")
	ok(not FileAccess.file_exists(store.slot_path("a-slot")) and not FileAccess.file_exists(store.slot_path("a-slot") + ".bak"), "the file and its backup are gone")
	code(store.delete_slot("a-slot"), RSaveError.Code.NOT_FOUND, "deleting twice")
	code(store.load_slot("a-slot").error, RSaveError.Code.NOT_FOUND, "a deleted slot does not load")


func test_damaged_save_recovers_from_its_backup_and_is_restored() -> void:
	var store := make_store()
	var day1 := Expedition.sample_v3(10)
	var day2 := Expedition.sample_v3(20)
	store.save_slot("slot", day1)
	store.save_slot("slot", day2)
	var path := store.slot_path("slot")
	var b := read(path)
	write(path, flip(b, (b.size() - 20) * 8 + 5))
	var info := store.slot_info("slot")
	ok(info.status == RSaveSlotInfo.Status.RECOVERABLE, "listed as RECOVERABLE (%s)" % info.status_name())
	code(info.error, RSaveError.Code.PAYLOAD_CORRUPT, "the listing names the damage")
	var r := store.load_slot("slot")
	ok(r.ok and r.recovered_from == "backup", "recovered from the backup (%s)" % r.recovered_from)
	same(r.data, day1, "the backup's data")
	ok(r.message.contains("previous save"), "the player is told: " + r.message)
	ok(r.attempts.size() == 2 and r.attempts[0]["error_name"] == "PAYLOAD_CORRUPT", "the attempts are listed")
	ok(r.quarantined.size() == 1 and FileAccess.file_exists(r.quarantined[0]), "the damaged file is in the quarantine")
	ok(read(r.quarantined[0]) == flip(b, (b.size() - 20) * 8 + 5), "the quarantined file is the damaged bytes, untouched")
	var after := store.slot_info("slot")
	ok(after.status == RSaveSlotInfo.Status.OK, "the slot is whole again (%s)" % after.status_name())
	var again := store.load_slot("slot")
	ok(again.ok and again.recovered_from == "", "the next load reads the slot's own file")
	same(again.data, day1, "with the recovered data")


func test_recovery_uses_autosaves_of_the_same_run_only() -> void:
	var store := make_store()
	store.run_id = "run-A"
	store.save_slot("slot", Expedition.sample_v3(10))
	store.save_slot("slot", Expedition.sample_v3(11))
	var mine := Expedition.sample_v3(12)
	store.autosave(mine)
	store.run_id = "run-B"
	store.autosave(Expedition.sample_v3(40))
	store.run_id = "run-A"
	var path := store.slot_path("slot")
	write(path, flip(read(path), (read(path).size() - 3) * 8))
	var bak := read(path + ".bak")
	write(path + ".bak", flip(bak, (bak.size() - 3) * 8))
	var r := store.load_slot("slot")
	ok(r.ok and r.recovered_from == "autosave-0", "recovered from the run's own autosave (%s, %s)" % [r.recovered_from, r.error_name()])
	same(r.data, mine, "with that autosave's data")
	ok(r.message.contains("autosave"), "the player is told: " + r.message)
	ok(r.alternatives.has("autosave-1"), "the other run's autosave is offered as an alternative, not loaded")
	# Both files unreadable down to their headers: the run is unknown, nothing is guessed.
	var lost := make_store(3, "lost")
	lost.run_id = "run-A"
	lost.save_slot("slot", Expedition.sample_v3(10))
	lost.autosave(Expedition.sample_v3(12))
	write(lost.slot_path("slot"), "garbage".to_utf8_buffer())
	var none := lost.load_slot("slot")
	code(none.error, RSaveError.Code.NOT_A_SAVE, "nothing recovered when the slot's run is unknown")
	ok(none.alternatives == PackedStringArray(["autosave-0"]), "the valid autosave is offered (%s)" % str(none.alternatives))
	lost.recover_from_other_runs = true
	var guessed := lost.load_slot("slot")
	ok(guessed.ok and guessed.recovered_from == "autosave-0", "with recover_from_other_runs the newest autosave is used")


func test_quarantine_keeps_only_the_newest_damaged_files() -> void:
	var store := make_store()
	store.keep_quarantined = 3
	for i in 6:
		store.save_slot("slot", Expedition.sample_v3(5))
		store.save_slot("slot", Expedition.sample_v3(6))
		write(store.slot_path("slot"), ("damaged %d" % i).to_utf8_buffer())
		var r := store.load_slot("slot")
		ok(r.ok and r.recovered_from == "backup", "round %d recovers" % i)
	var kept := files_in(store.quarantine_dir())
	ok(kept.size() == 3, "three damaged files kept (%d)" % kept.size())


func test_quarantine_keeps_the_file_it_just_moved_there() -> void:
	# A rename keeps a file's modified time, so a save damaged before the files already in the quarantine
	# looks older than all of them. The order is the time of quarantine, which each name carries.
	var store := make_store()
	store.keep_quarantined = 3
	store.save_slot("old", Expedition.sample_v3(5))
	store.save_slot("old", Expedition.sample_v3(6))
	write(store.slot_path("old"), "damaged before the others".to_utf8_buffer())
	OS.delay_msec(1100)
	for i in 3:
		write(store.quarantine_dir().path_join("x.rsav.20200101T00000%d.damaged" % i), "older".to_utf8_buffer())
	var r := store.load_slot("old")
	ok(r.ok and r.recovered_from == "backup", "recovered from the backup (%s)" % r.recovered_from)
	ok(r.quarantined.size() == 1 and FileAccess.file_exists(r.quarantined[0]), "the file just quarantined is still there")
	var left := files_in(store.quarantine_dir())
	ok(left.size() == 3 and not left.has("x.rsav.20200101T000000.damaged"), "the oldest by quarantine time went (%s)" % str(left))


func test_saves_of_a_newer_version_are_passed_over_not_replaced() -> void:
	# A later build of the game left an autosave of a newer schema version: autosaves go around it
	# instead of failing once the ring is full, and never replace it.
	var store := make_store()
	var later := make_store(Expedition.VERSION + 1)
	code(later.autosave(Expedition.sample_v3(1)).error, RSaveError.Code.OK, "a later build writes autosave-0")
	var kept := read(store.slot_path("autosave-0"))
	var seen := []
	for i in 5:
		var r := store.autosave(Expedition.sample_v3(10 + i))
		code(r.error, RSaveError.Code.OK, "autosave %d next to a newer entry (%s)" % [i, r.detail])
		seen.append(r.slot_id)
	same(seen, ["autosave-1", "autosave-2", "autosave-1", "autosave-2", "autosave-1"], "the ring turns around the newer entry")
	ok(read(store.slot_path("autosave-0")) == kept, "the newer autosave is untouched")
	# A file of a newer container version (written by a later Ronin Save) is passed over too.
	write(store.slot_path("autosave-1"), _as_newer_container(read(store.slot_path("autosave-1"))))
	var next := store.autosave(Expedition.sample_v3(20))
	ok(next.ok and next.slot_id == "autosave-2", "an entry of a newer container is passed over (%s, %s)" % [next.slot_id, next.error_name()])
	# When every entry is newer the autosave is refused and nothing is replaced.
	write(store.slot_path("autosave-2"), _as_newer_container(read(store.slot_path("autosave-2"))))
	var ring := func() -> Array:
		return [read(store.slot_path("autosave-0")), read(store.slot_path("autosave-1")), read(store.slot_path("autosave-2"))]
	var before: Array = ring.call()
	code(store.autosave(Expedition.sample_v3(21)).error, RSaveError.Code.NEWER_ON_DISK, "every entry newer: refused")
	ok(ring.call() == before, "and the ring is untouched")
	# copy_slot refuses to replace a slot of a newer container, as save_slot does.
	store.save_slot("mine", Expedition.sample_v3(3))
	store.save_slot("theirs", Expedition.sample_v3(4))
	var theirs := _as_newer_container(read(store.slot_path("theirs")))
	write(store.slot_path("theirs"), theirs)
	code(store.save_slot("theirs", Expedition.sample_v3(5)).error, RSaveError.Code.NEWER_ON_DISK, "save_slot over a newer container")
	var copied := store.copy_slot("mine", "theirs")
	code(copied.error, RSaveError.Code.NEWER_ON_DISK, "copy_slot over a newer container")
	ok(read(store.slot_path("theirs")) == theirs and copied.quarantined.is_empty(), "the newer file stays where it is")


## The same file as a later Ronin Save would write it: container version 2, header hash recomputed.
static func _as_newer_container(bytes: PackedByteArray) -> PackedByteArray:
	var out := bytes.duplicate()
	out.encode_u16(8, 2)
	var sections := out.decode_u32(20) + out.decode_u32(24)
	var hashed := out.slice(0, RSaveContainer.HEAD_HASH_AT)
	hashed.append_array(out.slice(RSaveContainer.HEADER_SIZE, RSaveContainer.HEADER_SIZE + sections))
	var h := RSaveContainer.sha256(hashed)
	for i in 32:
		out[RSaveContainer.HEAD_HASH_AT + i] = h[i]
	return out


func test_wrong_types_inside_a_valid_file_are_refused() -> void:
	# A hand-edited save with correct checksums but a string where a number belongs: refused, and the
	# backup is used, instead of the game loading half of it.
	var store := make_store()
	var good := Expedition.sample_v3(10)
	store.save_slot("slot", good)
	var forged := Expedition.sample_v3(10)
	forged["party"]["health"] = "infinite"
	store.validate_on_save = false
	store.save_slot("slot", forged)
	store.validate_on_save = true
	var direct := store.read_file(store.slot_path("slot"))
	code(direct.error, RSaveError.Code.SCHEMA_MISMATCH, "the forged file on its own")
	ok(direct.detail.contains("data.party.health"), "names the field: " + direct.detail)
	var r := store.load_slot("slot")
	ok(r.ok and r.recovered_from == "backup", "the slot falls back to its backup (%s)" % r.recovered_from)
	same(r.data, good, "the good data")


func test_export_edit_and_import_json() -> void:
	var store := make_store()
	var state := Expedition.sample_v3(25)
	store.save_slot("slot", state, {"title": "Ridge"})
	var ex := store.export_json("slot")
	code(ex.error, RSaveError.Code.OK, "export")
	ok(ex.text.contains("\"title\": \"Ridge\"") and ex.text.contains("\"Vector2i\""), "readable export")
	var im := store.import_json("copy", ex.text)
	code(im.error, RSaveError.Code.OK, "import")
	same(store.load_slot("copy").data, state, "import gives the exported data")
	ok(store.load_slot("copy").meta.title == "Ridge", "and its title")
	var edited := ex.text.replace("\"name\": \"Mara Quist\"", "\"name\": \"Mara Q.\"")
	code(store.import_json("edited", edited).error, RSaveError.Code.OK, "a hand edit that fits the schema")
	ok(store.load_slot("edited").data["party"]["name"] == "Mara Q.", "is applied")
	var broken := ex.text.replace("\"health\": ", "\"health\": \"lots\", \"was\": ")
	ok(store.import_json("broken", broken).error != RSaveError.Code.OK, "a hand edit that breaks the schema is refused")
	ok(not FileAccess.file_exists(store.slot_path("broken")), "and writes nothing")
	var old := store.import_json("old", RSaveCodec.new().to_json({"slot": "x", "schema_version": 1, "meta": {}, "data": Expedition.sample_v1()}))
	ok(old.ok and old.migrated_from == 1, "an exported version 1 document is migrated on import")
	var newer := store.import_json("newer", RSaveCodec.new().to_json({"schema_version": 9, "data": {}}))
	code(newer.error, RSaveError.Code.NEWER_SCHEMA, "a newer document")
	code(store.import_json("junk", "{not json").error, RSaveError.Code.DECODE_FAILED, "junk text")


func test_a_loaded_game_continues_exactly_like_the_original() -> void:
	for encoding in [RSaveContainer.Encoding.BINARY, RSaveContainer.Encoding.JSON]:
		var store := make_store(3, "enc-%d" % encoding)
		store.encoding = encoding
		var straight := Expedition.new_state(777, "Control")
		for i in 400:
			Expedition.step(straight)
		var resumed := Expedition.new_state(777, "Control")
		for i in 200:
			Expedition.step(resumed)
		code(store.save_slot("mid", resumed).error, RSaveError.Code.OK, "save at step 200")
		var r := store.load_slot("mid")
		var loaded: Dictionary = r.data
		same(loaded, resumed, "the loaded state equals the saved one (encoding %d)" % encoding)
		for i in 200:
			Expedition.step(loaded)
		same(loaded, straight, "after 200 more steps the loaded game equals the one never saved (encoding %d)" % encoding)
	note("a 400-step expedition saved at step 200 and continued matched the uninterrupted run bit for bit, in both encodings")


func test_hostile_files_in_the_slot_folder_never_load_wrong_data() -> void:
	var store := make_store()
	var good := Expedition.sample_v3(10)
	store.save_slot("slot", good)
	var path := store.slot_path("slot")
	var zeros := PackedByteArray()
	zeros.resize(4096)
	for content: PackedByteArray in [PackedByteArray(), "x".to_utf8_buffer(), zeros, fixture("expedition-v3.rsav").slice(0, 104)]:
		write(path, content)
		var r := store.load_slot("slot")
		ok(not r.ok or exact(r.data, good), "odd content of %d bytes never loads as other data" % content.size())
		store.save_slot("slot", good)
	# A folder where the slot file should be, and a slot list with junk files around it.
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path + ".bak")
	DirAccess.make_dir_recursive_absolute(path)
	var r := store.load_slot("slot")
	ok(not r.ok, "a folder named like the slot does not load (%s)" % r.error_name())
	write(store.slots_dir().path_join("notes.txt"), "hello".to_utf8_buffer())
	write(store.slots_dir().path_join("autosave-0.rsav"), "x".to_utf8_buffer())
	write(store.slots_dir().path_join("half.rsav.tmp.old"), "x".to_utf8_buffer())
	var list := store.list_slots()
	ok(list.size() <= 1, "junk files are not listed as slots (%d listed)" % list.size())
	DirAccess.remove_absolute(path)
