## Example 4: the autoload front end (RSaveManager) with its signals, as a game would use it. In a game,
## register res://addons/ronin_save/save_manager.gd as an autoload (this project names it RoninSave) and
## call it from anywhere. Here a manager is created by hand so the example runs on its own:
##   bash "$GODOT_ISO" --headless --path . -s res://examples/04_autoload.gd
extends SceneTree

const Util := preload("res://examples/example_util.gd")


func _initialize() -> void:
	Util.clear("user://examples/autoload")
	var saves := RSaveManager.new()
	root.add_child(saves)
	saves.configure("user://examples/autoload", 1, "1.0.0")
	saves.saved.connect(func(r: RSaveResult) -> void: print("signal saved: %s (%d bytes)" % [r.slot_id, r.bytes_written]))
	saves.loaded.connect(func(r: RSaveResult) -> void: print("signal loaded: %s" % r.slot_id))
	saves.recovered.connect(func(r: RSaveResult) -> void: print("signal recovered: %s from %s; tell the player: %s" % [r.slot_id, r.recovered_from, r.message]))
	saves.failed.connect(func(r: RSaveResult) -> void: print("signal failed: %s %s; tell the player: %s" % [r.slot_id, r.error_name(), r.message]))
	saves.slots_changed.connect(func() -> void: print("signal slots_changed"))

	saves.new_run() # a new playthrough: fresh run id, playtime from zero
	saves.playtime_sec = 42.0
	saves.save_slot("slot-1", {"level": 3}, {"title": "Level 3", "extra": {"level": 3}})
	saves.autosave({"level": 3})
	var r := saves.load_slot("slot-1")
	print("loaded level %d, playtime now %.1f s, run %s" % [r.data["level"], saves.playtime_sec, saves.store.run_id])
	saves.load_slot("no-such-slot")
	saves.save_slot("con", {}) # a Windows device name: refused before touching the disk
	saves.queue_free()
	quit(0)
