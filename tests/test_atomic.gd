extends "res://tests/test_case.gd"
## Atomic writes: a write stopped at any stage, torn at any length, failing to flush, verify or rename,
## or killed for real in another process, always leaves a save that loads as either the previous or the
## new data, never anything else.

const KILL_ROUNDS := 8


func _state(n: int) -> Dictionary:
	var s := Expedition.sample_v3(20)
	s["clock"]["day"] = n
	return s


## Flip one bit near the end of a file (inside its payload).
static func _damage(path: String) -> void:
	var b := read(path)
	write(path, flip(b, (b.size() - 9) * 8 + 2))


func _day(r: RSaveResult) -> int:
	return int(r.data["clock"]["day"]) if r.ok else -1


## Every combination of what is on disk before the write: nothing; one good save; a good save and its
## backup; a damaged save with a good backup; a damaged save alone.
func _prepare(store: RSaveStore, setup: String) -> void:
	var path := store.slot_path("slot")
	match setup:
		"empty":
			pass
		"one save":
			store.save_slot("slot", _state(1))
		"save and backup":
			store.save_slot("slot", _state(1))
			store.save_slot("slot", _state(2))
		"damaged save and backup":
			store.save_slot("slot", _state(1))
			store.save_slot("slot", _state(2))
			_damage(path)
		"damaged save alone":
			store.save_slot("slot", _state(2))
			_damage(path)


## What load_slot may return after a stopped write, by setup: the days of the acceptable states.
const ACCEPT := {
	"empty": [-1, 3], "one save": [1, 3], "save and backup": [2, 3],
	"damaged save and backup": [1, 3], "damaged save alone": [-1, 3],
}


func test_a_write_stopped_at_any_stage_leaves_a_loadable_save() -> void:
	var tried := 0
	var by_outcome := {}
	for setup: String in ACCEPT:
		for stage in RSaveAtomicWriter.STAGES:
			var store := make_store(3, "%s-%s" % [setup.replace(" ", "_"), stage])
			_prepare(store, setup)
			store.faults = RSaveFaults.new()
			store.faults.crash_after = stage
			var w := store.save_slot("slot", _state(3))
			var reached := store.faults.stages.has(stage)
			store.faults = null
			var r := store.load_slot("slot")
			var day := _day(r)
			tried += 1
			if reached:
				code(w.error, RSaveError.Code.SIMULATED_CRASH, "%s, stopped after %s" % [setup, stage])
			ok((ACCEPT[setup] as Array).has(day), "%s, stopped after %s: loaded day %d (%s, from %s)" % [setup, stage, day, r.error_name(), r.recovered_from])
			if setup != "empty" and setup != "damaged save alone":
				ok(r.ok, "%s, stopped after %s: a save loads" % [setup, stage])
			var key := "loaded %s" % ("new" if day == 3 else ("old" if day > 0 else "nothing"))
			by_outcome[key] = int(by_outcome.get(key, 0)) + 1
			# The next save after the crash must work and win.
			var again := store.save_slot("slot", _state(4))
			code(again.error, RSaveError.Code.OK, "%s, stopped after %s: the next save works" % [setup, stage])
			ok(_day(store.load_slot("slot")) == 4, "%s, stopped after %s: the next save is what loads" % [setup, stage])
	note("%d stopped writes (5 starting states x %d stages): %s" % [tried, RSaveAtomicWriter.STAGES.size(), str(by_outcome)])


func test_torn_writes_of_any_length_never_replace_the_save() -> void:
	var store := make_store()
	store.save_slot("slot", _state(1))
	store.save_slot("slot", _state(2))
	var size := FileAccess.get_file_as_bytes(store.slot_path("slot")).size()
	var lengths: Array[int] = [0, 1, 7, 8, 103, 104, 105, size / 2, size - 1, size]
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	for i in 30:
		lengths.append(rng.randi_range(0, size))
	for n in lengths:
		store.faults = RSaveFaults.new()
		store.faults.torn_write_bytes = n
		store.save_slot("slot", _state(3))
		store.faults = null
		var r := store.load_slot("slot")
		ok(r.ok and _day(r) == 2, "torn after %d of %d bytes: loaded day %d (%s)" % [n, size, _day(r), r.error_name()])
	# With the slot's file gone (as after a crash past the quarantine step), a torn temporary file is
	# refused and the backup is used.
	DirAccess.remove_absolute(store.slot_path("slot"))
	store.faults = RSaveFaults.new()
	store.faults.torn_write_bytes = size / 3
	store.save_slot("slot", _state(3))
	store.faults = null
	var r := store.load_slot("slot")
	ok(r.ok and _day(r) == 1 and r.recovered_from == "backup", "a torn temporary file is never loaded (day %d from %s)" % [_day(r), r.recovered_from])
	note("%d torn-write lengths from 0 to %d bytes" % [lengths.size(), size])


func test_flush_verify_and_rename_failures_keep_the_previous_save() -> void:
	for fault in ["fail_flush", "corrupt_read_back", "fail_commit_rename"]:
		var store := make_store(3, fault)
		store.save_slot("slot", _state(1))
		store.save_slot("slot", _state(2))
		store.faults = RSaveFaults.new()
		store.faults.set(fault, true)
		var w := store.save_slot("slot", _state(3))
		store.faults = null
		var want := {"fail_flush": RSaveError.Code.WRITE_FAILED, "corrupt_read_back": RSaveError.Code.VERIFY_FAILED,
			"fail_commit_rename": RSaveError.Code.RENAME_FAILED}
		code(w.error, want[fault], fault)
		ok(w.message == RSaveError.message(want[fault]), "%s has a player message" % fault)
		var r := store.load_slot("slot")
		ok(r.ok and _day(r) == 2 and r.recovered_from == "", "%s: the previous save loads as the slot's own file (day %d, %s)" % [fault, _day(r), r.recovered_from])
		ok(not FileAccess.file_exists(store.slot_path("slot") + ".tmp"), "%s leaves no temporary file" % fault)


