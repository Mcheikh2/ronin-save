class_name RSaveAtomicWriter
extends RefCounted
## Writes a save so that, whatever moment the game is killed at, a complete and checked save of that
## slot remains on disk.
##
## 1. The bytes go to [code]<file>.tmp[/code] in the same folder, are flushed and the file is closed.
## 2. The temporary file is read back and must equal the bytes byte for byte (so its checksums hold).
## 3. If a previous save exists and passes its checks, the old [code].bak[/code] is removed and the
##    previous save is renamed to [code].bak[/code]. A previous file that fails its checks is moved to
##    the quarantine folder instead, so a damaged file never becomes the backup.
## 4. The temporary file is renamed to the target.
##
## No step renames onto an existing file. Reports from reading the engine source say that on Windows
## Godot's rename deletes the target first, which would make such a rename non-atomic; this order never
## needs it. Between any two steps the folder holds a good save under the target name or under
## [code].bak[/code], and [method RSaveStore.load_slot] looks in both. If the final rename fails, the
## backup is moved back.
##
## Limits: GDScript cannot ask the operating system to flush its own cache to the disk (no fsync), so
## the guarantee covers a game that crashes or is killed, not a power cut.

const STAGES: Array[String] = [
	"temp_opened", "temp_written", "temp_closed", "verified", "old_backup_removed",
	"target_moved_to_backup", "damaged_target_quarantined", "committed",
]

var faults: RSaveFaults = null
var error: int = RSaveError.Code.OK
var error_detail: String = ""
## True when this write turned the previous save into the backup.
var backup_made: bool = false
## Where a damaged previous save was moved, or "".
var quarantined_path: String = ""


## Write bytes to path. target_is_good(path) -> bool decides whether the file already at path is a
## good save (it becomes the backup) or a damaged one (it goes to quarantine_dir).
func write(path: String, bytes: PackedByteArray, target_is_good: Callable, quarantine_dir: String) -> int:
	error = RSaveError.Code.OK
	error_detail = ""
	backup_made = false
	quarantined_path = ""
	if faults != null:
		faults.stages.clear()
	var dir_err := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if dir_err != OK:
		return _fail(RSaveError.Code.WRITE_FAILED, "could not create the folder (error %d)" % dir_err)
	var tmp := path + ".tmp"
	var bak := path + ".bak"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return _fail(RSaveError.Code.WRITE_FAILED, "could not open %s (error %d)" % [tmp.get_file(), FileAccess.get_open_error()])
	if _crash_at("temp_opened"):
		f.close()
		return _crashed()
	if faults != null and faults.torn_write_bytes >= 0:
		f.store_buffer(bytes.slice(0, faults.torn_write_bytes))
		f.close()
		return _crashed()
	f.store_buffer(bytes)
	if _crash_at("temp_written"):
		f.close()
		return _crashed()
	f.flush()
	var write_err := f.get_error()
	if faults != null and faults.fail_flush:
		write_err = ERR_FILE_CANT_WRITE
	f.close()
	if write_err != OK:
		DirAccess.remove_absolute(tmp)
		return _fail(RSaveError.Code.WRITE_FAILED, "writing %s failed (error %d)" % [tmp.get_file(), write_err])
	if _crash_at("temp_closed"):
		return _crashed()
	var back := FileAccess.get_file_as_bytes(tmp)
	if faults != null and faults.corrupt_read_back and not back.is_empty():
		back[back.size() / 2] ^= 0x01
	if back != bytes:
		DirAccess.remove_absolute(tmp)
		return _fail(RSaveError.Code.VERIFY_FAILED, "the temporary file read back as %d bytes that differ from the %d written" % [back.size(), bytes.size()])
	if _crash_at("verified"):
		return _crashed()
	if FileAccess.file_exists(path):
		if target_is_good.call(path):
			if FileAccess.file_exists(bak):
				if DirAccess.remove_absolute(bak) != OK:
					DirAccess.remove_absolute(tmp)
					return _fail(RSaveError.Code.RENAME_FAILED, "could not remove the old backup %s" % bak.get_file())
				if _crash_at("old_backup_removed"):
					return _crashed()
			if DirAccess.rename_absolute(path, bak) != OK:
				DirAccess.remove_absolute(tmp)
				return _fail(RSaveError.Code.RENAME_FAILED, "could not move the previous save to %s" % bak.get_file())
			backup_made = true
			if _crash_at("target_moved_to_backup"):
				return _crashed()
		else:
			quarantined_path = quarantine(path, quarantine_dir)
			if quarantined_path == "":
				DirAccess.remove_absolute(tmp)
				return _fail(RSaveError.Code.RENAME_FAILED, "could not move the damaged previous save aside")
			if _crash_at("damaged_target_quarantined"):
				return _crashed()
	var rename_err := FAILED if (faults != null and faults.fail_commit_rename) else DirAccess.rename_absolute(tmp, path)
	if rename_err != OK:
		if backup_made and not FileAccess.file_exists(path):
			DirAccess.rename_absolute(bak, path)
			backup_made = false
		DirAccess.remove_absolute(tmp)
		return _fail(RSaveError.Code.RENAME_FAILED, "could not move the new save into place (error %d)" % rename_err)
	if _crash_at("committed"):
		return _crashed()
	return RSaveError.Code.OK


## Move a file into the quarantine folder under a unique name. Returns the new path, or "" on failure.
static func quarantine(path: String, quarantine_dir: String) -> String:
	if DirAccess.make_dir_recursive_absolute(quarantine_dir) != OK:
		return ""
	var stamp := Time.get_datetime_string_from_system(true).replace(":", "").replace("-", "")
	var base := "%s.%s" % [path.get_file(), stamp]
	var dest := quarantine_dir.path_join(base + ".damaged")
	var n := 1
	while FileAccess.file_exists(dest):
		n += 1
		dest = quarantine_dir.path_join("%s-%d.damaged" % [base, n])
	if DirAccess.rename_absolute(path, dest) != OK:
		return ""
	return dest


func _crash_at(stage: String) -> bool:
	return faults != null and faults.reached(stage)


func _crashed() -> int:
	return _fail(RSaveError.Code.SIMULATED_CRASH, "a test stopped the write after stage %s" % (faults.stages[-1] if not faults.stages.is_empty() else "start"))


func _fail(code: int, detail: String) -> int:
	error = code
	error_detail = detail
	return code
