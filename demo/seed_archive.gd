extends RefCounted
## Fills the demo's store with SAMPLE SAVES (demo data, made by this script, not by a player):
##
##   first-expedition  written by "game 1.0.0" in schema version 1 (no thumbnail then), so loading it
##                     runs the v1 -> v2 -> v3 migrations
##   chapter-1, chapter-2   manual saves of one expedition (run "demo-run-mara")
##   lantern-cave      saved twice, so it has a backup; then one byte of its payload is flipped on
##                     purpose, so its file really fails its check and the backup really passes
##   beta-test         written by "game 2.0.0-beta" in schema version 4, newer than this build reads
##   autosave-0..2     the autosave ring of the same expedition
##
## Playtimes are sample values given to the store; save times are the real times of the seeding run.

const Expedition := preload("res://demo/expedition.gd")

const RUN_MARA := "demo-run-mara"
const RUN_INES := "demo-run-ines"
const RUN_BETA := "demo-run-beta"


## Write the sample archive into an empty store root and return a line per file for the ledger.
static func build(store: RSaveStore) -> PackedStringArray:
	var log := PackedStringArray()
	var root := store.root
	# A v1 save from an older build of the game: same folder, older schema, no thumbnail.
	var v1 := RSaveStore.new(root)
	v1.schema_version = 1
	v1.game_version = "1.0.0"
	v1.schema = Expedition.schema_v1()
	v1.run_id = RUN_INES
	var r := v1.save_slot("first-expedition", Expedition.sample_v1(),
		{"title": "First expedition", "playtime_sec": 1520.0, "extra": {"day": 3, "party": "Ines Vale"}})
	log.append(_line(r, "schema v1, as game 1.0.0 wrote it"))

	var s := Expedition.new_state(4242, "Mara Quist")
	store.run_id = RUN_MARA
	_walk(s, 40)
	log.append(_line(store.save_slot("chapter-1", s, _info(s, "Harbour road", 760.0)), "manual"))
	_walk(s, 30)
	log.append(_line(store.autosave(s, _info(s, "Autosave", 1330.0)), "autosave"))
	_walk(s, 30)
	log.append(_line(store.autosave(s, _info(s, "Autosave", 1900.0)), "autosave"))
	_walk(s, 30)
	log.append(_line(store.save_slot("chapter-2", s, _info(s, "Marsh crossing", 2470.0)), "manual"))
	_walk(s, 30)
	log.append(_line(store.save_slot("lantern-cave", s, _info(s, "Lantern cave", 3040.0)), "manual"))
	_walk(s, 15)
	log.append(_line(store.save_slot("lantern-cave", s, _info(s, "Lantern cave", 3325.0)), "saved again; the first copy is now its .bak"))
	_walk(s, 10)
	log.append(_line(store.autosave(s, _info(s, "Autosave", 3530.0)), "autosave"))

	# A save from a newer build: schema version 4 adds weather, which this build does not know.
	var v4 := RSaveStore.new(root)
	v4.schema_version = 4
	v4.game_version = "2.0.0-beta"
	v4.run_id = RUN_BETA
	var b := Expedition.new_state(77, "Oren Hale")
	_walk(b, 60)
	b["weather"] = {"front": "squall", "hours_left": 5.5}
	log.append(_line(v4.save_slot("beta-test", b, {"title": "From the 2.0 beta", "playtime_sec": 980.0,
		"thumbnail": Expedition.render_image(b), "extra": {"day": int(b["clock"]["day"]), "party": "Oren Hale"}}), "schema v4, as game 2.0.0-beta wrote it"))

	var damage := damage_file(store.slot_path("lantern-cave"), store.limits)
	log.append("lantern-cave.rsav damaged on purpose: " + damage)
	return log


## Flip one byte in the middle of a file's payload (a real fault: the payload hash no longer matches).
## Returns what was changed, or why nothing was.
static func damage_file(path: String, limits: RSaveLimits) -> String:
	var c := RSaveContainer.from_file(path, limits, RSaveContainer.Read.HEAD)
	if c.error != RSaveError.Code.OK:
		return "not changed: the file already fails its header check (%s)" % RSaveError.name_of(c.error)
	var bytes := FileAccess.get_file_as_bytes(path)
	var start := c.header_size + c.meta_length + c.thumbnail_length
	var at := start + c.payload_length / 2
	if c.payload_length == 0 or at >= bytes.size():
		return "not changed: the file has no payload"
	var before := bytes[at]
	bytes[at] = before ^ 0xFF
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "not changed: could not open the file"
	f.store_buffer(bytes)
	f.close()
	return "byte %d of %d flipped (0x%02x to 0x%02x)" % [at, bytes.size(), before, bytes[at]]


static func _walk(s: Dictionary, steps: int) -> void:
	for i in steps:
		Expedition.step(s)


static func _info(s: Dictionary, title: String, playtime: float) -> Dictionary:
	return {"title": title, "playtime_sec": playtime, "thumbnail": Expedition.render_image(s), "extra": summary(s)}


## The slot-list summary the demo game keeps in each save's metadata.
static func summary(s: Dictionary) -> Dictionary:
	var items := 0
	for k: Variant in (s.get("inventory", {}) as Dictionary):
		items += int(s["inventory"][k])
	return {"day": int(s["clock"]["day"]), "party": str(s["party"]["name"]), "mapped": int(round(Expedition.explored_share(s) * 100.0)),
		"items": items, "steps": (s["route"] as PackedVector2Array).size() - 1}


static func _line(r: RSaveResult, what: String) -> String:
	if r.ok:
		return "%s written (%s; %d bytes)" % [r.path.get_file(), what, r.bytes_written]
	return "%s NOT written: %s %s" % [r.slot_id, r.error_name(), r.detail]
