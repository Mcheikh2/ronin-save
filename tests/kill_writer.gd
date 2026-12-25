extends SceneTree
## The writer process of test_atomic.gd's kill test: saves one slot over and over (each save about
## 1.6 MB of payload) until the test kills it. Not a test by itself.


func _initialize() -> void:
	var dir := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dir="):
			dir = arg.trim_prefix("--dir=")
	if dir == "":
		quit(2)
		return
	var store := RSaveStore.new(dir)
	store.schema_version = 3
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var ballast := PackedFloat32Array()
	ballast.resize(400000)
	for i in ballast.size():
		ballast[i] = rng.randf()
	var start := store.load_slot("victim")
	var n := int(start.data.get("counter", 0)) if start.ok else 0
	while true:
		n += 1
		if store.save_slot("victim", {"counter": n, "ballast": ballast, "note": "save number %d" % n}).ok:
			var f := FileAccess.open(dir.path_join("progress.txt"), FileAccess.WRITE)
			if f != null:
				f.store_string(str(n))
				f.close()
