extends "res://tests/test_case.gd"
## Migrations, read from fixture files of every schema version that older builds of the demo game
## left on disk (tests/fixtures/), plus dry runs and refusals.


func _install(store: RSaveStore, fixture_file: String, slot: String) -> String:
	var path := store.slot_path(slot)
	write(path, fixture(fixture_file))
	return path


func test_fixtures_of_every_version_load_into_the_current_game() -> void:
	var store := make_store()
	var cases := [
		["expedition-v1.rsav", "expedition-v1-as-v3.json", 1],
		["expedition-v1-json.rsav", "expedition-v1-as-v3.json", 1],
		["expedition-v2.rsav", "expedition-v2-as-v3.json", 2],
		["expedition-v3.rsav", "expedition-v3.json", 0],
		["expedition-v3-json-deflate.rsav", "expedition-v3.json", 0],
	]
	for c: Array in cases:
		var slot := (c[0] as String).get_basename()
		_install(store, c[0], slot)
		var r := store.load_slot(slot)
		if not ok(r.ok, "%s loads: %s %s" % [c[0], r.error_name(), r.detail]):
			continue
		same(r.data, golden(c[1]), "%s gives the reviewed result %s" % [c[0], c[1]])
		ok(r.migrated_from == c[2], "%s reports migrated_from %d (got %d)" % [c[0], c[2], r.migrated_from])
		ok(Expedition.schema().validate(r.data).is_empty(), "%s matches the current schema" % c[0])
	# Hand-checked facts of the v1 migration, independent of the reviewed file.
	var v1 := store.load_slot("expedition-v1")
	same(v1.data["inventory"]["rope"], 3, "three ropes counted")
	same(v1.data["party"]["health"], 0.7, "hp 7 of 10 became health 0.7")
	same(v1.data["party"]["pos"], Vector2i(6, 7), "x, y became a Vector2i")
	same(v1.data["clock"], {"day": 3, "hour": 8.0}, "day 3 became a clock")
	ok((v1.data["explored"] as PackedByteArray)[7 * 24 + 6] == 2, "the party's cell is marked visited")
	ok(v1.meta.title.begins_with("Ines Vale"), "the metadata of the old file is kept: " + v1.meta.title)
	ok(v1.meta.game_version == "0.1.0", "the game version that wrote it is kept")


func test_a_migrated_game_continues_after_a_resave() -> void:
	var store := make_store()
	_install(store, "expedition-v1.rsav", "old")
	var r := store.load_slot("old")
	for i in 25:
		Expedition.step(r.data)
	var w := store.save_slot("old", r.data, {"title": "continued"})
	code(w.error, RSaveError.Code.OK, "the migrated game saves as version 3")
	var info := store.slot_info("old")
	ok(info.schema_version == 3 and not info.needs_migration, "the slot is now version 3")
	var back := store.load_slot("old")
	same(back.data, r.data, "and loads back exactly")
	ok(back.migrated_from == 0, "without migrating again")
	var backup := store.read_file(store.slot_path("old") + ".bak")
	ok(backup.ok and backup.migrated_from == 1, "the backup is the untouched version 1 file")


func test_dry_run_reports_every_change_and_writes_nothing() -> void:
	var store := make_store()
	var path := _install(store, "expedition-v1.rsav", "old")
	var before := read(path)
	var files_before := files_in(path.get_base_dir())
	var report := store.dry_run("old")
	ok(report.ok, "the dry run succeeds: " + report.detail)
	ok(report.from_version == 1 and report.to_version == 3, "from 1 to 3")
	ok(report.steps.size() == 2, "two steps (%d)" % report.steps.size())
	ok(report.change_count() >= 10, "the changes are listed (%d)" % report.change_count())
	ok(report.problems.is_empty(), "the result matches the schema: %s" % str(report.problems))
	var text := report.summary()
	for expected in ["- data.items", "+ data.inventory", "- data.party.hp (was 7)", "+ data.party.health = 0.7", "+ data.party.pos = Vector2i(6, 7)", "Count items into an inventory"]:
		ok(text.contains(expected), "the summary mentions %s" % expected)
	ok(read(path) == before, "the file is unchanged")
	ok(files_in(path.get_base_dir()) == files_before, "no file was added or removed")
	ok(FileAccess.get_file_as_bytes(path) == fixture("expedition-v1.rsav"), "byte for byte the fixture")


