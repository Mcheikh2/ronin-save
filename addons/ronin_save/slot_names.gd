class_name RSaveSlotNames
extends RefCounted
## Slot ids become file names, so they are checked before use: 1 to 64 characters, none of the
## characters Windows refuses (< > : " / \ | ? * and control characters), no leading dot or space, no
## trailing dot or space, not a Windows device name (con, nul, com0 to com9, lpt0 to lpt9, and com or
## lpt with a superscript 1, 2 or 3, alone, before a dot, or followed by spaces before a dot), and not
## starting with the reserved prefix "autosave". Ids are case-insensitive: "Slot A" and "slot a" are the
## same slot, as they would be on Windows.

const MAX_LENGTH := 64
const AUTOSAVE_PREFIX := "autosave"
const _FORBIDDEN := "<>:\"/\\|?*"
# Microsoft's list of reserved names ("Naming Files, Paths, and Namespaces"), lower case.
const _DEVICES: Array[String] = ["con", "prn", "aux", "nul",
	"com0", "com1", "com2", "com3", "com4", "com5", "com6", "com7", "com8", "com9", "com¹", "com²", "com³",
	"lpt0", "lpt1", "lpt2", "lpt3", "lpt4", "lpt5", "lpt6", "lpt7", "lpt8", "lpt9", "lpt¹", "lpt²", "lpt³"]


## The file-name form of a slot id (lower case), or "" when the id is not allowed.
static func normalize(id: String) -> String:
	if id.length() < 1 or id.length() > MAX_LENGTH:
		return ""
	if id.begins_with(".") or id.begins_with(" ") or id.ends_with(".") or id.ends_with(" "):
		return ""
	for i in id.length():
		var c := id.unicode_at(i)
		if c < 32 or c == 127 or _FORBIDDEN.contains(id[i]):
			return ""
	var lower := id.to_lower()
	if _is_device(lower.get_slice(".", 0)):
		return ""
	return lower


# Windows (10 and earlier) ignores spaces after a device name: "con .txt" is the console.
static func _is_device(stem: String) -> bool:
	return _DEVICES.has(stem.to_lower().rstrip(" "))


## True for an id a game may use for a manual slot.
static func is_valid(id: String) -> bool:
	var n := normalize(id)
	return n != "" and not n.begins_with(AUTOSAVE_PREFIX)


## Turn text a player typed into a valid id: forbidden characters become "-", edges are trimmed,
## device names get "-save" after the name ("con.txt" gives "con-save.txt"), the reserved prefix gets
## "save-", long names are cut. Empty text gives "save".
static func from_title(text: String) -> String:
	var out := ""
	for i in text.length():
		var c := text.unicode_at(i)
		out += "-" if (c < 32 or c == 127 or _FORBIDDEN.contains(text[i])) else text[i]
	out = out.strip_edges().lstrip(". ").rstrip(". ")
	out = out.left(MAX_LENGTH).rstrip(". ")
	if out == "":
		return "save"
	# The device check looks at the part before the first dot, so the mark goes right after the device
	# word: "con.txt-save" would still be the device "con" ("con .txt" becomes "con-save .txt").
	var stem := out.get_slice(".", 0)
	if _is_device(stem):
		var word := stem.rstrip(" ")
		out = (word + "-save" + out.substr(word.length())).left(MAX_LENGTH).rstrip(". ")
	if out.to_lower().begins_with(AUTOSAVE_PREFIX):
		out = ("save-" + out).left(MAX_LENGTH).rstrip(". ")
	return out
