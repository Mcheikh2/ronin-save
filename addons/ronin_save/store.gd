class_name RSaveStore
extends RefCounted
## Versioned save slots on disk: manual slots, a rotating set of autosaves, migrations, schema checks
## and recovery. Works without the scene tree; [RSaveManager] wraps it as an autoload with signals.
##
## [codeblock]
## var store := RSaveStore.new("user://saves")
## store.schema_version = 3
## store.game_version = "1.2.0"
## store.migrations.add(1, "items -> inventory", _v1_to_v2).add(2, "pixels -> cells", _v2_to_v3)
## store.schema = MY_SCHEMA
## var r := store.save_slot("chapter-3", state, {"title": "Chapter 3: Lanterns", "playtime_sec": 754.0})
## var back := store.load_slot("chapter-3")   # falls back to the backup, then to an autosave
## [/codeblock]
##
## Folder layout under [member root]:
## [codeblock]
## slots/<id>.rsav        manual slots (plus .rsav.bak, and .rsav.tmp only while a write is running)
## autosave/autosave-N.rsav   the autosave ring, N = 0 .. autosave_count - 1
## quarantine/*.damaged   damaged files moved aside, the newest keep_quarantined kept
## [/codeblock]

const EXTENSION := ".rsav"

enum Sort { SAVED_NEWEST, SAVED_OLDEST, TITLE, PLAYTIME, CREATED_NEWEST, SLOT_ID }

## Folder of this store.
var root: String = "user://ronin_save"
## The schema version this game writes and reads. Older files are migrated, newer ones refused.
var schema_version: int = 1
## Recorded in every file's metadata.
var game_version: String = ""
var encoding: int = RSaveContainer.Encoding.BINARY
## Default chosen by measurement (docs/BENCHMARKS.md).
var compression: int = RSaveContainer.Compression.ZSTD
## Number of files in the autosave ring.
var autosave_count: int = 3
## The current playthrough. Recovery from autosaves uses only autosaves with the same run id.
var run_id: String = ""
var migrations: RSaveMigrations = RSaveMigrations.new()
## The shape of the current schema version; checked on load (and on save when validate_on_save).
var schema: RSaveSchema = null
var limits: RSaveLimits = RSaveLimits.new()
## Refuse to write data that does not match [member schema], so a bad save never replaces a good one.
var validate_on_save: bool = true
## When a slot's run cannot be told (its file and backup are both unreadable), allow recovery from the
## newest autosave of any run. Off by default: the valid autosaves are listed in
## [member RSaveResult.alternatives] for the game to offer instead.
var recover_from_other_runs: bool = false
## How many damaged files the quarantine folder keeps.
var keep_quarantined: int = 8
## Test hooks for the atomic writer; leave null.
var faults: RSaveFaults = null

# A quarantined file's name: <file>.<YYYYMMDDTHHMMSS, UTC>[-n].damaged (RSaveAtomicWriter.quarantine).
static var _quarantine_name := RegEx.create_from_string("\\.([0-9]{8}T[0-9]{6})(?:-([0-9]+))?\\.damaged$")


func _init(root_dir: String = "user://ronin_save") -> void:
	root = root_dir


func slots_dir() -> String:
	return root.path_join("slots")


func autosave_dir() -> String:
	return root.path_join("autosave")


func quarantine_dir() -> String:
	return root.path_join("quarantine")


## The file of a manual slot or autosave id, or "" when the id is not allowed.
func slot_path(slot_id: String) -> String:
	var id := RSaveSlotNames.normalize(slot_id)
	if id == "":
		return ""
	if id.begins_with(RSaveSlotNames.AUTOSAVE_PREFIX):
		var n := _autosave_index(id)
		return autosave_dir().path_join("autosave-%d%s" % [n, EXTENSION]) if n >= 0 else ""
	return slots_dir().path_join(id + EXTENSION)


# ------------------------------------------------------------------------------------------------ save

## Save data (a Dictionary) to a manual slot. info may hold "title", "playtime_sec", "extra"
## (a small Dictionary for the slot list), "thumbnail" (an Image or PNG bytes), "run_id" and
## "overwrite_newer" (true to replace a save written by a newer version).
func save_slot(slot_id: String, data: Dictionary, info: Dictionary = {}) -> RSaveResult:
	var t0 := Time.get_ticks_usec()
	var r := RSaveResult.new()
	r.slot_id = slot_id
	var id := RSaveSlotNames.normalize(slot_id)
	if id == "" or id.begins_with(RSaveSlotNames.AUTOSAVE_PREFIX):
		return _done(r, RSaveError.Code.INVALID_SLOT, "slot id \"%s\" is not allowed (see RSaveSlotNames)" % slot_id.left(80), t0)
	r.slot_id = id
	return _write(r, slots_dir().path_join(id + EXTENSION), data, info, RSaveMeta.KIND_MANUAL, 0, t0)


