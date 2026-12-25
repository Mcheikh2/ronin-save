extends "res://tests/test_case.gd"
## The demo: its sample archive (demo/seed_archive.gd), whose every state the archive room shows is a
## real result of the library, so these checks pin down what the screenshots claim; and the room itself,
## driven by key and mouse events in the running scene tree.

const Seed := preload("res://demo/seed_archive.gd")
const Room := preload("res://demo/archive_room.gd")


func _seeded() -> RSaveStore:
	var store := make_store(Expedition.VERSION, "demo")
	store.game_version = "1.3.0"
	var lines := Seed.build(store)
	ok(lines.size() == 10, "ten ledger lines from seeding (got %d)" % lines.size())
	for line in lines:
		ok(not line.contains("NOT written"), "seeding wrote: " + line)
	return store


func _info(store: RSaveStore, id: String) -> RSaveSlotInfo:
	for i in store.list_slots():
		if i.slot_id == id:
			return i
	return null


func test_seeded_archive_has_every_state_the_screen_shows() -> void:
	var store := _seeded()
	var ids := []
	for i in store.list_slots(RSaveStore.Sort.SLOT_ID):
		ids.append(i.slot_id)
	same(ids, ["autosave-0", "autosave-1", "autosave-2", "beta-test", "chapter-1", "chapter-2", "first-expedition", "lantern-cave"],
		"eight entries")
	var v1 := _info(store, "first-expedition")
	ok(v1.status == RSaveSlotInfo.Status.OK and v1.needs_migration and v1.schema_version == 1, "first-expedition is a good v1 file")
	ok(v1.thumbnail.is_empty() and v1.meta.game_version == "1.0.0", "written by game 1.0.0 without a picture")
	var damaged := _info(store, "lantern-cave")
	ok(damaged.status == RSaveSlotInfo.Status.RECOVERABLE, "lantern-cave fails its check and its backup passes")
	code(damaged.error, RSaveError.Code.PAYLOAD_CORRUPT, "the flipped byte is caught by the payload hash")
	var beta := _info(store, "beta-test")
	ok(beta.status == RSaveSlotInfo.Status.NEWER and beta.schema_version == 4, "beta-test is from a newer game")
	for id in ["chapter-1", "chapter-2", "autosave-0", "autosave-1", "autosave-2"]:
		var i := _info(store, id)
		ok(i.status == RSaveSlotInfo.Status.OK and not i.thumbnail.is_empty(), id + " passes and has a picture")


func test_the_tour_actions_give_the_results_on_screen() -> void:
	var store := _seeded()
	var report := store.dry_run("first-expedition")
	ok(report.ok and report.from_version == 1 and report.to_version == 3 and report.problems.is_empty(), "the dry run migrates v1 to v3 cleanly")
	ok(report.change_count() == 17, "17 recorded changes (got %d)" % report.change_count())
	var before := read(store.slot_path("first-expedition"))
	var migrated := store.load_slot("first-expedition")
	ok(migrated.ok and migrated.migrated_from == 1, "the v1 slot loads migrated")
	ok(read(store.slot_path("first-expedition")) == before, "loading leaves the v1 file unchanged")
	var restored := store.load_slot("lantern-cave")
	ok(restored.ok and restored.recovered_from == "backup" and restored.quarantined.size() == 1, "lantern-cave comes back from its backup")
	ok(_info(store, "lantern-cave").status == RSaveSlotInfo.Status.OK, "and its file passes again")
	Seed.damage_file(store.slot_path("chapter-2"), store.limits)
	var from_auto := store.load_slot("chapter-2")
	ok(from_auto.ok and from_auto.recovered_from == "autosave-2", "chapter-2 (no backup) comes back from the newest autosave of its run: " + from_auto.recovered_from)
	var newer := store.load_slot("beta-test")
	code(newer.error, RSaveError.Code.NEWER_SCHEMA, "beta-test is refused")
	ok(newer.attempts.size() == 1 and newer.quarantined.is_empty(), "a newer file is neither recovered nor moved aside")
	var exported := store.export_json("chapter-1")
	ok(exported.ok and exported.text.begins_with("{"), "chapter-1 exports as JSON")


