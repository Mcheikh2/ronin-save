class_name RSaveMigrationReport
extends RefCounted
## What a migration did, or would do in a dry run: the steps, what each changed, and whether the result
## matches the game's schema.

var ok: bool = true
var error: int = RSaveError.Code.OK
var detail: String = ""
var from_version: int = 0
var to_version: int = 0
## One entry per step: {"from", "to", "label", "usec", "changes": Array[Dictionary] of RSaveDiff entries}.
var steps: Array[Dictionary] = []
## The migrated data (empty when a step failed).
var data: Dictionary = {}
## Schema problems of the migrated data (dry runs fill this; empty when it matches or no schema is set).
var problems: PackedStringArray = PackedStringArray()
## The file the report is about, when it came from a file.
var source: String = ""


func failed(code: int, why: String) -> RSaveMigrationReport:
	ok = false
	error = code
	detail = why
	data = {}
	return self


func change_count() -> int:
	var n := 0
	for s in steps:
		n += (s["changes"] as Array).size()
	return n


## A plain-text report, one line per change, for logs and the demo.
func summary() -> String:
	var lines := PackedStringArray()
	lines.append("Migration %d -> %d%s: %s" % [from_version, to_version,
		"" if source == "" else " of " + source.get_file(), "ok" if ok else "FAILED (%s)" % RSaveError.name_of(error)])
	for s in steps:
		lines.append("  step %d -> %d  %s  (%.2f ms)" % [s["from"], s["to"], s["label"], float(s["usec"]) / 1000.0])
		for c: Dictionary in s["changes"]:
			match String(c["change"]):
				"added":
					lines.append("    + %s = %s" % [c["path"], c["after"]])
				"removed":
					lines.append("    - %s (was %s)" % [c["path"], c["before"]])
				"reordered":
					lines.append("    ~ %s keys reordered" % c["path"])
				_:
					lines.append("    ~ %s: %s -> %s" % [c["path"], c["before"], c["after"]])
	if not ok:
		lines.append("  " + detail)
	for p in problems:
		lines.append("  schema: " + p)
	return "\n".join(lines)
