class_name RSaveMeta
extends RefCounted
## What a slot list shows about a save. It lives in its own checked section of the file, so listing
## slots never decodes a payload.

const KIND_MANUAL := "manual"
const KIND_AUTOSAVE := "autosave"
const MAX_TITLE := 200

## Shown in slot lists. Defaults to the slot id.
var title: String = ""
## "manual" or "autosave".
var kind: String = KIND_MANUAL
var playtime_sec: float = 0.0
## Unix time of the first save to this slot (kept when the slot is overwritten).
var created_unix: float = 0.0
## Unix time of this save.
var saved_unix: float = 0.0
var game_version: String = ""
var schema_version: int = 0
## Identifies one playthrough; recovery from autosaves only uses autosaves of the same run.
var run_id: String = ""
## Increases with every autosave across the ring; the newest autosave has the highest.
var sequence: int = 0
## How many times this slot has been written.
var save_count: int = 0
## The game's own summary for its slot list ({"chapter": "Lantern Valley", "level": 7}).
var extra: Dictionary = {}
## How many values the payload holds, counted as a load of this file counts them against
## [member RSaveLimits.max_values] (for the JSON form, the larger of that and its commas and brackets).
## Written by the library; -1 in files written before Ronin Save 0.2.0.
var payload_values: int = -1
## How deep the payload nests, counted as a load counts it against [member RSaveLimits.max_depth].
## Written by the library; -1 in files written before Ronin Save 0.2.0.
var payload_depth: int = -1

const _TYPES: Dictionary[String, int] = {
	"title": TYPE_STRING, "kind": TYPE_STRING, "playtime_sec": TYPE_FLOAT, "created_unix": TYPE_FLOAT,
	"saved_unix": TYPE_FLOAT, "game_version": TYPE_STRING, "schema_version": TYPE_INT, "run_id": TYPE_STRING,
	"sequence": TYPE_INT, "save_count": TYPE_INT, "extra": TYPE_DICTIONARY, "payload_values": TYPE_INT,
	"payload_depth": TYPE_INT,
}


## The metadata as stored. payload_values and payload_depth are left out while they are -1 (not
## recorded), so metadata without them keeps the layout of earlier versions.
func to_dict() -> Dictionary:
	var d := {
		"title": title, "kind": kind, "playtime_sec": playtime_sec, "created_unix": created_unix,
		"saved_unix": saved_unix, "game_version": game_version, "schema_version": schema_version,
		"run_id": run_id, "sequence": sequence, "save_count": save_count, "extra": extra,
	}
	if payload_values >= 0:
		d["payload_values"] = payload_values
	if payload_depth >= 0:
		d["payload_depth"] = payload_depth
	return d


## Build from a decoded metadata section. Returns null when a known field has the wrong type or an
## impossible value; unknown fields are ignored (a newer library may add some).
static func from_dict(d: Dictionary) -> RSaveMeta:
	for k: String in _TYPES:
		if d.has(k) and typeof(d[k]) != _TYPES[k]:
			return null
	var m := RSaveMeta.new()
	m.title = d.get("title", "")
	m.kind = d.get("kind", KIND_MANUAL)
	m.playtime_sec = d.get("playtime_sec", 0.0)
	m.created_unix = d.get("created_unix", 0.0)
	m.saved_unix = d.get("saved_unix", 0.0)
	m.game_version = d.get("game_version", "")
	m.schema_version = d.get("schema_version", 0)
	m.run_id = d.get("run_id", "")
	m.sequence = d.get("sequence", 0)
	m.save_count = d.get("save_count", 0)
	m.extra = d.get("extra", {})
	m.payload_values = d.get("payload_values", -1)
	m.payload_depth = d.get("payload_depth", -1)
	if m.kind != KIND_MANUAL and m.kind != KIND_AUTOSAVE:
		return null
	if m.title.length() > MAX_TITLE or not is_finite(m.playtime_sec) or m.playtime_sec < 0.0:
		return null
	if not is_finite(m.created_unix) or not is_finite(m.saved_unix) or m.sequence < 0 or m.save_count < 0:
		return null
	if m.payload_values < -1 or m.payload_depth < -1:
		return null
	return m


## Playtime as H:MM:SS.
func playtime_text() -> String:
	var s := int(playtime_sec)
	return "%d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60]


## Save time as "YYYY-MM-DD HH:MM" in the player's local time.
func saved_text() -> String:
	return _local(saved_unix)


func created_text() -> String:
	return _local(created_unix)


static func _local(unix: float) -> String:
	if unix <= 0.0:
		return "not recorded"
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	return Time.get_datetime_string_from_unix_time(int(unix) + bias, true).left(16)