## Save data to the autosave ring. The oldest (or a damaged) autosave is replaced; the newest is never
## the one written, and manual slots are never touched. An entry that holds a save of a newer version
## (left by a later build of the game) is passed over while another entry can be used; when every
## entry holds one, the result is NEWER_ON_DISK (unless info has overwrite_newer = true).
func autosave(data: Dictionary, info: Dictionary = {}) -> RSaveResult:
	var t0 := Time.get_ticks_usec()
	var r := RSaveResult.new()
	var heads := _autosave_heads(true)
	var next_sequence := 1
	for h in heads:
		if h["ok"]:
			next_sequence = maxi(next_sequence, int(h["sequence"]) + 1)
	var target := -1
	for h in heads:
		if not h["exists"]:
			target = h["index"]
			break
	if target < 0:
		for h in heads:
			if not h["ok"] and not h["newer"]:
				target = h["index"]
				break
	if target < 0:
		target = _oldest_autosave(heads, false)
	if target < 0:
		target = _oldest_autosave(heads, true)
	r.slot_id = "autosave-%d" % target
	return _write(r, autosave_dir().path_join("autosave-%d%s" % [target, EXTENSION]), data, info, RSaveMeta.KIND_AUTOSAVE, next_sequence, t0)


func _write(r: RSaveResult, path: String, data: Dictionary, info: Dictionary, kind: String, sequence: int, t0: int) -> RSaveResult:
	r.path = path
	_settle(path)
	if schema_version < 1:
		return _done(r, RSaveError.Code.INVALID_ARGUMENT, "schema_version must be 1 or more", t0)
	if validate_on_save and schema != null:
		var problems := schema.validate(data, 5)
		if not problems.is_empty():
			return _done(r, RSaveError.Code.SCHEMA_MISMATCH, "refused to save data that does not match the schema: " + "; ".join(problems), t0)
	var codec := _codec()
	var raw := PackedByteArray()
	if encoding == RSaveContainer.Encoding.JSON:
		var text := codec.to_json(data)
		raw = text.to_utf8_buffer()
	else:
		raw = codec.to_binary(data)
	if codec.error != RSaveError.Code.OK:
		return _done(r, codec.error, codec.error_detail, t0)
	if raw.size() > limits.max_payload_bytes:
		return _done(r, RSaveError.Code.TOO_LARGE, "the data encodes to %d bytes, over the limit of %d" % [raw.size(), limits.max_payload_bytes], t0)
	var now := Time.get_unix_time_from_system()
	var meta := RSaveMeta.new()
	meta.created_unix = now
	var old := RSaveContainer.from_file(path, limits, RSaveContainer.Read.HEAD)
	if old.error == RSaveError.Code.OK:
		if old.schema_version > schema_version and not info.get("overwrite_newer", false):
			return _done(r, RSaveError.Code.NEWER_ON_DISK, "%s holds schema version %d, newer than %d" % [path.get_file(), old.schema_version, schema_version], t0)
		var old_meta := _meta_of(old)
		if old_meta != null:
			meta.created_unix = old_meta.created_unix
			meta.save_count = old_meta.save_count
	elif old.error == RSaveError.Code.UNSUPPORTED_CONTAINER and not info.get("overwrite_newer", false):
		return _done(r, RSaveError.Code.NEWER_ON_DISK, "%s was written by a newer Ronin Save (%s)" % [path.get_file(), old.error_detail], t0)
	meta.title = str(info.get("title", r.slot_id)).left(RSaveMeta.MAX_TITLE)
	meta.kind = kind
	var given_time: Variant = info.get("playtime_sec", 0.0)
	var playtime := float(given_time) if (given_time is float or given_time is int) else 0.0
	meta.playtime_sec = playtime if is_finite(playtime) and playtime > 0.0 else 0.0
	meta.saved_unix = now
	meta.game_version = game_version
	meta.schema_version = schema_version
	meta.run_id = str(info.get("run_id", run_id))
	meta.sequence = sequence
	meta.save_count += 1
	var extra: Variant = info.get("extra", {})
	meta.extra = extra if extra is Dictionary else {}
	var meta_bytes := codec.to_binary(meta.to_dict())
	if codec.error != RSaveError.Code.OK:
		return _done(r, RSaveError.Code.INVALID_ARGUMENT, "metadata: " + codec.error_detail, t0)
	if meta_bytes.size() > limits.max_meta_bytes:
		return _done(r, RSaveError.Code.INVALID_ARGUMENT, "metadata is %d bytes, over the limit of %d" % [meta_bytes.size(), limits.max_meta_bytes], t0)
	var thumb := PackedByteArray()
	var given: Variant = info.get("thumbnail", null)
	if given is Image:
		thumb = RSaveThumbnail.encode(given)
	elif given is PackedByteArray and not (given as PackedByteArray).is_empty():
		if not RSaveThumbnail.is_well_formed(given):
			return _done(r, RSaveError.Code.INVALID_ARGUMENT, "the thumbnail bytes are not a PNG of at most %d x %d" % [RSaveThumbnail.MAX_SIDE, RSaveThumbnail.MAX_SIDE], t0)
		thumb = given
	if thumb.size() > limits.max_thumbnail_bytes:
		return _done(r, RSaveError.Code.INVALID_ARGUMENT, "the thumbnail is %d bytes, over the limit of %d" % [thumb.size(), limits.max_thumbnail_bytes], t0)
	var file := RSaveContainer.pack(schema_version, encoding, compression, meta_bytes, thumb, raw)
	if file.size() > limits.max_file_bytes:
		return _done(r, RSaveError.Code.TOO_LARGE, "the file would be %d bytes, over the limit of %d" % [file.size(), limits.max_file_bytes], t0)
	var writer := RSaveAtomicWriter.new()
	writer.faults = faults
	var err := writer.write(path, file, _is_good_file, quarantine_dir())
	if writer.quarantined_path != "":
		r.quarantined.append(writer.quarantined_path)
		_prune_quarantine()
	if err != RSaveError.Code.OK:
		return _done(r, err, writer.error_detail, t0)
	r.meta = meta
	r.bytes_written = file.size()
	r.detail = "%d bytes (%s payload, %s)" % [file.size(), RSaveContainer.encoding_name(encoding), RSaveContainer.compression_name(file[13])]
	return _done(r, RSaveError.Code.OK, r.detail, t0)


