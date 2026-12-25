## Example 2: a save format that changed twice. A file written by version 1 of a game is checked with a
## dry run (what would change, nothing written) and then loaded, migrated in memory to version 3.
##   bash "$GODOT_ISO" --headless --path . -s res://examples/02_migrations.gd
extends SceneTree

const Util := preload("res://examples/example_util.gd")


## v1 -> v2: "gold" becomes "coins" and a "bank" appears. A step returns the new Dictionary, or a
## String saying why the data cannot be migrated (the load then fails cleanly with MIGRATION_FAILED).
static func v1_to_v2(d: Dictionary) -> Variant:
	if not d.get("gold") is int:
		return "gold is missing or not an int"
	d["coins"] = d["gold"]
	d.erase("gold")
	d["bank"] = 0
	return d


## v2 -> v3: the position becomes a Vector2i.
static func v2_to_v3(d: Dictionary) -> Variant:
	if not d.get("x") is int or not d.get("y") is int:
		return "x and y must be ints"
	d["pos"] = Vector2i(d["x"], d["y"])
	d.erase("x")
	d.erase("y")
	return d


func _initialize() -> void:
	var root := "user://examples/migrations"
	Util.clear(root)
	# Version 1 of the game writes a save.
	var old_game := RSaveStore.new(root)
	old_game.schema_version = 1
	old_game.game_version = "1.0.0"
	old_game.save_slot("campaign", {"gold": 120, "x": 4, "y": 9}, {"title": "Old campaign"})

	# Version 3 of the game: the migrations and the shape of the current data.
	var game := RSaveStore.new(root)
	game.schema_version = 3
	game.game_version = "3.0.0"
	game.migrations.add(1, "gold becomes coins; a bank account", v1_to_v2).add(2, "position as Vector2i", v2_to_v3)
	game.schema = RSaveSchema.dict({
		"coins": RSaveSchema.integer().between(0, 1_000_000),
		"bank": RSaveSchema.integer().between(0, 1_000_000),
		"pos": RSaveSchema.of_type(TYPE_VECTOR2I),
	})

	var report := game.dry_run("campaign")
	print(report.summary())

	var r := game.load_slot("campaign")
	print("loaded: ok=%s, migrated from schema v%d: %s" % [r.ok, r.migrated_from, r.data])

	# A file from a newer game is refused, never half-read.
	var newer := RSaveStore.new(root)
	newer.schema_version = 4
	newer.save_slot("from-the-future", {"coins": 1, "bank": 0, "pos": Vector2i.ZERO, "weather": "rain"})
	var refused := game.load_slot("from-the-future")
	print("newer file: ok=%s, %s: \"%s\"" % [refused.ok, refused.error_name(), refused.message])
	quit(0)
