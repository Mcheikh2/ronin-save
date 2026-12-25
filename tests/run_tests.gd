## Headless test runner:
##   bash "$GODOT_ISO" --headless --path . -s res://tests/run_tests.gd
## Runs every test_* method of every suite on a fresh instance with a fresh folder under
## user://ronin_save_tests/. Any engine or script error a test did not declare fails it (captured with
## a Godot 4.5 Logger). Prints one line per test, writes the report to tests/last-run.txt and exits
## with the number of failed tests (0 when everything passed).
## Pass "-- --only=<word>" to run only the tests whose suite or name contains the word, or
## "-- --suites=res://a.gd,res://b.gd" to run other suite files. Both skip writing tests/last-run.txt.
## The run starts on the first frame, once the scene tree is running, so a test may add nodes to the
## tree and await frames (the demo's input test does).
extends SceneTree

const SUITES: Array[String] = [
	"res://tests/test_codec.gd",
	"res://tests/test_container.gd",
	"res://tests/test_atomic.gd",
	"res://tests/test_schema.gd",
	"res://tests/test_migration.gd",
	"res://tests/test_store.gd",
	"res://tests/test_limits.gd",
	"res://tests/test_legacy.gd",
	"res://tests/test_manager.gd",
	"res://tests/test_demo.gd",
	"res://tests/test_fuzz.gd",
	"res://tests/test_package.gd",
]
const TestCase := preload("res://tests/test_case.gd")


class ErrorTrap:
	extends Logger
	var errors := PackedStringArray()
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
			error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		mutex.lock()
		errors.append("%s (%s:%d %s)" % [rationale if rationale != "" else code, file.get_file(), line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if not error:
			return
		mutex.lock()
		errors.append(message.strip_edges())
		mutex.unlock()

	func take() -> PackedStringArray:
		mutex.lock()
		var out := errors.duplicate()
		errors.clear()
		mutex.unlock()
		return out


var _trap := ErrorTrap.new()
var _lines := PackedStringArray()


func _initialize() -> void:
	OS.add_logger(_trap)
	_run.call_deferred()


func _run() -> void:
	var only := ""
	var suites: Array[String] = SUITES.duplicate()
	var partial := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
			partial = true
		elif arg.begins_with("--suites="):
			suites.assign(arg.trim_prefix("--suites=").split(",", false))
			partial = true
	var started := Time.get_ticks_usec()
	_emit("Ronin Save tests - Godot %s - %s - %s" % [Engine.get_version_info()["string"], OS.get_name(),
		Time.get_datetime_string_from_system(false, true)])
	TestCase.wipe(TestCase.TEST_ROOT)
	var passed := 0
	var failed := 0
	for suite_path in suites:
		var script: GDScript = load(suite_path)
		var suite_name := suite_path.get_file().get_basename().trim_prefix("test_")
		if script == null or not script.can_instantiate():
			failed += 1
			_emit("FAIL  %s  (the suite does not load: %s)" % [suite_name, ", ".join(_trap.take()).left(300)])
			continue
		for m in script.get_script_method_list():
			var name: String = m["name"]
			if not name.begins_with("test_"):
				continue
			if only != "" and not (suite_name.contains(only) or name.contains(only)):
				continue
			var t: TestCase = script.new()
			t.dir = TestCase.TEST_ROOT.path_join(suite_name).path_join(name)
			DirAccess.make_dir_recursive_absolute(t.dir)
			_trap.take()
			var t0 := Time.get_ticks_usec()
			await t.call(name)
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			var engine_errors := _trap.take()
			var problems := t.failures.duplicate()
			if engine_errors.size() > t.allowed_engine_errors:
				for e in engine_errors:
					problems.append("engine error: " + e)
			if problems.is_empty():
				passed += 1
				_emit("PASS  %s / %s  (%.0f ms)" % [suite_name, name, ms])
			else:
				failed += 1
				_emit("FAIL  %s / %s  (%.0f ms)" % [suite_name, name, ms])
				for p in problems.slice(0, 12):
					_emit("        - " + p)
				if problems.size() > 12:
					_emit("        - ... %d more" % (problems.size() - 12))
			for n in t.notes:
				_emit("        note: " + n)
			if not engine_errors.is_empty() and engine_errors.size() <= t.allowed_engine_errors:
				_emit("        note: %d engine message(s) this test provokes on purpose, e.g. %s" % [engine_errors.size(), engine_errors[0].left(120)])
			if problems.is_empty():
				TestCase.wipe(t.dir)
	var seconds := (Time.get_ticks_usec() - started) / 1_000_000.0
	_emit("Summary: %d passed, %d failed (%.1f s)" % [passed, failed, seconds])
	if failed == 0:
		TestCase.wipe(TestCase.TEST_ROOT)
	# The report is kept only for a run from the project folder. In an exported game res:// is the .pck
	# (globalize_path gives ""), and a write to res:// would land in the working folder instead.
	if not partial and ProjectSettings.globalize_path("res://") != "":
		var f := FileAccess.open("res://tests/last-run.txt", FileAccess.WRITE)
		if f != null:
			f.store_string("\n".join(_lines) + "\n")
			f.close()
	quit(failed)


func _emit(line: String) -> void:
	_lines.append(line)
	print(line)