# ------------------------------------------------------------------------------------------------ load

## Load a slot (manual id or autosave id). When the slot's file is damaged or missing, the backup is
## tried, then the autosaves of the same run, newest first. A recovered load reports where the data
## came from in [member RSaveResult.recovered_from] and moves the damaged file to the quarantine.
func load_slot(slot_id: String) -> RSaveResult:
	var t0 := Time.get_ticks_usec()
	var r := RSaveResult.new()
	r.slot_id = slot_id
	var path := slot_path(slot_id)
	if path == "":
		return _done(r, RSaveError.Code.INVALID_SLOT, "slot id \"%s\" is not allowed" % slot_id.left(80), t0)
	r.slot_id = RSaveSlotNames.normalize(slot_id)
	var bak := path + ".bak"
	var primary := read_file(path)
	_note(r, "file", path, primary)
	if primary.ok:
		return _adopt(r, primary, "", t0)
	if primary.error == RSaveError.Code.NEWER_SCHEMA or primary.error == RSaveError.Code.UNSUPPORTED_CONTAINER:
		return _done(r, primary.error, primary.detail, t0)
	if (primary.error == RSaveError.Code.NOT_FOUND or RSaveError.is_damage(primary.error)) and FileAccess.file_exists(path + ".tmp"):
		# A save was interrupted after its temporary file was written (a left-over temporary file is always
		# from the latest write to this slot). If it passes every check it is the newest complete save:
		# move the slot's damaged file aside, finish the rename and use it.
		var pending := read_file(path + ".tmp")
		_note(r, "unfinished write", path + ".tmp", pending)
		if pending.ok:
			if _quarantine_if_damaged(r, path, primary.error) and DirAccess.rename_absolute(path + ".tmp", path) == OK:
				pending.path = path
			return _adopt(r, pending, "unfinished write", t0)
	var backup := read_file(bak)
	_note(r, "backup", bak, backup)
	if primary.error == RSaveError.Code.NOT_FOUND and backup.error == RSaveError.Code.NOT_FOUND:
		return _done(r, RSaveError.Code.NOT_FOUND, "no save in slot %s" % r.slot_id, t0)
	if backup.ok:
		if _quarantine_if_damaged(r, path, primary.error):
			_restore(bak, path)
		return _adopt(r, backup, "backup", t0)
	# An autosave stands in only for a slot of the same playthrough: the run id comes from whichever of
	# the slot's files still has a checked header. Other valid autosaves are listed as alternatives.
	var slot_run: Variant = _run_of(path)
	if slot_run == null:
		slot_run = _run_of(bak)
	var same_run_known := slot_run != null and str(slot_run) != ""
	var is_autosave := r.slot_id.begins_with(RSaveSlotNames.AUTOSAVE_PREFIX)
	for h in _autosave_heads_newest_first():
		if not h["ok"] or (is_autosave and h["path"] == path):
			continue
		var usable: bool = (same_run_known and h["run_id"] == slot_run) or recover_from_other_runs
		if not usable:
			r.alternatives.append("autosave-%d" % h["index"])
			continue
		var auto := read_file(h["path"])
		_note(r, "autosave-%d" % h["index"], h["path"], auto)
		if auto.ok:
			_quarantine_if_damaged(r, path, primary.error)
			return _adopt(r, auto, "autosave-%d" % h["index"], t0)
	var code := primary.error if primary.error != RSaveError.Code.NOT_FOUND else backup.error
	var why := primary.detail if primary.error != RSaveError.Code.NOT_FOUND else backup.detail
	return _done(r, code, why, t0)


## Load the newest autosave that passes every check (falling back to older ones).
func load_autosave() -> RSaveResult:
	var t0 := Time.get_ticks_usec()
	var r := RSaveResult.new()
	r.slot_id = "autosave"
	var heads := _autosave_heads_newest_first()
	var newest := ""
	var first_error := RSaveError.Code.NOT_FOUND
	var first_detail := "no autosave yet"
	for h in heads:
		if not h["exists"]:
			continue
		if newest == "":
			newest = "autosave-%d" % h["index"]
		var one := read_file(h["path"])
		_note(r, "autosave-%d" % h["index"], h["path"], one)
		if one.ok:
			r.slot_id = "autosave-%d" % h["index"]
			return _adopt(r, one, "" if r.slot_id == newest else r.slot_id, t0)
		if first_error == RSaveError.Code.NOT_FOUND:
			first_error = one.error
			first_detail = one.detail
	for h in heads:
		var bak: String = h["path"] + ".bak"
		if not FileAccess.file_exists(bak):
			continue
		var one := read_file(bak)
		_note(r, "autosave-%d backup" % h["index"], bak, one)
		if one.ok:
			r.slot_id = "autosave-%d" % h["index"]
			return _adopt(r, one, "autosave-%d backup" % h["index"], t0)
	return _done(r, first_error, first_detail, t0)


