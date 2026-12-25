extends "res://tests/test_case.gd"
## The addon folder is what games copy. It must carry its licence and notices, and every place that
## states the version must state the same one.

const ADDON := "res://addons/ronin_save/"


func test_the_addon_folder_carries_its_licence_and_notices() -> void:
	var licence := FileAccess.get_file_as_bytes(ADDON + "LICENSE")
	ok(not licence.is_empty() and licence.get_string_from_utf8().begins_with("MIT License"), "addons/ronin_save/LICENSE is the MIT licence")
	ok(licence == FileAccess.get_file_as_bytes("res://LICENSE"), "and the same bytes as the repository's LICENSE")
	var notices := FileAccess.get_file_as_string(ADDON + "THIRD_PARTY_NOTICES.md")
	ok(notices.contains("MIT") and notices.contains("Godot") and notices.contains("LICENSE"), "addons/ronin_save/THIRD_PARTY_NOTICES.md names the licence and the engine")
	ok(FileAccess.file_exists(ADDON + "README.md"), "and a short README says what the folder is")


func test_every_place_that_states_the_version_agrees() -> void:
	# Read by name, so the test also loads against versions without the constant.
	var consts: Dictionary = (load(ADDON + "store.gd") as GDScript).get_script_constant_map()
	var version := str(consts.get("LIBRARY_VERSION", ""))
	ok(version.split(".").size() == 3, "RSaveStore.LIBRARY_VERSION is a version: \"%s\"" % version)
	# The studio's manifest schema has no version field: the version leads its status note, and the
	# install text names the release zip.
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://ronin.project.json"))
	var note := str((manifest as Dictionary).get("status_note", "")) if manifest is Dictionary else ""
	var install := str((manifest as Dictionary).get("install", "")) if manifest is Dictionary else ""
	ok(note.begins_with("Version %s," % version), "ronin.project.json's status note starts with the version (%s)" % note.left(20))
	ok(install.contains("ronin-save-addon-%s.zip" % version), "and its install text names ronin-save-addon-%s.zip" % version)
	var readme := FileAccess.get_file_as_string(ADDON + "README.md")
	ok(readme.get_slice("\n", 0) == "# Ronin Save " + version, "the addon README's title says %s" % readme.get_slice("\n", 0))
	var changelog := FileAccess.get_file_as_string("res://CHANGELOG.md")
	var first := ""
	for line in changelog.split("\n"):
		if line.begins_with("## ["):
			first = line
			break
	ok(first.begins_with("## [%s]" % version), "the newest CHANGELOG entry is %s (%s)" % [version, first])
