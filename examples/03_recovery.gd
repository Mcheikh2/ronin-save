## Example 3: a damaged save is detected and the game recovers: first from the slot's backup, then (when
## the backup is gone too) from the newest valid autosave of the same playthrough.
##   bash "$GODOT_ISO" --headless --path . -s res://examples/03_recovery.gd
extends SceneTree

const Util := preload("res://examples/example_util.gd")


func _initialize() -> void:
	Util.clear("user://examples/recovery")
	var store := RSaveStore.new("user://examples/recovery")
	store.schema_version = 1
	store.run_id = "run-0001" # RSaveManager.new_run() makes a random one

	store.save_slot("slot-1", {"day": 4})
	store.save_slot("slot-1", {"day": 5}) # the day-4 file becomes slot-1.rsav.bak
	store.autosave({"day": 6})

	# Flip one byte of the payload (the fourth from the end of slot-1.rsav), as a bad sector would.
	_flip_payload_byte(store.slot_path("slot-1"))
	var info := store.slot_info("slot-1")
	print("slot-1 is %s: %s (%s)" % [info.status_name(), RSaveError.name_of(info.error), info.detail])

	var r := store.load_slot("slot-1")
	print("load: ok=%s, recovered from %s, data %s" % [r.ok, r.recovered_from, r.data])
	print("to the player: \"%s\"" % r.message)
	for a in r.attempts:
		print("  tried %-8s %-18s %s" % [a["source"], str(a["path"]).get_file(), a["error_name"]])
	print("damaged file moved aside: %s" % ", ".join(Array(r.quarantined).map(func(p: String) -> String: return p.get_file())))

	# Now lose both the file and its backup: the autosave of the same run stands in.
	_flip_payload_byte(store.slot_path("slot-1"))
	DirAccess.remove_absolute(store.slot_path("slot-1") + ".bak")
	r = store.load_slot("slot-1")
	print("load: ok=%s, recovered from %s, data %s" % [r.ok, r.recovered_from, r.data])
	print("to the player: \"%s\"" % r.message)
	quit(0)


func _flip_payload_byte(path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(path)
	bytes[bytes.size() - 4] = bytes[bytes.size() - 4] ^ 0xFF
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
