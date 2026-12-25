## Example 1: save a game state to a slot and load it back, with the result object of every call.
##   bash "$GODOT_ISO" --headless --path . -s res://examples/01_save_and_load.gd
extends SceneTree

const Util := preload("res://examples/example_util.gd")


func _initialize() -> void:
	Util.clear("user://examples/save_and_load")
	var store := RSaveStore.new("user://examples/save_and_load")
	store.schema_version = 1
	store.game_version = "0.1.0"

	# Anything made of plain data can be saved: ints and floats (every bit kept), strings, StringName,
	# vectors, colours, transforms, typed arrays and dictionaries, packed arrays. Objects are refused.
	var state := {
		"player": {"name": "Ines", "pos": Vector2(12.5, -3.25), "hp": 87, "speed": 0.1 + 0.2},
		"inventory": {"rope": 2, "lamp oil": 3} as Dictionary[String, int],
		"visited": PackedByteArray([1, 1, 0, 1]),
		"seed": 9007199254740993, # 2^53 + 1: JSON would round it, this format does not
	}
	var saved := store.save_slot("slot-1", state, {"title": "Harbour, day 3", "playtime_sec": 754.0})
	print("save: ok=%s, bytes_written=%d, detail \"%s\"" % [saved.ok, saved.bytes_written, saved.detail])

	var loaded := store.load_slot("slot-1")
	if not loaded.ok:
		print("load failed: %s (%s)" % [loaded.message, loaded.detail])
		quit(1)
		return
	print("load: ok=%s, title \"%s\", played %s" % [loaded.ok, loaded.meta.title, loaded.meta.playtime_text()])
	print("identical to what was saved: %s" % RSaveDiff.equal(loaded.data, state))
	print("seed came back as %d, speed as %s" % [loaded.data["seed"], RSaveCodec.float_bits_hex(loaded.data["player"]["speed"])])

	for info in store.list_slots():
		print("slot list: %s  \"%s\"  %s  schema v%d  %s" % [info.slot_id, info.title(), info.status_name(),
			info.schema_version, RSaveContainer.compression_name(info.compression)])
	quit(0)