func test_keys_and_clicks_drive_the_room() -> void:
	# The demo scene itself, in the running tree, driven by the key and mouse events that a player's
	# keyboard and mouse send. Its archive lives in this test's folder.
	var tree := Engine.get_main_loop() as SceneTree
	var room: Control = (load("res://demo/main.tscn") as PackedScene).instantiate()
	room.root_dir = dir.path_join("archive")
	tree.root.add_child(room)
	await tree.process_frame
	ok(room.slots.size() == 8, "the room opens on the eight sample saves (got %d)" % room.slots.size())

	var rng_before: int = room.state["rng"]["state"]
	await _key(tree, KEY_W)
	ok(room.state["rng"]["state"] != rng_before, "W walks the party")
	var run_before := RoninSave.store.run_id
	await _key(tree, KEY_R)
	ok(RoninSave.store.run_id != run_before, "R starts a new expedition with a new run id")
	await _key(tree, KEY_N)
	ok(room.selected_id == "expedition-1", "N saves to a new slot and selects it (%s)" % room.selected_id)
	await _key(tree, KEY_S)
	var saved := RoninSave.store.slot_info("expedition-1")
	ok(saved.meta != null and saved.meta.save_count == 2 and saved.has_backup, "S saves over the selected slot, keeping a backup")
	await _key(tree, KEY_A)
	var auto_id: String = room.selected_id
	ok(auto_id.begins_with("autosave-"), "A writes an autosave and selects it (%s)" % auto_id)
	await _key(tree, KEY_L)
	ok(room.last_load != null and room.last_load.ok and room.last_load.slot_id == auto_id, "L continues from the newest autosave")

	# Shelf order: beta-test, chapter-1, chapter-2, expedition-1, first-expedition, lantern-cave, then
	# autosave-0 to autosave-2, three boxes to a row.
	ok(await _click(tree, room, "chapter-1") and room.selected_id == "chapter-1", "a click on a box selects it (%s)" % room.selected_id)
	var moves := [[KEY_RIGHT, "chapter-2"], [KEY_DOWN, "lantern-cave"], [KEY_UP, "chapter-2"], [KEY_LEFT, "chapter-1"],
		[KEY_PAGEDOWN, "autosave-2"], [KEY_PAGEUP, "beta-test"]]
	for m in moves:
		await _key(tree, m[0])
		ok(room.selected_id == m[1], "%s selects %s (got %s)" % [OS.get_keycode_string(m[0]), m[1], room.selected_id])

	await _click(tree, room, "first-expedition")
	await _key(tree, KEY_M)
	ok(room.mode == Room.Mode.MIGRATION and room.report.ok and room.report.change_count() == 17, "M shows the dry run of the v1 save")
	await _key(tree, KEY_ENTER)
	ok(room.mode == Room.Mode.LOAD and room.last_load.ok and room.last_load.migrated_from == 1, "ENTER loads it, migrated from v1")
	await _key(tree, KEY_I)
	ok(room.mode == Room.Mode.FILE, "I shows the file record")
	await _key(tree, KEY_I)
	ok(room.mode == Room.Mode.DETAILS, "I again goes back to the details")
	await _key(tree, KEY_J)
	ok(room.mode == Room.Mode.EXPORT and FileAccess.file_exists(room.export_path), "J exports the slot as JSON")
	await _key(tree, KEY_ESCAPE)
	ok(room.mode == Room.Mode.DETAILS, "ESCAPE goes back to the details")

	await _click(tree, room, "chapter-1")
	await _key(tree, KEY_C)
	ok(room.selected_id == "chapter-1-copy" and room.slots.size() == 10, "C copies the slot (%s)" % room.selected_id)
	await _key(tree, KEY_DELETE)
	ok(not FileAccess.file_exists(RoninSave.store.slot_path("chapter-1-copy")) and room.slots.size() == 9, "DELETE deletes it")

	# Damage on purpose, then load: X damages the file and the backup restores it. SHIFT+X damages the
	# backup too, and the autosave of the same run stands in.
	await _click(tree, room, "expedition-1")
	await _key(tree, KEY_X)
	ok(RoninSave.store.slot_info("expedition-1").status != RSaveSlotInfo.Status.OK, "X damages the selected file")
	await _click(tree, room, "expedition-1", true)
	ok(room.last_load.ok and room.last_load.recovered_from == "backup", "a double-click loads it, restored from its backup (%s)" % room.last_load.recovered_from)
	await _key(tree, KEY_X, true)
	await _key(tree, KEY_ENTER)
	ok(room.last_load.ok and room.last_load.recovered_from == auto_id, "with the backup damaged too, the autosave of the run stands in (%s)" % room.last_load.recovered_from)

	await _key(tree, KEY_Z)
	ok(room.slots.size() == 8 and room.restored.is_empty(), "Z resets the archive to the sample saves")
	room.queue_free()
	await tree.process_frame


func test_the_stamps_on_a_shelf_box_leave_its_label_readable() -> void:
	# A shelf box's DAMAGED or RESTORED stamp sits on the box's picture and never over the label text
	# beside it (slot id, title, day, playtime, schema and size), which is what the player reads.
	var S := preload("res://demo/style.gd")
	var box := Rect2(Vector2(24, 286), Room.BOX)
	var photo: Rect2 = Room.box_photo(box)
	var label: Rect2 = Room.box_label(box)
	ok(not photo.intersects(label), "the picture and the label do not overlap")
	for word in ["DAMAGED", "RESTORED"]:
		var size: int = Room.BOX_STAMPS[word][0]
		var stamp: Rect2 = S.stamp_bounds(photo.get_center(), word, size, Room.BOX_STAMPS[word][1])
		ok(photo.encloses(stamp), "%s fits on the picture: %s inside %s" % [word, stamp, photo])
		ok(not stamp.intersects(label), "%s leaves the label readable: %s, label %s" % [word, stamp, label])
	# The same check on where the stamps were before 0.2.0 (centre 196, 92 into the box, size 22)
	# finds the overlap that hid "day 12 0:50:40" and "v3 4.5 KiB" in the earlier screenshots.
	var before: Rect2 = S.stamp_bounds(box.position + Vector2(196, 92), "DAMAGED", 22, -8.0)
	ok(before.intersects(label), "the earlier placement covered the label (%s)" % before)


## Press and release a key, as the keyboard sends it, then let a frame pass.
func _key(tree: SceneTree, keycode: int, shift: bool = false) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = keycode
		e.physical_keycode = keycode
		e.shift_pressed = shift
		e.pressed = pressed
		tree.root.push_input(e, true)
	await tree.process_frame


## Click (or double-click) the middle of a slot's box. False when the slot has no box on this page.
func _click(tree: SceneTree, room: Control, id: String, double: bool = false) -> bool:
	var box: Rect2 = room.box_rect_of(id)
	if not box.has_area():
		return false
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.double_click = double and pressed
		e.position = box.get_center()
		e.global_position = box.get_center()
		tree.root.push_input(e, true)
	await tree.process_frame
	return true