## Read one file with every check, migration and schema validation, without any recovery. Use it for
## files outside the store (a fixture, a save a player shared).
func read_file(path: String) -> RSaveResult:
	var r := RSaveResult.new()
	r.path = path
	var c := RSaveContainer.from_file(path, limits, RSaveContainer.Read.FULL)
	if c.error != RSaveError.Code.OK:
		return _fail(r, c.error, c.error_detail)
	return _decode(r, c)


## The same as [method read_file] for a file already in memory.
func read_bytes(bytes: PackedByteArray) -> RSaveResult:
	var r := RSaveResult.new()
	var c := RSaveContainer.from_bytes(bytes, limits, RSaveContainer.Read.FULL)
	if c.error != RSaveError.Code.OK:
		return _fail(r, c.error, c.error_detail)
	return _decode(r, c)


func _decode(r: RSaveResult, c: RSaveContainer) -> RSaveResult:
	r.meta = _meta_of(c)
	if r.meta == null:
		return _fail(r, RSaveError.Code.META_INVALID, "the metadata section is not valid")
	if c.schema_version > schema_version:
		return _fail(r, RSaveError.Code.NEWER_SCHEMA, "saved with schema version %d; this game reads up to %d" % [c.schema_version, schema_version])
	if c.schema_version < 1:
		return _fail(r, RSaveError.Code.META_INVALID, "schema version 0")
	var codec := _codec()
	var value: Variant = null
	if c.encoding == RSaveContainer.Encoding.JSON:
		var text: Variant = RSaveCodec.utf8_to_string(c.raw_payload)
		if text == null:
			return _fail(r, RSaveError.Code.DECODE_FAILED, "the JSON payload is not valid UTF-8")
		value = codec.from_json(text)
	else:
		value = codec.from_binary(c.raw_payload)
	if codec.error != RSaveError.Code.OK:
		return _fail(r, codec.error, codec.error_detail)
	if not value is Dictionary:
		return _fail(r, RSaveError.Code.DECODE_FAILED, "the saved data is %s, not a Dictionary" % RSaveCodec.type_label(typeof(value)))
	var data: Dictionary = value
	if c.schema_version < schema_version:
		var report := migrations.run(data, c.schema_version, schema_version)
		if not report.ok:
			return _fail(r, report.error, report.detail)
		data = report.data
		r.migrated_from = c.schema_version
	if schema != null:
		var problems := schema.validate(data, 5)
		if not problems.is_empty():
			return _fail(r, RSaveError.Code.SCHEMA_MISMATCH, "; ".join(problems))
	r.ok = true
	r.data = data
	return r


## What migrating a slot's file would do, without writing anything.
func dry_run(slot_id: String) -> RSaveMigrationReport:
	var path := slot_path(slot_id)
	if path == "":
		var bad := RSaveMigrationReport.new()
		return bad.failed(RSaveError.Code.INVALID_SLOT, "slot id \"%s\" is not allowed" % slot_id.left(80))
	return dry_run_file(path)


## What migrating a file would do, without writing anything: the steps, what each changes, and the
## schema problems the result would have.
func dry_run_file(path: String) -> RSaveMigrationReport:
	var report := RSaveMigrationReport.new()
	report.source = path
	var c := RSaveContainer.from_file(path, limits, RSaveContainer.Read.FULL)
	if c.error != RSaveError.Code.OK:
		return report.failed(c.error, c.error_detail)
	report.from_version = c.schema_version
	report.to_version = schema_version
	if c.schema_version > schema_version:
		return report.failed(RSaveError.Code.NEWER_SCHEMA, "saved with schema version %d; this game reads up to %d" % [c.schema_version, schema_version])
	var codec := _codec()
	var value: Variant = codec.from_binary(c.raw_payload) if c.encoding == RSaveContainer.Encoding.BINARY \
		else codec.from_json(str(RSaveCodec.utf8_to_string(c.raw_payload)))
	if codec.error != RSaveError.Code.OK or not value is Dictionary:
		return report.failed(codec.error if codec.error != RSaveError.Code.OK else RSaveError.Code.DECODE_FAILED, codec.error_detail)
	var run := migrations.run(value, c.schema_version, schema_version, true)
	run.source = path
	if run.ok and schema != null:
		run.problems = schema.validate(run.data, 20)
	return run


# ------------------------------------------------------------------------------------------------ list

