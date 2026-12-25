extends RefCounted
## The screenshot tour behind docs/screenshots. It resets the demo archive to its sample saves and
## drives the same methods the buttons and keys call; every state shown is the real result. Run it
## windowed (headless has no renderer):
##   bash "$GODOT_ISO" --path . --resolution 1600x900 -- --ronin-shots="<absolute folder>"


static func run(room: Control) -> void:
	await RoninCapture.frames(10)
	room.reset_archive()
	room.select_id("chapter-2")
	room.show_details()
	await RoninCapture.shot("01-shelf-and-details")
	room.inspect_selected()
	await RoninCapture.shot("02-file-record")
	room.select_id("first-expedition")
	room.dry_run_selected()
	await RoninCapture.shot("03-migration-report")
	room.load_selected()
	await RoninCapture.shot("04-migrated-load")
	room.select_id("lantern-cave")
	room.show_details()
	await RoninCapture.shot("05-damaged-detected")
	room.load_selected()
	await RoninCapture.shot("06-restored-from-backup")
	room.select_id("chapter-2")
	room.damage_selected(true)
	room.load_selected()
	await RoninCapture.shot("07-restored-from-autosave")
	room.select_id("beta-test")
	room.load_selected()
	await RoninCapture.shot("08-newer-version-refused")
	room.select_id("chapter-1")
	room.export_selected()
	await RoninCapture.shot("09-json-export")
	RoninCapture.finish()