func test_a_newer_save_is_refused_and_never_overwritten() -> void:
	var store := make_store()
	var path := _install(store, "expedition-v4-newer.rsav", "future")
	var r := store.load_slot("future")
	code(r.error, RSaveError.Code.NEWER_SCHEMA, "a schema 4 file in a schema 3 game")
	ok(r.message.contains("newer version"), "the player is told to update: " + r.message)
	ok(r.quarantined.is_empty(), "a newer file is not treated as damaged")
	var info := store.slot_info("future")
	ok(info.status == RSaveSlotInfo.Status.NEWER, "the slot list marks it NEWER")
	var w := store.save_slot("future", Expedition.sample_v3(5))
	code(w.error, RSaveError.Code.NEWER_ON_DISK, "saving over it is refused")
	ok(read(path) == fixture("expedition-v4-newer.rsav"), "the newer file is untouched")
	var forced := store.save_slot("future", Expedition.sample_v3(5), {"overwrite_newer": true})
	code(forced.error, RSaveError.Code.OK, "a game may overwrite it on purpose")
	var dry := store.dry_run_file(FIXTURES + "expedition-v4-newer.rsav")
	code(dry.error, RSaveError.Code.NEWER_SCHEMA, "a dry run of a newer file")


func test_migration_failures_are_reported_not_half_applied() -> void:
	var store := make_store()
	_install(store, "expedition-v1.rsav", "old")
	var holes := RSaveMigrations.new().add(1, "only the first step", func(d: Dictionary) -> Variant: return d)
	store.migrations = holes
	code(store.load_slot("old").error, RSaveError.Code.NO_MIGRATION, "a missing step")
	store.migrations = RSaveMigrations.new() \
		.add(1, "refuses", func(_d: Dictionary) -> Variant: return "the ledger is missing") \
		.add(2, "never runs", func(d: Dictionary) -> Variant: return d)
	var r := store.load_slot("old")
	code(r.error, RSaveError.Code.MIGRATION_FAILED, "a step that returns an error")
	ok(r.detail.contains("the ledger is missing"), "the step's reason is kept: " + r.detail)
	store.migrations = RSaveMigrations.new() \
		.add(1, "wrong result", func(_d: Dictionary) -> Variant: return 42) \
		.add(2, "never runs", func(d: Dictionary) -> Variant: return d)
	code(store.load_slot("old").error, RSaveError.Code.MIGRATION_FAILED, "a step that returns a non-dictionary")
	store.migrations = RSaveMigrations.new() \
		.add(1, "forgets a field", func(d: Dictionary) -> Variant: return d) \
		.add(2, "forgets more", func(d: Dictionary) -> Variant: return d)
	code(store.load_slot("old").error, RSaveError.Code.SCHEMA_MISMATCH, "a result that does not match the schema")
	ok(read(store.slot_path("old")) == fixture("expedition-v1.rsav"), "the old file is left as it was")
	# Steps get a deep copy: changing it must not touch the caller's data.
	var input := Expedition.sample_v1()
	var copy := input.duplicate(true)
	Expedition.migrations().run(input, 1, 3)
	same(input, copy, "the input of a migration is not modified")


func test_damaged_old_files_are_refused_before_migrating() -> void:
	var store := make_store()
	var path := _install(store, "expedition-v2.rsav", "old")
	var b := read(path)
	write(path, flip(b, (b.size() - 5) * 8))
	var r := store.load_slot("old")
	code(r.error, RSaveError.Code.PAYLOAD_CORRUPT, "a damaged version 2 file")
	ok(r.message == "This save is damaged and cannot be loaded.", "with the player message")
