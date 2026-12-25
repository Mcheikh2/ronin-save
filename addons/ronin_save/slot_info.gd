class_name RSaveSlotInfo
extends RefCounted
## One entry of [method RSaveStore.list_slots]: what a slot list shows, read from the header, metadata
## and thumbnail without decoding the payload.

enum Status {
	OK, ## The slot's file passed every check.
	DAMAGED, ## The slot's file failed a check and no backup passes.
	RECOVERABLE, ## The slot's file is damaged or missing, but its backup passes.
	NEWER, ## Written by a newer game or library; it is left alone.
	## Over this store's [RSaveLimits] ([member over_limit] names the limit), though not damaged: a load
	## stops here with [constant RSaveError.Code.OVER_LIMITS]. The file is kept as it is. Shown also when
	## the slot's file is damaged or missing and its backup (or unfinished write) is over the limits.
	OVER_LIMITS,
}

var slot_id: String = ""
## "manual" or "autosave".
var kind: String = RSaveMeta.KIND_MANUAL
var path: String = ""
var status: int = Status.OK
## The check that failed ([enum RSaveError.Code]), 0 when OK.
var error: int = RSaveError.Code.OK
var detail: String = ""
## With status [constant Status.OVER_LIMITS]: the [RSaveLimits] property the save is over; "" otherwise.
var over_limit: String = ""
## Metadata of the slot's file, or of its backup when the file itself is damaged. Null when neither
## can be read.
var meta: RSaveMeta = null
## True when [member meta] and [member thumbnail] came from the backup.
var meta_from_backup: bool = false
var file_size: int = 0
var has_backup: bool = false
var backup_ok: bool = false
var schema_version: int = 0
var needs_migration: bool = false
var encoding: int = 0
var compression: int = 0
var payload_length: int = 0
var raw_length: int = 0
## Hex digests from the header.
var payload_sha256: String = ""
var header_sha256: String = ""
## PNG bytes, empty when the save has no thumbnail. Decode with [method RSaveThumbnail.decode].
var thumbnail: PackedByteArray = PackedByteArray()


func status_name() -> String:
	return str(Status.keys()[status])


func title() -> String:
	if meta != null and meta.title != "":
		return meta.title
	return slot_id
