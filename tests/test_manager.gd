extends "res://tests/test_case.gd"
## The autoload front end: signals, playtime, run ids and thumbnails.


func test_signals_follow_every_outcome() -> void:
	var m := RSaveManager.new()
	m.configure(dir.path_join("m"), 3, "1.0", Expedition.migrations(), Expedition.schema())
	var events := []
	m.saved.connect(func(r: RSaveResult) -> void: events.append("saved " + r.slot_id))
	m.loaded.connect(func(r: RSaveResult) -> void: events.append("loaded " + r.slot_id))
	m.recovered.connect(func(r: RSaveResult) -> void: events.append("recovered " + r.recovered_from))
	m.failed.connect(func(r: RSaveResult) -> void: events.append("failed " + r.error_name()))
	m.deleted.connect(func(id: String) -> void: events.append("deleted " + id))
	m.slots_changed.connect(func() -> void: events.append("changed"))
	var run := m.new_run()
	ok(run.length() == 16 and run.is_valid_hex_number(), "a run id of 16 hex digits: " + run)
	ok(m.new_run() != run, "each run id is new")
	run = m.store.run_id
	m.playtime_sec = 61.5
	var first := m.save_slot("a", Expedition.sample_v3(5))
	ok(first.meta.playtime_sec == 61.5 and first.meta.run_id == run, "playtime and run go into the save")
	same(events, ["saved a", "changed"], "a save emits saved and slots_changed")
	events.clear()
	m.save_slot("a", Expedition.sample_v3(6))
	m.new_run()
	ok(m.playtime_sec == 0.0, "a new run starts at zero playtime")
	events.clear()
	var r := m.load_slot("a")
	same(events, ["loaded a"], "a clean load emits loaded only")
	ok(m.store.run_id == run and m.playtime_sec == 61.5, "loading adopts the save's run and playtime")
	events.clear()
	m.save_slot("con", {})
	same(events, ["failed INVALID_SLOT"], "a refused save emits failed")
	events.clear()
	var path := m.store.slot_path("a")
	var b := read(path)
	write(path, flip(b, (b.size() - 2) * 8))
	r = m.load_slot("a")
	ok(r.ok, "the damaged slot loads from its backup")
	same(events, ["recovered backup", "changed", "loaded a"], "a recovery emits recovered, slots_changed and loaded")
	events.clear()
	var auto := m.autosave(Expedition.sample_v3(7))
	ok(auto.meta.title == "Autosave", "autosaves get a default title")
	same(events, ["saved autosave-0", "changed"], "an autosave emits saved")
	events.clear()
	code(m.delete_slot("a"), RSaveError.Code.OK, "delete")
	same(events, ["deleted a", "changed"], "a delete emits deleted and slots_changed")
	events.clear()
	m.load_slot("a")
	same(events, ["failed NOT_FOUND"], "loading a deleted slot emits failed")
	m.free()


func test_playtime_counts_real_time_and_pauses() -> void:
	var m := RSaveManager.new()
	m.playtime_sec = 10.0
	m._last_ticks = Time.get_ticks_usec() - 100_000
	m._process(0.0)
	ok(m.playtime_sec >= 10.09 and m.playtime_sec < 10.2, "100 ms of play counted (%.3f)" % m.playtime_sec)
	m._last_ticks = Time.get_ticks_usec() - 60_000_000
	m._process(0.0)
	ok(m.playtime_sec < 10.5, "a minute-long stall counts at most a quarter second (%.3f)" % m.playtime_sec)
	m.counting_playtime = false
	var before := m.playtime_sec
	m._last_ticks = Time.get_ticks_usec() - 100_000
	m._process(0.0)
	ok(m.playtime_sec == before, "paused playtime does not move")
	m.counting_playtime = true
	m.autosave_interval_sec = 0.15
	var due := [0]
	m.autosave_due.connect(func() -> void: due[0] += 1)
	for i in 4:
		m._last_ticks = Time.get_ticks_usec() - 100_000
		m._process(0.0)
	ok(due[0] == 2, "autosave_due fires every 0.15 s of play (%d times in 0.4 s)" % due[0])
	# A minute with the tree paused (no _process calls): unpausing restarts the clock.
	var before_pause := m.playtime_sec
	m._last_ticks = Time.get_ticks_usec() - 60_000_000
	m.notification(Node.NOTIFICATION_UNPAUSED)
	m._process(0.0)
	ok(m.playtime_sec - before_pause < 0.05, "a paused tree adds no playtime (%.3f s)" % (m.playtime_sec - before_pause))
	ok(m.capture_thumbnail() == null, "no thumbnail can be captured headless")
	m.free()
