class_name RSaveMigrations
extends RefCounted
## The game's migration steps. Step N turns the data of a version-N save into version N+1; a save of
## version 1 loaded by a game at version 4 runs steps 1, 2 and 3 in order.
##
## A step is a Callable that receives a deep copy of the data (a Dictionary) and returns the new
## Dictionary, or a String that says why the data cannot be migrated. Steps never see the file: they
## are pure functions of the data, which is what makes a dry run possible.
##
## [codeblock]
## store.migrations.add(1, "Items list becomes an inventory with counts", func(d: Dictionary) -> Variant:
##     var inv := {}
##     for item: String in d["items"]:
##         inv[StringName(item)] = int(inv.get(StringName(item), 0)) + 1
##     d.erase("items")
##     d["inventory"] = inv
##     return d)
## [/codeblock]

var _steps: Dictionary[int, Callable] = {}
var _labels: Dictionary[int, String] = {}


## Register the step from version from_version to from_version + 1. Returns self for chaining.
## Registering a version twice replaces the earlier step (and warns).
func add(from_version: int, label: String, step: Callable) -> RSaveMigrations:
	if from_version < 1:
		push_warning("Ronin Save: migration steps start at version 1, got %d" % from_version)
		return self
	if _steps.has(from_version):
		push_warning("Ronin Save: migration step %d -> %d was registered twice; the later one is kept" % [from_version, from_version + 1])
	_steps[from_version] = step
	_labels[from_version] = label
	return self


func has_step(from_version: int) -> bool:
	return _steps.has(from_version)


## Versions with a registered step, ascending.
func versions() -> Array[int]:
	var out: Array[int] = []
	out.assign(_steps.keys())
	out.sort()
	return out


func label_of(from_version: int) -> String:
	return _labels.get(from_version, "")


## Run the steps from from_version up to to_version on a copy of data. With record_changes, each step
## records what it changed (for dry runs and logs). The input is never modified.
func run(data: Dictionary, from_version: int, to_version: int, record_changes: bool = false) -> RSaveMigrationReport:
	var report := RSaveMigrationReport.new()
	report.from_version = from_version
	report.to_version = to_version
	var current: Dictionary = data.duplicate(true)
	if from_version > to_version:
		return report.failed(RSaveError.Code.NEWER_SCHEMA, "the data is version %d, newer than %d" % [from_version, to_version])
	for v in range(from_version, to_version):
		if not _steps.has(v):
			return report.failed(RSaveError.Code.NO_MIGRATION, "no migration step from version %d to %d is registered" % [v, v + 1])
		var before: Dictionary = current.duplicate(true) if record_changes else {}
		var t0 := Time.get_ticks_usec()
		var out: Variant = _steps[v].call(current.duplicate(true))
		var usec := Time.get_ticks_usec() - t0
		if out is String:
			return report.failed(RSaveError.Code.MIGRATION_FAILED, "step %d -> %d (%s): %s" % [v, v + 1, _labels.get(v, ""), out])
		if not out is Dictionary:
			return report.failed(RSaveError.Code.MIGRATION_FAILED, "step %d -> %d (%s) returned %s, not a Dictionary" % [v, v + 1, _labels.get(v, ""), type_string(typeof(out))])
		current = out
		var step := {"from": v, "to": v + 1, "label": _labels.get(v, ""), "usec": usec, "changes": []}
		if record_changes:
			step["changes"] = RSaveDiff.diff(before, current, 100)
		report.steps.append(step)
	report.data = current
	return report
