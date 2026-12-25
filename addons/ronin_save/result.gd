class_name RSaveResult
extends RefCounted
## The outcome of a save, load, copy or import. Every call returns one; none throws or crashes.
##
## [codeblock]
## var r := RoninSave.load_slot("chapter-3")
## if not r.ok:
##     show_notice(r.message)          # a sentence fit for players
##     push_warning(r.detail)          # what went wrong, for developers
## elif r.recovered_from != "":
##     show_notice(r.message)          # "Your latest save could not be read. The previous save of this slot was restored."
## apply_state(r.data)
## [/codeblock]

var ok: bool = false
## [enum RSaveError.Code]; 0 when ok.
var error: int = RSaveError.Code.OK
var slot_id: String = ""
## The file the data came from or went to.
var path: String = ""
## The loaded data (migrated to the current schema version).
var data: Dictionary = {}
var meta: RSaveMeta = null
## A sentence fit for players.
var message: String = ""
## What went wrong, or where the data came from, for developers and logs.
var detail: String = ""
## "" when the slot's own file was used; "backup" or an autosave id ("autosave-1") after recovery.
var recovered_from: String = ""
## The schema version of the file before migration; 0 when no migration ran.
var migrated_from: int = 0
## Every file tried while loading, in order: {"source", "path", "error", "error_name", "detail"}.
var attempts: Array[Dictionary] = []
## Damaged files moved to the quarantine folder by this call.
var quarantined: PackedStringArray = PackedStringArray()
## Valid autosaves the game may offer when nothing could be recovered automatically.
var alternatives: PackedStringArray = PackedStringArray()
## With [constant RSaveError.Code.OVER_LIMITS]: the [RSaveLimits] property the file is over
## ("max_file_bytes", "max_payload_bytes", "max_meta_bytes", "max_thumbnail_bytes", "max_depth" or
## "max_values"); "" otherwise. [member path] is the file, and [member meta] its metadata when its
## header could be checked.
var over_limit: String = ""
## Text output of [method RSaveStore.export_json].
var text: String = ""
var bytes_written: int = 0
var elapsed_usec: int = 0


func error_name() -> String:
	return RSaveError.name_of(error)


func was_recovered() -> bool:
	return ok and recovered_from != ""


func _to_string() -> String:
	if ok:
		return "RSaveResult(ok %s%s)" % [slot_id, "" if recovered_from == "" else ", recovered from " + recovered_from]
	return "RSaveResult(%s %s: %s)" % [error_name(), slot_id, detail]
