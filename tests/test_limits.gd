extends "res://tests/test_case.gd"
## Saves over a lowered RSaveLimits: a game update lowers a limit while saves written by the earlier
## version are on disk. Such a save is not damage. It keeps its slot, it is never quarantined or pruned,
## a load does not fall back past it to an older save, the slot list shows it, and the game gets
## OVER_LIMITS with the name of the limit, which it can act on (load once with the earlier limits, or
## ask the player). Pruning deletes only files proven damaged, and a backup only once a newer save
## supersedes it.
##
## Codes, statuses and the new members are looked up by name, so this file also runs against Ronin
## Save 0.1.x, where it shows the old behaviour (the newer save quarantined, the older one loaded, and
## pruning deleting the newer one).

const LIMITS: Array[String] = ["max_file_bytes", "max_payload_bytes", "max_meta_bytes", "max_thumbnail_bytes",
	"max_depth", "max_values"]


static func _code(name: String) -> int:
	return int(RSaveError.Code.get(name, -1000))


static func _status(name: String) -> int:
	return int(RSaveSlotInfo.Status.get(name, -1000))


## RSaveStore.load_slot(slot_id, with_limits), called by name. On 0.1.x, which has no with_limits
## parameter, it returns a failed result that says so.
static func _load_with(store: RSaveStore, slot_id: String, limits: RSaveLimits) -> RSaveResult:
	for m in store.get_script().get_script_method_list():
		if m["name"] == "load_slot" and m["args"].size() >= 2:
			return store.call("load_slot", slot_id, limits)
	var r := RSaveResult.new()
	r.error = -1000
	r.detail = "load_slot has no with_limits parameter in this version"
	return r


## Data an earlier version of a game saved: small for the older save, large in one respect for the newer.
static func _older() -> Dictionary:
	return {"day": 1, "log": [1, 2, 3], "camp": {"fire": true}}


static func _newer(limit: String) -> Dictionary:
	var d := {"day": 9, "log": [1, 2, 3], "camp": {"fire": true}}
	match limit:
		"max_file_bytes", "max_payload_bytes", "max_values":
			# Numbers that compress badly, so the file is large as well as the payload.
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			var log: Array = []
			for i in 3000:
				log.append(rng.randi())
			d["log"] = log
		"max_depth":
			var inner: Dictionary = {"bottom": 1}
			for i in 12:
				inner = {"level": inner}
			d["camp"] = inner
	return d