func test_a_damaged_save_never_becomes_the_backup() -> void:
	var store := make_store()
	store.save_slot("slot", _state(1))
	store.save_slot("slot", _state(2))
	var path := store.slot_path("slot")
	_damage(path)
	var w := store.save_slot("slot", _state(3))
	code(w.error, RSaveError.Code.OK, "saving over a damaged file")
	ok(w.quarantined.size() == 1, "the damaged file went to the quarantine folder")
	var bak := store.load_slot("slot")
	ok(_day(bak) == 3, "the new save loads")
	var backup := store.read_file(path + ".bak")
	ok(backup.ok and int(backup.data["clock"]["day"]) == 1, "the backup is still the last good save (day 1)")


func test_two_crashes_in_a_row_still_leave_a_save() -> void:
	# First crash: right after a damaged slot file was moved to the quarantine, so the only good copy of
	# the new save is the temporary file. Second crash: the next write is torn. A save must remain.
	var store := make_store()
	store.save_slot("slot", _state(2))
	var path := store.slot_path("slot")
	_damage(path)
	store.faults = RSaveFaults.new()
	store.faults.crash_after = "damaged_target_quarantined"
	store.save_slot("slot", _state(3))
	store.faults = RSaveFaults.new()
	store.faults.torn_write_bytes = 500
	store.save_slot("slot", _state(4))
	store.faults = null
	var r := store.load_slot("slot")
	ok(r.ok and _day(r) == 3, "after two crashes the save of the first crashed write loads (day %d, %s)" % [_day(r), r.error_name()])


func test_killed_writer_process_always_leaves_a_loadable_save() -> void:
	if not OS.get_environment("APPDATA").contains(".godot-home"):
		note("skipped: the kill test starts a second Godot and runs only under tools/godot-iso.sh (APPDATA inside .godot-home)")
		return
	var target := ProjectSettings.globalize_path(dir.path_join("kill"))
	# Run from the editor binary, the writer needs the project folder. An exported game has none to
	# name (res:// is its .pck, so globalize_path gives "" and Godot refuses `--path ""`); the writer
	# then finds the .pck beside the executable by itself.
	var args := PackedStringArray(["--headless"])
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	if project != "":
		args.append_array(["--path", project])
	args.append_array(["-s", "res://tests/kill_writer.gd", "--", "--dir=" + target])
	var store := RSaveStore.new(target)
	store.schema_version = 3
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var outcomes := {}
	var last := 0
	var loaded_ok := 0
	var longest_exit := 0
	for round in KILL_ROUNDS:
		var pid := OS.create_process(OS.get_executable_path(), args)
		if not ok(pid > 0, "round %d: the writer process starts" % round):
			return
		# Wait for the writer to have finished at least two saves of this round, then kill it mid-run.
		var waited := 0
		while waited < 20000 and _progress(target) < last + 2:
			OS.delay_msec(20)
			waited += 20
		OS.delay_msec(rng.randi_range(5, 300))
		OS.kill(pid)
		# A game restarts long after a crash. On Windows, OS.is_process_running() turns false as soon as
		# OS.kill() returns, while the process ends a moment later and may still finish a rename. Loading
		# in that moment races a writer that is still running (a probe of 150 rounds saw it 5 times). So
		# wait until the writer's lock file can be deleted: then its files are all closed.
		var gone := 0
		while (OS.is_process_running(pid) or not _lock_released(target)) and gone < 5000:
			OS.delay_msec(5)
			gone += 5
		longest_exit = maxi(longest_exit, gone)
		ok(not OS.is_process_running(pid) and _lock_released(target), "round %d: the writer stopped" % round)
		var r := store.load_slot("victim")
		if ok(r.ok, "round %d: the slot loads after the kill (%s: %s)" % [round, r.error_name(), r.detail]):
			loaded_ok += 1
			var n := int(r.data.get("counter", -1))
			ok(n >= last, "round %d: the loaded save (%d) is not older than one seen before (%d)" % [round, n, last])
			ok(r.data.get("ballast", PackedFloat32Array()).size() == 400000, "round %d: the ballast array is complete" % round)
			last = n
			var key := r.recovered_from if r.recovered_from != "" else "slot file"
			outcomes[key] = int(outcomes.get(key, 0)) + 1
	note("killed a writing Godot process %d times at random moments: %d loads succeeded, came from %s; last save counter %d; the slowest process to end released its files %d ms after the kill" % [KILL_ROUNDS, loaded_ok, str(outcomes), last, longest_exit])


## True once the writer process no longer holds its lock file (the file is then deleted).
func _lock_released(target: String) -> bool:
	var lock := target.path_join("writer.lock")
	return not FileAccess.file_exists(lock) or DirAccess.remove_absolute(lock) == OK


## The writer reports each finished save in a side file, so this test never opens the save files
## while the writer is using them.
func _progress(target: String) -> int:
	var f := FileAccess.open(target.path_join("progress.txt"), FileAccess.READ)
	if f == null:
		return 0
	var text := f.get_as_text().strip_edges()
	f.close()
	return text.to_int() if text.is_valid_int() else 0