## Every manual slot (and, with include_autosaves, every autosave), sorted. With verify_payload, each
## payload is also checked against its SHA-256 (streamed, a few milliseconds per megabyte).
func list_slots(sort: int = Sort.SAVED_NEWEST, include_autosaves: bool = true, verify_payload: bool = true) -> Array[RSaveSlotInfo]:
	var out: Array[RSaveSlotInfo] = []
	var ids := {}
	var dir := DirAccess.open(slots_dir())
	if dir != null:
		for file in dir.get_files():
			var id := ""
			if file.ends_with(EXTENSION):
				id = file.trim_suffix(EXTENSION)
			elif file.ends_with(EXTENSION + ".bak"):
				id = file.trim_suffix(EXTENSION + ".bak")
			elif file.ends_with(EXTENSION + ".tmp"):
				id = file.trim_suffix(EXTENSION + ".tmp")
			if id != "" and RSaveSlotNames.normalize(id) == id and not id.begins_with(RSaveSlotNames.AUTOSAVE_PREFIX):
				ids[id] = true
	for id: String in ids:
		out.append(slot_info(id, verify_payload))
	if include_autosaves:
		for i in autosave_count:
			var p := autosave_dir().path_join("autosave-%d%s" % [i, EXTENSION])
			if FileAccess.file_exists(p) or FileAccess.file_exists(p + ".bak") or FileAccess.file_exists(p + ".tmp"):
				out.append(slot_info("autosave-%d" % i, verify_payload))
	out.sort_custom(_sorter(sort))
	return out


## The list entry of one slot.
func slot_info(slot_id: String, verify_payload: bool = true) -> RSaveSlotInfo:
	var info := RSaveSlotInfo.new()
	info.slot_id = RSaveSlotNames.normalize(slot_id)
	info.path = slot_path(slot_id)
	info.kind = RSaveMeta.KIND_AUTOSAVE if info.slot_id.begins_with(RSaveSlotNames.AUTOSAVE_PREFIX) else RSaveMeta.KIND_MANUAL
	if info.path == "":
		info.status = RSaveSlotInfo.Status.DAMAGED
		info.error = RSaveError.Code.INVALID_SLOT
		return info
	var mode := RSaveContainer.Read.CHECK if verify_payload else RSaveContainer.Read.HEAD
	var c := RSaveContainer.from_file(info.path, limits, mode)
	var bak_path := info.path + ".bak"
	info.has_backup = FileAccess.file_exists(bak_path)
	var b: RSaveContainer = null
	if (c.error == RSaveError.Code.NOT_FOUND or RSaveError.is_damage(c.error)) and FileAccess.file_exists(info.path + ".tmp"):
		# An unfinished write: load_slot finishes it when the temporary file passes every check.
		var t := RSaveContainer.from_file(info.path + ".tmp", limits, RSaveContainer.Read.CHECK)
		if t.error == RSaveError.Code.OK and t.schema_version <= schema_version:
			b = t
			info.backup_ok = true
	if b == null and info.has_backup:
		b = RSaveContainer.from_file(bak_path, limits, mode)
		info.backup_ok = b.error == RSaveError.Code.OK and b.schema_version <= schema_version
	info.error = c.error
	info.detail = c.error_detail
	var source := c
	if c.error == RSaveError.Code.OK:
		info.status = RSaveSlotInfo.Status.NEWER if c.schema_version > schema_version else RSaveSlotInfo.Status.OK
		info.file_size = c.file_size
	elif c.error == RSaveError.Code.UNSUPPORTED_CONTAINER:
		info.status = RSaveSlotInfo.Status.NEWER
	else:
		info.status = RSaveSlotInfo.Status.RECOVERABLE if info.backup_ok else RSaveSlotInfo.Status.DAMAGED
		info.file_size = c.file_size
		if b != null and b.error == RSaveError.Code.OK:
			source = b
			info.meta_from_backup = true
	if source.error == RSaveError.Code.OK or (source == c and c.error == RSaveError.Code.PAYLOAD_CORRUPT):
		# A payload-only failure still has a verified header, metadata and thumbnail.
		info.meta = _meta_of(source)
		info.thumbnail = source.thumbnail
		info.schema_version = source.schema_version
		info.needs_migration = source.schema_version < schema_version
		info.encoding = source.encoding
		info.compression = source.compression
		info.payload_length = source.payload_length
		info.raw_length = source.raw_length
		info.payload_sha256 = source.payload_sha256.hex_encode()
		info.header_sha256 = source.header_sha256.hex_encode()
	return info


# ------------------------------------------------------------------------------------- copy and delete