static func _newer_info(limit: String) -> Dictionary:
	var info := {"title": "Newer", "extra": {"chapter": 9}}
	if limit == "max_meta_bytes":
		info["extra"] = {"chapter": 9, "journal": "x".repeat(4000)}
	if limit == "max_thumbnail_bytes":
		var img := Image.create_empty(120, 80, false, Image.FORMAT_RGB8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		for y in 80:
			for x in 120:
				img.set_pixel(x, y, Color(rng.randf(), rng.randf(), rng.randf()))
		info["thumbnail"] = img
	return info


## A store of the earlier game version (default limits, no schema) in this test's folder.
func _earlier(sub: String) -> RSaveStore:
	var s := RSaveStore.new(dir.path_join(sub))
	s.schema_version = 1
	s.game_version = "1.0"
	s.run_id = "run-1"
	return s


## The current version: the same folder, with one limit lowered to just below what the newer save of
## the slot needs (the older save, its backup, stays within it).
func _lowered(earlier: RSaveStore, limit: String, path: String) -> RSaveStore:
	var s := RSaveStore.new(earlier.root)
	s.schema_version = 1
	s.game_version = "1.1"
	s.run_id = "run-1"
	var head := RSaveContainer.from_file(path, RSaveLimits.new(), RSaveContainer.Read.FULL)
	var codec := RSaveCodec.new()
	codec.from_binary(head.raw_payload)
	match limit:
		"max_file_bytes":
			s.limits.max_file_bytes = head.file_size - 1
		"max_payload_bytes":
			s.limits.max_payload_bytes = head.raw_length - 1
		"max_meta_bytes":
			s.limits.max_meta_bytes = head.meta_length - 1
		"max_thumbnail_bytes":
			s.limits.max_thumbnail_bytes = head.thumbnail_length - 1
		"max_values":
			s.limits.max_values = codec.value_count() - 1
		"max_depth":
			s.limits.max_depth = 6
	return s


func test_a_save_over_a_lowered_limit_keeps_its_slot_through_load_list_and_prune() -> void:
	for limit in LIMITS:
		var earlier := _earlier(limit)
		var older := _older()
		var newer := _newer(limit)
		code(earlier.save_slot("journey", older, {"title": "Older"}).error, RSaveError.Code.OK, "%s: the earlier version saves" % limit)
		code(earlier.save_slot("journey", newer, _newer_info(limit)).error, RSaveError.Code.OK, "%s: and saves again" % limit)
		var path := earlier.slot_path("journey")
		var file_before := read(path)
		var bak_before := read(path + ".bak")
		var current := _lowered(earlier, limit, path)
		ok(current.read_file(path + ".bak").ok, "%s: the older save, now the backup, is within the lowered limit" % limit)

		# Load.
		var r := current.load_slot("journey")
		ok(not (r.ok and exact(r.data, older)), "%s: the load did not quietly go back to the older save (got %s from %s)" % [limit, r.error_name(), r.recovered_from])
		code(r.error, _code("OVER_LIMITS"), "%s: load_slot" % limit)
		ok(r.get("over_limit") == limit, "%s: the result names the limit (%s)" % [limit, r.get("over_limit")])
		ok(r.message == RSaveError.message(_code("OVER_LIMITS")), "%s: the player message says it was kept: %s" % [limit, r.message])
		ok(r.quarantined.is_empty(), "%s: nothing was quarantined (%s)" % [limit, ", ".join(r.quarantined)])
		ok(read(path) == file_before and read(path + ".bak") == bak_before, "%s: the slot's file and its backup are untouched" % limit)
		ok(files_in(current.quarantine_dir()).is_empty(), "%s: the quarantine folder is empty" % limit)

		# List.
		var info := current.slot_info("journey")
		ok(info.status == _status("OVER_LIMITS"), "%s: slot_info shows OVER_LIMITS (%s)" % [limit, info.status_name()])
		ok(info.get("over_limit") == limit, "%s: and names the limit (%s)" % [limit, info.get("over_limit")])
		var listed := false
		for e in current.list_slots():
			if e.slot_id == "journey":
				listed = e.status == _status("OVER_LIMITS")
		ok(listed, "%s: list_slots lists it as OVER_LIMITS" % limit)
		if limit != "max_meta_bytes" and limit != "max_thumbnail_bytes":
			ok(info.meta != null and info.meta.title == "Newer", "%s: its own title is listed" % limit)

		# Copy and export report it the same way, and write nothing.
		var copied := current.copy_slot("journey", "journey-copy")
		code(copied.error, _code("OVER_LIMITS"), "%s: copy_slot" % limit)
		ok(copied.get("over_limit") == limit and not FileAccess.file_exists(current.slots_dir().path_join("journey-copy.rsav")),
			"%s: copy_slot names the limit (%s) and writes no copy" % [limit, copied.get("over_limit")])
		var exported := current.export_json("journey")
		code(exported.error, _code("OVER_LIMITS"), "%s: export_json" % limit)
		ok(exported.get("over_limit") == limit and exported.text == "", "%s: export_json names the limit (%s)" % [limit, exported.get("over_limit")])

		# Prune: another slot's damaged file is quarantined with keep_quarantined = 0, which deletes every
		# quarantined file. The save over the limit is not one of them.
		current.keep_quarantined = 0
		current.save_slot("other", {"n": 1})
		current.save_slot("other", {"n": 2})
		var other := current.slot_path("other")
		write(other, flip(read(other), (read(other).size() - 2) * 8))
		var pruned := current.load_slot("other")
		ok(pruned.ok and pruned.recovered_from == "backup", "%s: the damaged other slot recovers (%s)" % [limit, pruned.error_name()])
		ok(files_in(current.quarantine_dir()).is_empty(), "%s: keep_quarantined = 0 pruned the quarantine" % limit)
		ok(read(path) == file_before, "%s: the save over the limit survived the pruning, byte for byte" % limit)
		ok(current.slot_info("journey").status == _status("OVER_LIMITS"), "%s: still OVER_LIMITS after the pruning" % limit)

		# The game acts on it: one load with the earlier limits gives the newer data, from the slot's file.
		var raised := _load_with(current, "journey", RSaveLimits.new())
		ok(raised.ok and raised.recovered_from == "" and exact(raised.data, newer), "%s: loaded once with the earlier limits (%s)" % [limit, raised.error_name()])
		ok(read(path) == file_before and files_in(current.quarantine_dir()).is_empty(), "%s: that load moved nothing" % limit)
		code(current.load_slot("journey").error, _code("OVER_LIMITS"), "%s: the store's own limits are back for the next load" % limit)

		# A newer save of the slot supersedes it the normal way: it becomes the backup, not a damaged file.
		code(current.save_slot("journey", {"day": 10, "log": [1], "camp": {}}).error, RSaveError.Code.OK, "%s: saving over it" % limit)
		ok(read(path + ".bak") == file_before, "%s: the save over the limit is now the backup" % limit)
		ok(files_in(current.quarantine_dir()).is_empty(), "%s: and was not quarantined" % limit)


func test_recovery_stops_at_a_save_over_the_limits_and_moves_nothing() -> void:
	# The slot's file is damaged and its backup is over the lowered limit. Falling back to an older save
	# would hide the backup's newer progress, so the load stops there; the damaged file stays until a load
	# with the earlier limits recovers the backup.
	var earlier := _earlier("walk")
	earlier.save_slot("slot", _newer("max_file_bytes"), {"title": "Big"})
	earlier.save_slot("slot", _older(), {"title": "Small"})
	earlier.autosave({"day": 0, "log": [], "camp": {}})
	var path := earlier.slot_path("slot")
	var big := read(path + ".bak")
	var damaged := flip(read(path), (read(path).size() - 3) * 8)
	write(path, damaged)
	var current := _lowered(earlier, "max_file_bytes", path + ".bak")
	var r := current.load_slot("slot")
	code(r.error, _code("OVER_LIMITS"), "the walk stops at the backup over the limit")
	ok(not r.ok, "no older autosave stands in (%s)" % r.recovered_from)
	ok(r.attempts.size() == 2 and int(r.attempts[0]["error"]) == RSaveError.Code.PAYLOAD_CORRUPT and int(r.attempts[1]["error"]) == _code("OVER_LIMITS"),
		"the attempts name both files (%s)" % str(r.attempts))
	ok(read(path) == damaged and read(path + ".bak") == big and r.quarantined.is_empty(), "nothing was moved")
	var info := current.slot_info("slot")
	ok(info.status == _status("OVER_LIMITS"), "the slot lists as OVER_LIMITS, not DAMAGED (%s)" % info.status_name())
	var raised := _load_with(current, "slot", RSaveLimits.new())
	ok(raised.ok and raised.recovered_from == "backup" and exact(raised.data, _newer("max_file_bytes")), "with the earlier limits the backup is recovered (%s)" % raised.error_name())
	ok(raised.quarantined.size() == 1 and read(raised.quarantined[0]) == damaged, "and only then is the damaged file quarantined")


func test_a_file_over_the_limits_is_quarantined_only_once_damage_is_proven() -> void:
	# A file over max_file_bytes is not hashed (that is the point of the limit), so damage inside it cannot
	# be seen. It is kept; a load with the earlier limits then finds the damage and recovers as usual.
	var earlier := _earlier("proof")
	earlier.save_slot("slot", _older())
	earlier.save_slot("slot", _newer("max_file_bytes"))
	var path := earlier.slot_path("slot")
	var bad := flip(read(path), (read(path).size() - 10) * 8)
	write(path, bad)
	var current := _lowered(earlier, "max_file_bytes", path)
	var r := current.load_slot("slot")
	code(r.error, _code("OVER_LIMITS"), "over the limit and not checked: not called damage")
	ok(read(path) == bad and r.quarantined.is_empty(), "and left in place")
	var raised := _load_with(current, "slot", RSaveLimits.new())
	ok(raised.ok and raised.recovered_from == "backup" and exact(raised.data, _older()), "with the earlier limits the damage is found and the backup loads (%s)" % raised.error_name())
	ok(raised.quarantined.size() == 1 and read(raised.quarantined[0]) == bad, "the damaged file is quarantined then")


func test_the_autosave_ring_keeps_an_entry_over_the_limits_in_its_turn() -> void:
	var earlier := _earlier("ring")
	earlier.autosave({"day": 1, "log": [], "camp": {}})
	earlier.autosave({"day": 2, "log": [], "camp": {}})
	var big := _newer("max_file_bytes")
	code(earlier.autosave(big).error, RSaveError.Code.OK, "the newest autosave is the big one")
	var big_path := earlier.slot_path("autosave-2")
	var big_bytes := read(big_path)
	var current := _lowered(earlier, "max_file_bytes", big_path)
	var r := current.load_autosave()
	code(r.error, _code("OVER_LIMITS"), "load_autosave stops at the newest entry, which is over the limit")
	ok(not r.ok or exact(r.data, big), "it does not quietly load an older autosave (got day %s from %s)" % [r.data.get("day", "-"), r.recovered_from])
	ok(r.slot_id == "autosave-2" and r.get("over_limit") == "max_file_bytes", "and names the entry and the limit (%s, %s)" % [r.slot_id, r.get("over_limit")])
	var listed := {}
	for e in current.list_slots():
		listed[e.slot_id] = e.status_name()
	ok(listed.get("autosave-2") == "OVER_LIMITS", "the ring entry lists as OVER_LIMITS (%s)" % str(listed))
	var next := current.autosave({"day": 3, "log": [], "camp": {}})
	ok(next.ok and next.slot_id == "autosave-0", "the next autosave replaces the oldest entry, not the one over the limit (%s)" % next.slot_id)
	ok(read(big_path) == big_bytes and files_in(current.quarantine_dir()).is_empty(), "the entry over the limit is untouched and nothing is quarantined")
	var raised := _load_with(current, "autosave-2", RSaveLimits.new())
	ok(raised.ok and exact(raised.data, big), "the entry loads with the earlier limits (%s)" % raised.error_name())


func test_a_crafted_header_over_the_limits_is_kept_but_never_loaded() -> void:
	# A header that claims a 2000 MiB payload with valid hashes: refused before decompression and reported
	# as OVER_LIMITS (like a header that claims a newer version), not loaded and not moved.
	var store := _earlier("crafted")
	store.save_slot("slot", _older())
	var path := store.slot_path("slot")
	var bytes := read(path)
	var head := bytes.slice(0, RSaveContainer.HEADER_SIZE)
	head.encode_u32(32, 2000 * 1024 * 1024)
	var sections := bytes.slice(RSaveContainer.HEADER_SIZE, RSaveContainer.HEADER_SIZE + head.decode_u32(20) + head.decode_u32(24))
	var hashed := head.slice(0, RSaveContainer.HEAD_HASH_AT)
	hashed.append_array(sections)
	var h := RSaveContainer.sha256(hashed)
	for i in 32:
		bytes[RSaveContainer.HEAD_HASH_AT + i] = h[i]
	for i in RSaveContainer.HEAD_HASH_AT:
		bytes[i] = head[i]
	write(path, bytes)
	var r := store.load_slot("slot")
	code(r.error, _code("OVER_LIMITS"), "a claimed 2000 MiB payload")
	ok(r.get("over_limit") == "max_payload_bytes", "names max_payload_bytes (%s)" % r.get("over_limit"))
	ok(read(path) == bytes and r.quarantined.is_empty(), "the file is left as it is")
	var raised := _load_with(store, "slot", RSaveLimits.new())
	code(raised.error, _code("OVER_LIMITS"), "default limits do not cover it either")


func test_recorded_payload_counts_match_what_a_load_accepts() -> void:
	# Each file records how many values and how deep its payload is, counted as a load counts them, so the
	# slot list can tell a save over max_values or max_depth without decoding it. A load with exactly the
	# recorded figures accepts the file; one less refuses it with OVER_LIMITS.
	for encoding in [RSaveContainer.Encoding.BINARY, RSaveContainer.Encoding.JSON]:
		var store := _earlier("counts-%d" % encoding)
		store.encoding = encoding
		var data := _newer("max_depth")
		data["cells"] = [Vector2i(1, 2), Vector2i(3, 4), Rect2(0, 0, 1, 1)]
		data["names"] = PackedStringArray(["a", "b", "c"])
		code(store.save_slot("slot", data).error, RSaveError.Code.OK, "save (%s)" % RSaveContainer.encoding_name(encoding))
		var meta := store.slot_info("slot").meta
		var values: int = meta.get("payload_values") if meta != null and meta.get("payload_values") != null else -1
		var depth: int = meta.get("payload_depth") if meta != null and meta.get("payload_depth") != null else -1
		ok(values > 0 and depth > 0, "the metadata records the payload's values and depth (%d, %d)" % [values, depth])
		if values <= 0 or depth <= 0:
			continue
		var exact_fit := RSaveStore.new(store.root)
		exact_fit.limits.max_values = values
		exact_fit.limits.max_depth = depth
		ok(exact_fit.load_slot("slot").ok, "%s: max_values %d and max_depth %d load it" % [RSaveContainer.encoding_name(encoding), values, depth])
		for which in ["max_values", "max_depth"]:
			var tight := RSaveStore.new(store.root)
			tight.limits.max_values = values - 1 if which == "max_values" else values
			tight.limits.max_depth = depth - 1 if which == "max_depth" else depth
			var r := tight.load_slot("slot")
			code(r.error, _code("OVER_LIMITS"), "%s: one under the recorded figure (%s)" % [RSaveContainer.encoding_name(encoding), which])
			ok(r.get("over_limit") == which, "%s: names %s (%s)" % [RSaveContainer.encoding_name(encoding), which, r.get("over_limit")])
			ok(tight.slot_info("slot").status == _status("OVER_LIMITS"), "%s: the list sees it without decoding (%s)" % [RSaveContainer.encoding_name(encoding), which])


func test_a_save_written_before_0_2_0_over_a_lowered_limit_is_kept_too() -> void:
	# A file written by Ronin Save 0.1.x records no payload counts (the fixture was written by 0.1.0), so
	# the slot list cannot see max_values or max_depth without decoding: it never calls the file damaged.
	# A load decodes it, stops with OVER_LIMITS and moves nothing, and the backup is not loaded instead.
	var fixture := read("res://tests/fixtures/expedition-v3.rsav")
	var head := RSaveContainer.from_bytes(fixture, RSaveLimits.new(), RSaveContainer.Read.FULL)
	ok(head.error == RSaveError.Code.OK and not head.meta_bytes.is_empty(), "the 0.1.0 fixture reads")
	var codec := RSaveCodec.new()
	var data: Variant = codec.from_binary(head.raw_payload)
	var deepest: int = codec.call("nesting_depth") if codec.has_method("nesting_depth") else 0
	for limit in ["max_values", "max_depth"]:
		var store := RSaveStore.new(dir.path_join("old-format-" + limit))
		store.schema_version = 3
		store.run_id = "run-1"
		store.save_slot("trip", {"day": 1})
		store.save_slot("trip", {"day": 2})
		var path := store.slot_path("trip")
		write(path, fixture)
		var bak_before := read(path + ".bak")
		if limit == "max_values":
			store.limits.max_values = codec.value_count() - 1
		else:
			store.limits.max_depth = deepest - 1
		ok(store.read_file(path + ".bak").ok, "%s: the backup is within the lowered limit" % limit)
		var status := store.slot_info("trip").status
		ok(status == RSaveSlotInfo.Status.OK or status == _status("OVER_LIMITS"), "%s: the list does not call it damaged (%s)" % [limit, store.slot_info("trip").status_name()])
		var r := store.load_slot("trip")
		code(r.error, _code("OVER_LIMITS"), "%s: load_slot" % limit)
		ok(r.get("over_limit") == limit and r.recovered_from == "" and r.quarantined.is_empty(), "%s: names the limit, recovers nothing, moves nothing (%s, %s)" % [limit, r.get("over_limit"), r.recovered_from])
		ok(read(path) == fixture and read(path + ".bak") == bak_before, "%s: both files are untouched" % limit)
		var raised := _load_with(store, "trip", RSaveLimits.new())
		ok(raised.ok and exact(raised.data, data), "%s: with the earlier limits it loads the 0.1.0 file's data (%s)" % [limit, raised.error_name()])


func test_lowered_limits_never_make_the_metadata_unreadable() -> void:
	# The metadata section has its own limit (max_meta_bytes). Lowering max_values or max_depth below what
	# the metadata holds must not turn an intact save into META_INVALID (which is damage).
	var store := _earlier("meta")
	store.save_slot("slot", {"n": 1}, {"title": "Deep label", "extra": {"a": {"b": {"c": {"d": [1, 2, 3, 4, 5, 6, 7, 8]}}}}})
	var tight := RSaveStore.new(store.root)
	tight.limits.max_values = 3
	tight.limits.max_depth = 2
	var r := tight.load_slot("slot")
	ok(r.ok, "the payload fits, so the save loads (%s: %s)" % [r.error_name(), r.detail])
	ok(r.meta != null and r.meta.title == "Deep label", "with its metadata")
	ok(tight.slot_info("slot").status == RSaveSlotInfo.Status.OK, "and lists as OK")


func test_the_manager_passes_the_limits_through() -> void:
	# RoninSave (RSaveManager) forwards with_limits to the store; a save over the limits emits failed with
	# the OVER_LIMITS result, which the game can act on, and nothing is adopted from it.
	var earlier := _earlier("manager")
	earlier.save_slot("journey", _older())
	earlier.save_slot("journey", _newer("max_values"), {"title": "Newer"})
	var m := RSaveManager.new()
	m.configure(earlier.root, 1, "1.1")
	m.store.limits = _lowered(earlier, "max_values", earlier.slot_path("journey")).limits
	m.store.run_id = "run-now"
	var events := []
	m.failed.connect(func(r: RSaveResult) -> void: events.append("failed %s %s" % [r.error_name(), r.get("over_limit")]))
	m.loaded.connect(func(r: RSaveResult) -> void: events.append("loaded " + r.slot_id))
	var r := m.load_slot("journey")
	code(r.error, _code("OVER_LIMITS"), "the manager's load")
	same(events, ["failed OVER_LIMITS max_values"], "failed is emitted with the result")
	ok(m.store.run_id == "run-now", "the run of the save is not adopted")
	events.clear()
	var raised: RSaveResult = m.call("load_slot", "journey", RSaveLimits.new()) if m.get_method_argument_count("load_slot") >= 2 else RSaveResult.new()
	ok(raised.ok and exact(raised.data, _newer("max_values")), "with the earlier limits it loads (%s)" % raised.error_name())
	same(events, ["loaded journey"], "and loaded is emitted")
	ok(m.store.run_id == "run-1", "the run of the loaded save is adopted (%s)" % m.store.run_id)
	m.free()
