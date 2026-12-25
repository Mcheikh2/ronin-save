extends SceneTree
## Writes the committed fixture saves of tests/fixtures/, as builds 0.1, 0.2 and 0.3 of the demo game
## (schema versions 1, 2 and 3) and an imagined build 0.4 (schema 4) would have left them:
##   bash "$GODOT_ISO" --headless --path . -s res://tests/fixtures/make_fixtures.gd
## Also writes the expected result of loading each one into the current game (schema 3), in the JSON
## form, as reviewed when the fixtures were made. The tests read these files as they are on disk:
## never regenerate them to make a failing test pass; a format change must keep reading them.

const Expedition := preload("res://demo/expedition.gd")
const OUT := "res://tests/fixtures/"
const RUN := "fixture-run-0001"


func _init() -> void:
	var t0 := Time.get_unix_time_from_datetime_string("2026-11-02T18:30:00")
	var day := 86400.0
	var v1 := Expedition.sample_v1()
	var v2 := Expedition.sample_v2()
	var v3 := Expedition.sample_v3()
	var migrations := Expedition.migrations()
	var v2_as_v3 := migrations.run(v2, 2, 3).data
	_write("expedition-v1.rsav", 1, v1, "Ines Vale - marsh edge, day 3", "0.1.0", 2710.0, t0, null,
		RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.ZSTD, {"day": 3})
	_write("expedition-v1-json.rsav", 1, v1, "Ines Vale - marsh edge, day 3", "0.1.0", 2710.0, t0, null,
		RSaveContainer.Encoding.JSON, RSaveContainer.Compression.NONE, {"day": 3})
	_write("expedition-v2.rsav", 2, v2, "Tomas Reyes - ridge camp, day 6", "0.2.0", 6125.5, t0 + 21.0 * day,
		Expedition.render_image(v2_as_v3), RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.ZSTD, {"day": 6})
	_write("expedition-v3.rsav", 3, v3, "Mara Quist - north cairn, day %d" % v3["clock"]["day"], "0.3.0", 9480.25,
		t0 + 44.0 * day, Expedition.render_image(v3), RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.ZSTD,
		{"day": v3["clock"]["day"]})
	_write("expedition-v3-json-deflate.rsav", 3, v3, "Mara Quist - north cairn (JSON)", "0.3.0", 9480.25,
		t0 + 44.0 * day, null, RSaveContainer.Encoding.JSON, RSaveContainer.Compression.DEFLATE, {})
	var v4 := v3.duplicate(true)
	v4["weather"] = "sea fog"
	_write("expedition-v4-newer.rsav", 4, v4, "From build 0.4 (newer than this game)", "0.4.0", 10200.0,
		t0 + 50.0 * day, null, RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.ZSTD, {})
	var codec := RSaveCodec.new()
	_text("expedition-v1-as-v3.json", codec.to_json(migrations.run(v1, 1, 3).data))
	_text("expedition-v2-as-v3.json", codec.to_json(v2_as_v3))
	_text("expedition-v3.json", codec.to_json(v3))
	print("fixtures written to ", ProjectSettings.globalize_path(OUT))
	quit(0)


func _write(file: String, schema: int, data: Dictionary, title: String, game_version: String, playtime: float,
		saved: float, thumb: Variant, encoding: int, compression: int, extra: Dictionary) -> void:
	var codec := RSaveCodec.new()
	var meta := RSaveMeta.new()
	meta.title = title
	meta.playtime_sec = playtime
	meta.created_unix = saved - playtime
	meta.saved_unix = saved
	meta.game_version = game_version
	meta.schema_version = schema
	meta.run_id = RUN
	meta.save_count = 1
	meta.extra = extra
	var raw := codec.to_json(data).to_utf8_buffer() if encoding == RSaveContainer.Encoding.JSON else codec.to_binary(data)
	assert(codec.error == RSaveError.Code.OK, codec.error_detail)
	var png := RSaveThumbnail.encode(thumb) if thumb is Image else PackedByteArray()
	var bytes := RSaveContainer.pack(schema, encoding, compression, codec.to_binary(meta.to_dict()), png, raw)
	var f := FileAccess.open(OUT + file, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	print("%-34s %6d bytes  schema %d  %s" % [file, bytes.size(), schema, RSaveContainer.compression_name(bytes[13])])


func _text(file: String, text: String) -> void:
	var f := FileAccess.open(OUT + file, FileAccess.WRITE)
	f.store_string(text + "\n")
	f.close()
	print("%-34s %6d bytes" % [file, text.length()])
