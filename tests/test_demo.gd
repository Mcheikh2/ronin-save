extends "res://tests/test_case.gd"
## The demo's sample archive (demo/seed_archive.gd): every state the archive room shows on screen is
## a real result of the library, so these checks pin down what the screenshots claim.

const Seed := preload("res://demo/seed_archive.gd")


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