## Copy a slot (or an autosave) to a manual slot. The source must pass every check; its payload is
## not decoded and is stored again with the same encoding and compression, with new metadata: the new
## title (or "<title> (copy)"), a new creation time, and the original save time, playtime and run.
func copy_slot(from_id: String, to_id: String, new_title: String = "") -> RSaveResult:
	var t0 := Time.get_ticks_usec()
	var r := RSaveResult.new()
	r.slot_id = to_id
	var src := slot_path(from_id)
	var dst_id := RSaveSlotNames.normalize(to_id)
	if src == "" or dst_id == "" or dst_id.begins_with(RSaveSlotNames.AUTOSAVE_PREFIX):
		return _done(r, RSaveError.Code.INVALID_SLOT, "cannot copy \"%s\" to \"%s\"" % [from_id.left(40), to_id.left(40)], t0)
	var dst := slots_dir().path_join(dst_id + EXTENSION)
	if dst == src:
		return _done(r, RSaveError.Code.INVALID_ARGUMENT, "a slot cannot be copied onto itself", t0)
	r.slot_id = dst_id
	r.path = dst
	var c := RSaveContainer.from_file(src, limits, RSaveContainer.Read.FULL)
	if c.error != RSaveError.Code.OK:
		return _done(r, c.error, c.error_detail, t0)
	var meta := _meta_of(c)
	if meta == null:
		return _done(r, RSaveError.Code.META_INVALID, "the source metadata is not valid", t0)
	if _holds_newer(dst):
		return _done(r, RSaveError.Code.NEWER_ON_DISK, "%s holds a save of a newer version" % dst.get_file(), t0)
	meta.title = (new_title if new_title != "" else "%s (copy)" % meta.title).left(RSaveMeta.MAX_TITLE)
	meta.kind = RSaveMeta.KIND_MANUAL
	meta.created_unix = Time.get_unix_time_from_system()
	meta.sequence = 0
	meta.save_count = 1
	var codec := _codec()
	var meta_bytes := codec.to_binary(meta.to_dict())
	var file := RSaveContainer.pack(c.schema_version, c.encoding, c.compression, meta_bytes, c.thumbnail, c.raw_payload)
	var writer := RSaveAtomicWriter.new()
	writer.faults = faults
	var err := writer.write(dst, file, _is_good_file, quarantine_dir())
	if writer.quarantined_path != "":
		r.quarantined.append(writer.quarantined_path)
		_prune_quarantine()
	if err != RSaveError.Code.OK:
		return _done(r, err, writer.error_detail, t0)
	r.meta = meta
	r.bytes_written = file.size()
	return _done(r, RSaveError.Code.OK, "copied %s to %s" % [src.get_file(), dst.get_file()], t0)


## Delete a slot: its file, its backup and any leftover temporary file. Returns
## [enum RSaveError.Code] (NOT_FOUND when there was nothing to delete).
func delete_slot(slot_id: String) -> int:
	var path := slot_path(slot_id)
	if path == "":
		return RSaveError.Code.INVALID_SLOT
	var found := false
	for p in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(p):
			found = true
			if DirAccess.remove_absolute(p) != OK:
				return RSaveError.Code.IO_ERROR
	return RSaveError.Code.OK if found else RSaveError.Code.NOT_FOUND


# ---------------------------------------------------------------------------------------- JSON form

## Export a slot's file as a readable JSON document (the exact JSON form of RSaveCodec) for debugging:
## {"slot", "schema_version", "meta", "data"}. The data is exported as stored, not migrated. The text
## is in [member RSaveResult.text].
func export_json(slot_id: String) -> RSaveResult:
	var t0 := Time.get_ticks_usec()
	var r := RSaveResult.new()
	r.slot_id = slot_id
	var path := slot_path(slot_id)
	if path == "":
		return _done(r, RSaveError.Code.INVALID_SLOT, "slot id \"%s\" is not allowed" % slot_id.left(80), t0)
	r.path = path
	var c := RSaveContainer.from_file(path, limits, RSaveContainer.Read.FULL)
	if c.error != RSaveError.Code.OK:
		return _done(r, c.error, c.error_detail, t0)
	var meta := _meta_of(c)
	var codec := _codec()
	var value: Variant = codec.from_binary(c.raw_payload) if c.encoding == RSaveContainer.Encoding.BINARY \
		else codec.from_json(str(RSaveCodec.utf8_to_string(c.raw_payload)))
	if codec.error != RSaveError.Code.OK:
		return _done(r, codec.error, codec.error_detail, t0)
	var doc := {"slot": RSaveSlotNames.normalize(slot_id), "schema_version": c.schema_version,
		"meta": meta.to_dict() if meta != null else {}, "data": value}
	r.text = codec.to_json(doc)
	r.meta = meta
	return _done(r, codec.error, codec.error_detail if codec.error != RSaveError.Code.OK else "exported %s" % path.get_file(), t0)


## Write a JSON document made by [method export_json] (possibly edited by hand) into a manual slot. Older
## schema versions are migrated; the result must match the schema.
func import_json(slot_id: String, text: String) -> RSaveResult:
	var t0 := Time.get_ticks_usec()
	var r := RSaveResult.new()
	r.slot_id = slot_id
	var codec := _codec()
	var doc: Variant = codec.from_json(text)
	if codec.error != RSaveError.Code.OK:
		return _done(r, codec.error, codec.error_detail, t0)
	if not doc is Dictionary or not (doc as Dictionary).get("data") is Dictionary or not (doc as Dictionary).get("schema_version") is int:
		return _done(r, RSaveError.Code.DECODE_FAILED, "not an export document ({\"schema_version\": int, \"data\": Dictionary})", t0)
	var data: Dictionary = doc["data"]
	var version: int = doc["schema_version"]
	if version > schema_version:
		return _done(r, RSaveError.Code.NEWER_SCHEMA, "the document is schema version %d; this game reads up to %d" % [version, schema_version], t0)
	if version < schema_version:
		var report := migrations.run(data, version, schema_version)
		if not report.ok:
			return _done(r, report.error, report.detail, t0)
		data = report.data
	var info := {}
	var meta_dict: Variant = (doc as Dictionary).get("meta", {})
	if meta_dict is Dictionary:
		var m := RSaveMeta.from_dict(meta_dict)
		if m != null:
			info = {"title": m.title, "playtime_sec": m.playtime_sec, "extra": m.extra, "run_id": m.run_id}
	var saved := save_slot(slot_id, data, info)
	saved.migrated_from = version if version < schema_version else 0
	return saved


