extends RefCounted
## Shared by the examples: start each run from an empty folder so the output is the same every time.


## Delete a folder under user://examples/ and everything in it.
static func clear(dir: String) -> void:
	if not dir.begins_with("user://examples/"):
		return
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		clear(dir.path_join(sub))
	for f in d.get_files():
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
