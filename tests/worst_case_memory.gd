## Measures the memory and time that crafted save files can cost one load at the default RSaveLimits.
## Each file is built here with valid checksums (as an attacker could), then loaded through
## RSaveStore.load_slot in a fresh Godot process, so the peak that Godot's allocator counts
## (OS.get_static_memory_peak_usage, filled in by debug builds only) belongs to that load alone. It is
## not the operating system's view of the process. See SECURITY.md.
##   bash "$GODOT_ISO" --headless --path . -s res://tests/worst_case_memory.gd
## Results go to tests/worst-case-memory-last-run.txt.
extends SceneTree

const ROOT := "user://ronin_save_worst_case"
const CASES := {
	"one string of 33,000,000 characters (the payload limit is 32 MiB)": "string",
	"999,000 empty Dictionaries (the value limit is 1,000,000)": "dicts",
	"999,000 empty Arrays": "arrays",
	"650,000 Transform3D values (49 bytes each, near the payload limit)": "transforms",
}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--load":
		_load_one(args[1])
		return
	var lines := PackedStringArray()
	lines.append("Ronin Save worst-case loads - Godot %s - %s - %s" % [Engine.get_version_info()["string"], OS.get_name(),
		Time.get_datetime_string_from_system(false, true)])
	lines.append("Default limits: file %d MiB, payload %d MiB, %d values. Each load ran in its own process." % [
		RSaveLimits.new().max_file_bytes >> 20, RSaveLimits.new().max_payload_bytes >> 20, RSaveLimits.new().max_values])
	var store := RSaveStore.new(ROOT)
	for label: String in CASES:
		var kind: String = CASES[label]
		var r := store.save_slot(kind, _data(kind))
		if not r.ok:
			lines.append("%s: could not be written (%s)" % [label, r.detail])
			continue
		var out: Array = []
		# An exported game has no project folder to name (res:// is its .pck): it finds the .pck itself.
		var child := PackedStringArray(["--headless"])
		var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
		if project != "":
			child.append_array(["--path", project])
		child.append_array(["-s", "res://tests/worst_case_memory.gd", "--", "--load", kind])
		var code := OS.execute(OS.get_executable_path(), child, out, true)
		var report := ""
		for line: String in str(out[0] if out.size() > 0 else "").split("\n"):
			if line.begins_with("RESULT "):
				report = line.trim_prefix("RESULT ").strip_edges()
		lines.append("%s\n    file %d bytes; %s" % [label, r.bytes_written, report if report != "" else "the load process gave no result (exit %d)" % code])
		store.delete_slot(kind)
	for line in lines:
		print(line)
	# Kept only for a run from the project folder (in an exported game res:// is the .pck).
	if ProjectSettings.globalize_path("res://") != "":
		var f := FileAccess.open("res://tests/worst-case-memory-last-run.txt", FileAccess.WRITE)
		if f != null:
			f.store_string("\n".join(lines) + "\n")
			f.close()
	DirAccess.remove_absolute(store.slots_dir())
	DirAccess.remove_absolute(ROOT)
	quit(0)


func _load_one(kind: String) -> void:
	var store := RSaveStore.new(ROOT)
	var before := OS.get_static_memory_usage()
	var t0 := Time.get_ticks_msec()
	var r := store.load_slot(kind)
	var ms := Time.get_ticks_msec() - t0
	var peak := OS.get_static_memory_peak_usage()
	print("RESULT load %s in %d ms; peak memory %.0f MB above the %.0f MB in use before the load" % [
		"ok" if r.ok else r.error_name(), ms, (peak - before) / 1048576.0, before / 1048576.0])
	quit(0)


func _data(kind: String) -> Dictionary:
	var n := 999_000
	var a: Array = []
	match kind:
		"string":
			return {"v": "a".repeat(33_000_000)}
		"dicts":
			a.resize(n)
			for i in n:
				a[i] = {}
		"arrays":
			a.resize(n)
			for i in n:
				a[i] = []
		"transforms":
			a.resize(650_000)
			for i in a.size():
				a[i] = Transform3D()
	return {"v": a}
