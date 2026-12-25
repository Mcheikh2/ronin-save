class_name RSaveError
extends RefCounted
## Error codes of Ronin Save, their names, and messages a game can show to players.
##
## Every operation returns one of these codes (0 is success). [method message] gives a sentence fit for a
## player; the developer detail of each failure is in [member RSaveResult.detail]. Replace a message with
## [method set_message] to translate it.

enum Code {
	OK = 0,
	NOT_FOUND = 1, ## No file for this slot.
	IO_ERROR = 2, ## The file exists but could not be opened or read.
	TOO_LARGE = 3, ## Data refused for its size: a save, metadata or JSON text over [RSaveLimits]. A file on disk over the limits is [constant OVER_LIMITS] instead.
	NOT_A_SAVE = 4, ## The file does not start with the Ronin Save signature.
	TRUNCATED = 5, ## The file is shorter than its header says.
	EXTRA_BYTES = 6, ## The file is longer than its header says.
	HEADER_CORRUPT = 7, ## The header, metadata or thumbnail do not match their SHA-256.
	PAYLOAD_CORRUPT = 8, ## The payload does not match its SHA-256.
	UNSUPPORTED_CONTAINER = 9, ## Written by a newer Ronin Save (container version, encoding or compression unknown).
	DECOMPRESS_FAILED = 10, ## The payload did not decompress to its stated size.
	DECODE_FAILED = 11, ## The payload is not a valid typed encoding.
	META_INVALID = 12, ## The metadata section is not valid.
	NEWER_SCHEMA = 13, ## Saved by a newer version of the game.
	NO_MIGRATION = 14, ## No migration step is registered for a version the file needs.
	MIGRATION_FAILED = 15, ## A migration step returned an error or a value that is not a Dictionary.
	SCHEMA_MISMATCH = 16, ## The data does not match the declared schema.
	UNSUPPORTED_TYPE = 17, ## A value that cannot be saved: Object, Callable, Signal, RID or Projection.
	TOO_DEEP = 18, ## Data to save nested deeper than the limit, or containing itself. A file on disk nested too deep is [constant OVER_LIMITS] instead.
	INVALID_SLOT = 19, ## The slot id is not allowed.
	WRITE_FAILED = 20, ## The temporary file could not be written.
	VERIFY_FAILED = 21, ## The temporary file did not read back byte for byte.
	RENAME_FAILED = 22, ## A file could not be moved into place.
	NEWER_ON_DISK = 23, ## The slot holds a save from a newer version; it was not overwritten.
	INVALID_ARGUMENT = 24, ## A call was made with arguments the library cannot use.
	SIMULATED_CRASH = 25, ## A test hook stopped a write, as if the game had been killed.
	## The file is larger, or holds more or deeper data, than this store's [RSaveLimits] accept, though
	## nothing shows it is damaged: typically a save written before a game update lowered a limit.
	## [member RSaveResult.over_limit] names the limit. The file keeps its slot: it is not quarantined,
	## pruned or overwritten by an autosave, and a load does not fall back past it to an older save.
	## Load it once with raised limits ([method RSaveStore.load_slot] takes them) or ask the player.
	OVER_LIMITS = 26,
	ALREADY_IMPORTED = 27, ## [method RSaveStore.import_legacy]: this legacy file was imported before, unchanged.
	SLOT_IN_USE = 28, ## [method RSaveStore.import_legacy]: the target slot already holds a save; nothing was written.
}

## Codes that mean the file is damaged (as opposed to missing, newer, over the limits, or a failed
## write). Only files that fail with one of these are moved to the quarantine folder.
const DAMAGE: Array[int] = [
	Code.NOT_A_SAVE, Code.TRUNCATED, Code.EXTRA_BYTES, Code.HEADER_CORRUPT, Code.PAYLOAD_CORRUPT,
	Code.DECOMPRESS_FAILED, Code.DECODE_FAILED, Code.META_INVALID, Code.SCHEMA_MISMATCH,
]

const _DEFAULT_MESSAGES: Dictionary[int, String] = {
	Code.OK: "",
	Code.NOT_FOUND: "There is no save in this slot.",
	Code.IO_ERROR: "The save could not be read from the disk.",
	Code.TOO_LARGE: "The game could not be saved because the save is too large. Your previous save is safe.",
	Code.NOT_A_SAVE: "This save is damaged and cannot be loaded.",
	Code.TRUNCATED: "This save is damaged and cannot be loaded.",
	Code.EXTRA_BYTES: "This save is damaged and cannot be loaded.",
	Code.HEADER_CORRUPT: "This save is damaged and cannot be loaded.",
	Code.PAYLOAD_CORRUPT: "This save is damaged and cannot be loaded.",
	Code.UNSUPPORTED_CONTAINER: "This save was made by a newer version of the game. Update the game to load it.",
	Code.DECOMPRESS_FAILED: "This save is damaged and cannot be loaded.",
	Code.DECODE_FAILED: "This save is damaged and cannot be loaded.",
	Code.META_INVALID: "This save is damaged and cannot be loaded.",
	Code.NEWER_SCHEMA: "This save was made by a newer version of the game. Update the game to load it.",
	Code.NO_MIGRATION: "This save is from an older version of the game and could not be updated.",
	Code.MIGRATION_FAILED: "This save is from an older version of the game and could not be updated.",
	Code.SCHEMA_MISMATCH: "This save is damaged and cannot be loaded.",
	Code.UNSUPPORTED_TYPE: "The game could not be saved because of an internal error.",
	Code.TOO_DEEP: "The game could not be saved because of an internal error. Your previous save is safe.",
	Code.INVALID_SLOT: "That save name cannot be used.",
	Code.WRITE_FAILED: "The game could not be saved. Your previous save is safe.",
	Code.VERIFY_FAILED: "The game could not be saved. Your previous save is safe.",
	Code.RENAME_FAILED: "The game could not be saved. Your previous save is safe.",
	Code.NEWER_ON_DISK: "This slot holds a save from a newer version of the game, so it was not overwritten.",
	Code.INVALID_ARGUMENT: "The game could not be saved because of an internal error.",
	Code.SIMULATED_CRASH: "The save was interrupted.",
	Code.OVER_LIMITS: "This save is larger than this version of the game can load. It has been kept as it is.",
	Code.ALREADY_IMPORTED: "This save was already imported.",
	Code.SLOT_IN_USE: "That save slot is already in use, so nothing was overwritten.",
}

static var _messages: Dictionary[int, String] = _DEFAULT_MESSAGES.duplicate()


## The enum name of a code, for logs and tests ("PAYLOAD_CORRUPT").
static func name_of(code: int) -> String:
	var keys: Array = Code.keys()
	var values: Array = Code.values()
	var at := values.find(code)
	return str(keys[at]) if at >= 0 else "UNKNOWN_%d" % code


## A sentence fit for a player.
static func message(code: int) -> String:
	return _messages.get(code, "Something went wrong with this save.")


## Replace the player message of a code (for translation or tone). Pass "" to restore the default.
static func set_message(code: int, text: String) -> void:
	if text == "":
		_messages[code] = _DEFAULT_MESSAGES.get(code, "")
	else:
		_messages[code] = text


## True when the code means the file itself is damaged.
static func is_damage(code: int) -> bool:
	return DAMAGE.has(code)