# --------------------------------------------------------------------------------------------- helpers

func _codec() -> RSaveCodec:
	var c := RSaveCodec.new()
	c.max_depth = limits.max_depth
	c.max_values = limits.max_values
	return c


func _meta_of(c: RSaveContainer) -> RSaveMeta:
	var codec := _codec()
	var d: Variant = codec.from_binary(c.meta_bytes)
	if codec.error != RSaveError.Code.OK or not d is Dictionary:
		return null
	return RSaveMeta.from_dict(d)


## Finish a write the game was stopped in the middle of: when a slot's file is missing but its
## temporary file passes every check, rename the temporary file into place.
func _settle(path: String) -> void:
	var tmp := path + ".tmp"
	if not FileAccess.file_exists(path) and FileAccess.file_exists(tmp) and _is_good_file(tmp):
		DirAccess.rename_absolute(tmp, path)


## A file is a good save to keep as the backup when its header and payload pass their checks.
func _is_good_file(path: String) -> bool:
	return RSaveContainer.from_file(path, limits, RSaveContainer.Read.CHECK).error == RSaveError.Code.OK


## The run id in a file's checked header, or null when the header cannot be trusted.
func _run_of(path: String) -> Variant:
	var c := RSaveContainer.from_file(path, limits, RSaveContainer.Read.HEAD)
	if c.error != RSaveError.Code.OK:
		return null
	var m := _meta_of(c)
	return m.run_id if m != null else null


## The autosave ring entries: index, path, exists, ok, newer, sequence, run_id. With verify_payload the
## payloads are checked too (autosave() does, so that a damaged entry is the one replaced first).
## "newer" marks an entry that _write would refuse to replace (see _holds_newer).
func _autosave_heads(verify_payload: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var mode := RSaveContainer.Read.CHECK if verify_payload else RSaveContainer.Read.HEAD
	for i in maxi(1, autosave_count):
		var p := autosave_dir().path_join("autosave-%d%s" % [i, EXTENSION])
		var h := {"index": i, "path": p, "exists": FileAccess.file_exists(p), "ok": false, "newer": false, "sequence": -1, "run_id": ""}
		if h["exists"]:
			var c := RSaveContainer.from_file(p, limits, mode)
			var m := _meta_of(c) if c.error == RSaveError.Code.OK else null
			if m != null:
				h["ok"] = true
				h["sequence"] = m.sequence
				h["run_id"] = m.run_id
				h["newer"] = c.schema_version > schema_version
			else:
				h["newer"] = _holds_newer(p)
		out.append(h)
	return out


## The index of the ring entry with the lowest sequence among the entries whose "newer" flag equals
## newer (a damaged or unreadable one first), or -1 when there is none.
static func _oldest_autosave(heads: Array[Dictionary], newer: bool) -> int:
	var target := -1
	var oldest := 0x7FFFFFFFFFFFFFFF
	for h in heads:
		if h["exists"] and h["newer"] == newer and int(h["sequence"]) < oldest:
			oldest = int(h["sequence"])
			target = h["index"]
	return target


## True when the file at path holds a save that _write refuses to replace without overwrite_newer: one
## of a newer schema version, or one written by a newer Ronin Save. Reads the checked header only.
func _holds_newer(path: String) -> bool:
	var old := RSaveContainer.from_file(path, limits, RSaveContainer.Read.HEAD)
	if old.error == RSaveError.Code.UNSUPPORTED_CONTAINER:
		return true
	return old.error == RSaveError.Code.OK and old.schema_version > schema_version


func _autosave_heads_newest_first() -> Array[Dictionary]:
	var heads := _autosave_heads()
	heads.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["ok"] != b["ok"]:
			return a["ok"]
		return int(a["sequence"]) > int(b["sequence"]))
	return heads


static func _autosave_index(id: String) -> int:
	var tail := id.trim_prefix(RSaveSlotNames.AUTOSAVE_PREFIX + "-")
	if tail == id or not tail.is_valid_int() or str(tail.to_int()) != tail:
		return -1
	return tail.to_int()


func _note(r: RSaveResult, source: String, path: String, one: RSaveResult) -> void:
	r.attempts.append({"source": source, "path": path, "error": one.error, "error_name": one.error_name(), "detail": one.detail if not one.ok else "ok"})


