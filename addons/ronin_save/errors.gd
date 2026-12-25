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
	TOO_LARGE = 3, ## The file, or its payload once decompressed, is larger than the configured limit.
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
	TOO_DEEP = 18, ## Nested deeper than the limit, or the data contains itself.
	INVALID_SLOT = 19, ## The slot id is not allowed.
	WRITE_FAILED = 20, ## The temporary file could not be written.
	VERIFY_FAILED = 21, ## The temporary file did not read back byte for byte.
	RENAME_FAILED = 22, ## A file could not be moved into place.
	NEWER_ON_DISK = 23, ## The slot holds a save from a newer version; it was not overwritten.
	INVALID_ARGUMENT = 24, ## A call was made with arguments the library cannot use.
	SIMULATED_CRASH = 25, ## A test hook stopped a write, as if the game had been killed.
}

## Codes that mean the file is damaged (as opposed to missing, newer, or a failed write).
const DAMAGE: Array[int] = [
	Code.TOO_LARGE, Code.NOT_A_SAVE, Code.TRUNCATED, Code.EXTRA_BYTES, Code.HEADER_CORRUPT,
	Code.PAYLOAD_CORRUPT, Code.DECOMPRESS_FAILED, Code.DECODE_FAILED, Code.META_INVALID,
	Code.SCHEMA_MISMATCH, Code.TOO_DEEP,
]

const _DEFAULT_MESSAGES: Dictionary[int, String] = {
	Code.OK: "",
	Code.NOT_FOUND: "There is no save in this slot.",
	Code.IO_ERROR: "The save could not be read from the disk.",
	Code.TOO_LARGE: "This save is damaged and cannot be loaded.",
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
	Code.TOO_DEEP: "This save is damaged and cannot be loaded.",
	Code.INVALID_SLOT: "That save name cannot be used.",
	Code.WRITE_FAILED: "The game could not be saved. Your previous save is safe.",
	Code.VERIFY_FAILED: "The game could not be saved. Your previous save is safe.",
	Code.RENAME_FAILED: "The game could not be saved. Your previous save is safe.",
	Code.NEWER_ON_DISK: "This slot holds a save from a newer version of the game, so it was not overwritten.",
	Code.INVALID_ARGUMENT: "The game could not be saved because of an internal error.",
	Code.SIMULATED_CRASH: "The save was interrupted.",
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
