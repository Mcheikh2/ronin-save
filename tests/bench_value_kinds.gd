## Benchmark: what each kind of value costs to encode and decode, in both forms. It explains the totals
## of tests/bench.gd: GDScript walks Arrays and Dictionaries one element at a time, while packed arrays
## are copied in bulk. See docs/BENCHMARKS.md.
##   bash "$GODOT_ISO" --headless --path . -s res://tests/bench_value_kinds.gd
## Every time is the median of RUNS runs after one warm-up run. Results go to
## tests/bench-value-kinds-last-run.txt.
extends SceneTree

const RUNS := 7


func _initialize() -> void:
	var lines := PackedStringArray()
	lines.append("Ronin Save value-kind benchmark - Godot %s - %s - %s - %s" % [Engine.get_version_info()["string"],
		OS.get_name(), OS.get_processor_name(), Time.get_datetime_string_from_system(false, true)])
	lines.append("Median of %d runs after one warm-up run. Times in milliseconds." % RUNS)
	lines.append("%-48s %9s %9s %9s %9s %9s" % ["value", "bytes", "enc bin", "dec bin", "enc JSON", "dec JSON"])
	var cases := _cases()
	for case_name: String in cases:
		var value: Variant = cases[case_name]
		var codec := RSaveCodec.new()
		var bytes := codec.to_binary(value)
		var text := codec.to_json(value, "")
		var back_bin: Variant = codec.from_binary(bytes)
		var back_json: Variant = codec.from_json(text)
		if not RSaveDiff.equal(back_bin, value) or not RSaveDiff.equal(back_json, value):
			lines.append("%s: ROUND TRIP FAILED" % case_name)
			continue
		lines.append("%-48s %9d %9.2f %9.2f %9.2f %9.2f" % [case_name, bytes.size(),
			_median(func() -> void: codec.to_binary(value)),
			_median(func() -> void: codec.from_binary(bytes)),
			_median(func() -> void: codec.to_json(value, "")),
			_median(func() -> void: codec.from_json(text))])
	for line in lines:
		print(line)
	# Kept only for a run from the project folder (in an exported game res:// is the .pck).
	if ProjectSettings.globalize_path("res://") != "":
		var f := FileAccess.open("res://tests/bench-value-kinds-last-run.txt", FileAccess.WRITE)
		if f != null:
			f.store_string("\n".join(lines) + "\n")
			f.close()
	quit(0)


func _cases() -> Dictionary:
	var ints: Array = []
	var floats: Array = []
	var words: Array = []
	for i in 20000:
		ints.append(i * 7919)
		floats.append(i * 0.37)
		words.append("w%d" % i)
	var records: Array = []
	for i in 3000:
		records.append({"a": i, "b": 2, "c": 3})
	var chronicle: Array = []
	for i in 2700:
		chronicle.append({"y": i / 9, "m": i % 12, "kind": "famine", "realms": [3], "prov": 12, "imp": 2,
			"text": "In the winter of %d, Prince Zukadra proclaimed the Kingdom of Elmi, and was hailed as king." % i})
	var packed_ints := PackedInt64Array(ints)
	var grid_f := PackedFloat32Array()
	var grid_i := PackedInt32Array()
	grid_f.resize(36864)
	grid_i.resize(36864)
	for i in 36864:
		grid_f[i] = sin(i * 0.01) * 50.0
		grid_i[i] = i % 29
	return {
		"20,000 ints in an Array": {"v": ints},
		"20,000 ints in a PackedInt64Array": {"v": packed_ints},
		"20,000 floats in an Array": {"v": floats},
		"20,000 short Strings in an Array": {"v": words},
		"3,000 Dictionaries of 3 ints": {"v": records},
		"2,700 chronicle entries (7 fields and a sentence)": {"v": chronicle},
		"192 x 192 PackedFloat32Array + PackedInt32Array": {"r": grid_f, "t": grid_i},
	}


func _median(work: Callable) -> float:
	work.call()
	var times: Array[float] = []
	for i in RUNS:
		var t0 := Time.get_ticks_usec()
		work.call()
		times.append((Time.get_ticks_usec() - t0) / 1000.0)
	times.sort()
	return times[RUNS / 2]