func _adopt(r: RSaveResult, from: RSaveResult, recovered_from: String, t0: int) -> RSaveResult:
	r.data = from.data
	r.meta = from.meta
	r.path = from.path
	r.migrated_from = from.migrated_from
	r.recovered_from = recovered_from
	r.ok = true
	r.error = RSaveError.Code.OK
	if recovered_from == "":
		r.message = ""
		r.detail = "loaded %s%s" % [from.path.get_file(), "" if from.migrated_from == 0 else " (migrated from schema version %d)" % from.migrated_from]
	elif recovered_from == "unfinished write":
		r.message = "The game stopped while saving. That save was complete and has been loaded."
		r.detail = "the slot's file was missing or damaged; the checked temporary file of an interrupted save was used"
	elif recovered_from == "backup":
		r.message = "Your latest save could not be read. The previous save of this slot was restored."
		r.detail = "the slot's file failed (%s); loaded its backup" % r.attempts[0]["error_name"]
	else:
		var when := from.meta.saved_text() if from.meta != null else "an earlier time"
		r.message = "Your save could not be read. The game was restored from the autosave of %s." % when
		r.detail = "the slot's file and backup failed; loaded %s" % recovered_from
	r.elapsed_usec = Time.get_ticks_usec() - t0
	return r


## After a recovery, move the slot's own file to the quarantine folder when it is damaged (not when it
## is merely unreadable for another reason, such as a missing migration). Returns true when the slot's
## file name is free afterwards.
func _quarantine_if_damaged(r: RSaveResult, path: String, code: int) -> bool:
	if not FileAccess.file_exists(path):
		return true
	if not RSaveError.is_damage(code):
		return false
	var moved := RSaveAtomicWriter.quarantine(path, quarantine_dir())
	if moved == "":
		return false
	r.quarantined.append(moved)
	_prune_quarantine()
	return true


## Put a checked copy of a recovered backup back under the slot's own name, so that the slot is whole
## again (listing, copying and exporting use that file). The backup stays where it is.
func _restore(from_path: String, to_path: String) -> void:
	if FileAccess.file_exists(to_path):
		return
	var bytes := FileAccess.get_file_as_bytes(from_path)
	if bytes.is_empty():
		return
	var writer := RSaveAtomicWriter.new()
	writer.write(to_path, bytes, _is_good_file, quarantine_dir())


## Keep the keep_quarantined files most recently moved to quarantine and delete the rest. The order is
## the time written in each name (when the file was quarantined), not the modified time: a rename keeps
## the modified time of the damaged save, which can be older than every file already there, and the
## file just quarantined must not be the one deleted.
func _prune_quarantine() -> void:
	var dir := DirAccess.open(quarantine_dir())
	if dir == null:
		return
	var keep := maxi(0, keep_quarantined)
	var files: Array[String] = []
	for f in dir.get_files():
		if f.ends_with(".damaged"):
			files.append(f)
	if files.size() <= keep:
		return
	var order := {}
	for f in files:
		var m := _quarantine_name.search(f)
		var stamp := m.get_string(1) if m != null else "00000000T000000"
		var n := m.get_string(2).to_int() if m != null and m.get_string(2) != "" else 1
		order[f] = "%s-%09d-%020d" % [stamp, n, FileAccess.get_modified_time(quarantine_dir().path_join(f))]
	files.sort_custom(func(a: String, b: String) -> bool: return order[a] < order[b])
	for i in files.size() - keep:
		DirAccess.remove_absolute(quarantine_dir().path_join(files[i]))


func _fail(r: RSaveResult, code: int, detail: String) -> RSaveResult:
	r.ok = false
	r.error = code
	r.detail = detail
	r.message = RSaveError.message(code)
	return r


func _done(r: RSaveResult, code: int, detail: String, t0: int) -> RSaveResult:
	r.ok = code == RSaveError.Code.OK
	r.error = code
	r.detail = detail
	if not r.ok:
		r.message = RSaveError.message(code)
		r.data = {}
	r.elapsed_usec = Time.get_ticks_usec() - t0
	return r


static func _sorter(sort: int) -> Callable:
	match sort:
		Sort.SAVED_OLDEST:
			return func(a: RSaveSlotInfo, b: RSaveSlotInfo) -> bool: return _saved(a) < _saved(b)
		Sort.TITLE:
			return func(a: RSaveSlotInfo, b: RSaveSlotInfo) -> bool: return a.title().naturalnocasecmp_to(b.title()) < 0
		Sort.PLAYTIME:
			return func(a: RSaveSlotInfo, b: RSaveSlotInfo) -> bool: return _playtime(a) > _playtime(b)
		Sort.CREATED_NEWEST:
			return func(a: RSaveSlotInfo, b: RSaveSlotInfo) -> bool: return _created(a) > _created(b)
		Sort.SLOT_ID:
			return func(a: RSaveSlotInfo, b: RSaveSlotInfo) -> bool: return a.slot_id.naturalnocasecmp_to(b.slot_id) < 0
	return func(a: RSaveSlotInfo, b: RSaveSlotInfo) -> bool: return _saved(a) > _saved(b)


static func _saved(i: RSaveSlotInfo) -> float:
	return i.meta.saved_unix if i.meta != null else -1.0


static func _created(i: RSaveSlotInfo) -> float:
	return i.meta.created_unix if i.meta != null else -1.0


static func _playtime(i: RSaveSlotInfo) -> float:
	return i.meta.playtime_sec if i.meta != null else -1.0
