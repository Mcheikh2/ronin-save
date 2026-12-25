## Benchmarks: sizes and times of Ronin Save on synthetic payloads shaped like the saves of the five
## wave-1 RONIN games (field names, array lengths and value kinds taken from real save files and save
## code of those games; the values themselves are generated from fixed seeds). See docs/BENCHMARKS.md.
##   bash "$GODOT_ISO" --headless --path . -s res://tests/bench.gd
## Every time is the median of RUNS runs after one warm-up run. Results go to tests/bench-last-run.txt.
extends SceneTree

const RUNS := 7
const MODES: Array[int] = [
	RSaveContainer.Compression.NONE, RSaveContainer.Compression.FASTLZ, RSaveContainer.Compression.DEFLATE,
	RSaveContainer.Compression.ZSTD, RSaveContainer.Compression.GZIP,
]
const ROOT := "user://ronin_save_bench"
const SYLLABLES := ["ka", "zu", "ren", "dor", "mi", "sha", "tov", "el", "gar", "pux", "na", "bot", "vel", "ith",
	"ou", "dra", "sen", "qua", "lo", "mar"]
const KINDS := ["famine", "war", "founding", "plague", "rank", "trade", "flood", "migration", "ruler", "peace"]

var _lines := PackedStringArray()
var _noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	var t_start := Time.get_ticks_msec()
	_emit("Ronin Save benchmarks - Godot %s - %s - %s - %d logical cores - %s" % [Engine.get_version_info()["string"],
		OS.get_name(), OS.get_processor_name(), OS.get_processor_count(), Time.get_datetime_string_from_system(false, true)])
	_emit("Median of %d runs after one warm-up run. Times in milliseconds, sizes in KiB (1024 bytes)." % RUNS)
	_emit("Compression levels (project settings): zstd %d (long distance matching %s), deflate %d, gzip %d" % [
		ProjectSettings.get_setting("compression/formats/zstd/compression_level", 3),
		ProjectSettings.get_setting("compression/formats/zstd/long_distance_matching", false),
		ProjectSettings.get_setting("compression/formats/zlib/compression_level", -1),
		ProjectSettings.get_setting("compression/formats/gzip/compression_level", -1)])
	var payloads := {
		"genesis-like world": _genesis(),
		"empires-like campaign": _empires(),
		"factory-like base": _factory(),
		"startup-wars-like company": _startup(),
		"arena-like profile": _arena(),
	}
	var totals := {}
	for name: String in payloads:
		_bench_payload(name, payloads[name], totals)
	_emit("")
	_emit("== all five payloads together (sum of stored sizes and of median times)")
	_emit("   %-10s %10s %8s %10s %12s" % ["mode", "KiB", "ratio", "compress", "decompress"])
	for mode in MODES:
		var t: Array = totals[mode]
		_emit("   %-10s %10.1f %7.1f%% %10.2f %12.2f" % [RSaveContainer.compression_name(mode), t[0] / 1024.0,
			100.0 * t[0] / totals["raw"], t[1], t[2]])
	_bench_listing(payloads["empires-like campaign"])
	_emit("")
	_emit("Total benchmark time %.1f s" % ((Time.get_ticks_msec() - t_start) / 1000.0))
	# Kept only for a run from the project folder (in an exported game res:// is the .pck).
	if ProjectSettings.globalize_path("res://") != "":
		var f := FileAccess.open("res://tests/bench-last-run.txt", FileAccess.WRITE)
		if f != null:
			f.store_string("\n".join(_lines) + "\n")
			f.close()
	_wipe(ROOT)
	quit(0)


func _bench_payload(name: String, data: Dictionary, totals: Dictionary) -> void:
	var codec := RSaveCodec.new()
	var raw := codec.to_binary(data)
	if raw.is_empty():
		_emit("ERROR: %s did not encode: %s" % [name, codec.error_detail])
		return
	var limit_count := codec.value_count()
	var text := codec.to_json(data)
	if text.is_empty():
		_emit("ERROR: %s did not encode as JSON: %s" % [name, codec.error_detail])
		return
	var json_bytes := text.to_utf8_buffer()
	var godot_json := JSON.stringify(JSON.from_native(data))
	_emit("")
	_emit("== %s: %d values (each packed-array element counted; %d as RSaveLimits.max_values counts them); binary form %.1f KiB; JSON form %.1f KiB (Godot's JSON.from_native + stringify, which is not exact: %.1f KiB)" % [
		name, _count(data), limit_count, raw.size() / 1024.0, json_bytes.size() / 1024.0, godot_json.length() / 1024.0])
	_emit("   encode binary %8.2f   decode binary %8.2f   encode JSON %8.2f   decode JSON %8.2f   (Godot from_native + stringify %8.2f)" % [
		_time(func() -> void: codec.to_binary(data)),
		_time(func() -> void: codec.from_binary(raw)),
		_time(func() -> void: codec.to_json(data)),
		_time(func() -> void: codec.from_json(text)),
		_time(func() -> void: JSON.stringify(JSON.from_native(data)))])
	_emit("   %-10s %10s %8s %10s %12s" % ["mode", "KiB", "ratio", "compress", "decompress"])
	totals["raw"] = totals.get("raw", 0) + raw.size()
	for mode in MODES:
		var godot_mode := RSaveContainer.godot_mode(mode)
		var packed := raw if mode == RSaveContainer.Compression.NONE else raw.compress(godot_mode)
		var c_ms := 0.0 if mode == RSaveContainer.Compression.NONE else _time(func() -> void: raw.compress(godot_mode))
		var d_ms := 0.0 if mode == RSaveContainer.Compression.NONE else _time(func() -> void: packed.decompress(raw.size(), godot_mode))
		if mode != RSaveContainer.Compression.NONE and packed.decompress(raw.size(), godot_mode) != raw:
			_emit("   ERROR: %s did not decompress to the same bytes" % RSaveContainer.compression_name(mode))
		_emit("   %-10s %10.1f %7.1f%% %10.2f %12.2f" % [RSaveContainer.compression_name(mode), packed.size() / 1024.0,
			100.0 * packed.size() / raw.size(), c_ms, d_ms])
		var t: Array = totals.get(mode, [0, 0.0, 0.0])
		totals[mode] = [t[0] + packed.size(), t[1] + c_ms, t[2] + d_ms]
	var zjson := json_bytes.compress(RSaveContainer.godot_mode(RSaveContainer.Compression.ZSTD))
	_emit("   JSON form compressed with zstd: %.1f KiB" % (zjson.size() / 1024.0))
	# The whole round trip through the store, as a game calls it: encode, compress, hash, write a
	# temporary file, read it back, keep the old file as .bak, rename; and the reverse with every check.
	var store := RSaveStore.new(ROOT.path_join(name.get_slice(" ", 0)))
	for encoding in [RSaveContainer.Encoding.BINARY, RSaveContainer.Encoding.JSON]:
		store.encoding = encoding
		var id := "bench-%d" % encoding
		var first := store.save_slot(id, data)
		if not first.ok:
			_emit("   ERROR: store, %s form: save_slot failed: %s %s" % [
				RSaveContainer.encoding_name(encoding), RSaveError.name_of(first.error), first.detail])
			continue
		var save_ms := _time(func() -> void: store.save_slot(id, data))
		var load_ms := _time(func() -> void: store.load_slot(id))
		var size := FileAccess.get_file_as_bytes(store.slot_path(id)).size()
		var back := store.load_slot(id)
		var same := back.ok and RSaveDiff.equal(back.data, data)
		_emit("   store, %s form + zstd: save_slot %8.2f   load_slot %8.2f   file %8.1f KiB   loaded data identical: %s" % [
			RSaveContainer.encoding_name(encoding), save_ms, load_ms, size / 1024.0, "yes" if same else "NO"])


func _bench_listing(data: Dictionary) -> void:
	var store := RSaveStore.new(ROOT.path_join("listing"))
	var thumb := _thumb()
	for i in 20:
		store.save_slot("slot-%02d" % i, data, {"title": "Slot %d" % i, "thumbnail": thumb})
	for i in 3:
		store.autosave(data)
	_emit("")
	_emit("== listing 20 slots and 3 autosaves of the empires-like campaign, each slot with a 320x180 thumbnail")
	_emit("   list_slots reading headers only %8.2f   list_slots also checking every payload hash %8.2f" % [
		_time(func() -> void: store.list_slots(RSaveStore.Sort.SAVED_NEWEST, true, false)),
		_time(func() -> void: store.list_slots(RSaveStore.Sort.SAVED_NEWEST, true, true))])


func _thumb() -> Image:
	_noise.seed = 9
	_noise.frequency = 0.01
	var img := Image.create_empty(320, 180, false, Image.FORMAT_RGB8)
	for y in 180:
		for x in 320:
			var v := _noise.get_noise_2d(x * 2.0, y * 2.0) * 0.5 + 0.5
			img.set_pixel(x, y, Color(0.4 + v * 0.5, 0.35 + v * 0.4, 0.3 + v * 0.3))
	return img


func _time(work: Callable) -> float:
	work.call()
	var samples: Array[float] = []
	for i in RUNS:
		var t0 := Time.get_ticks_usec()
		work.call()
		samples.append((Time.get_ticks_usec() - t0) / 1000.0)
	samples.sort()
	return samples[RUNS / 2]


## Number of stored values: every array element, dictionary key and value, and packed-array element.
static func _count(v: Variant) -> int:
	var t := typeof(v)
	if t == TYPE_ARRAY:
		var n := 1
		for x: Variant in v:
			n += _count(x)
		return n
	if t == TYPE_DICTIONARY:
		var n := 1
		for k: Variant in v:
			n += 1 + _count(v[k])
		return n
	if t >= TYPE_PACKED_BYTE_ARRAY and t <= TYPE_PACKED_VECTOR4_ARRAY:
		return v.size()
	return 1


# ------------------------------------------------------------------------------------- payload models

func _name() -> String:
	var s := ""
	for i in rng.randi_range(2, 3):
		s += SYLLABLES[rng.randi_range(0, SYLLABLES.size() - 1)]
	return s.capitalize()


func _sentence(year: int) -> String:
	match rng.randi_range(0, 4):
		0:
			return "Famine grips %s; %d souls are lost before the harvest of %d." % [_name(), rng.randi_range(10, 900), year + 1]
		1:
			return "In the winter of %d, Prince %s proclaimed the Kingdom of %s, and was hailed as king." % [year, _name(), _name()]
		2:
			return "The %s-%s War ends; %s takes %d provinces." % [_name(), _name(), _name(), rng.randi_range(1, 6)]
		3:
			return "Traders from %s open a route to %s across the %s hills." % [_name(), _name(), _name()]
	return "%s founds the settlement of %s by the river." % [_name(), _name()]


## Smooth values in [lo, hi] over a w x h grid (fields like height, rain, fertility).
func _smooth(w: int, h: int, frequency: float, lo: float, hi: float) -> PackedFloat32Array:
	_noise.seed = rng.randi()
	_noise.frequency = frequency
	var a := PackedFloat32Array()
	a.resize(w * h)
	for i in w * h:
		a[i] = lerpf(lo, hi, _noise.get_noise_2d(i % w, i / w) * 0.5 + 0.5)
	return a


## Mostly zero with a few patches (fields like flood water or a decaying anomaly).
func _patches(w: int, h: int, share: float) -> PackedFloat32Array:
	var a := _smooth(w, h, 0.05, -1.0, 1.0)
	var cut := 1.0 - 2.0 * share
	for i in a.size():
		a[i] = maxf(0.0, a[i] - cut)
	return a


func _ints(n: int, lo: int, hi: int, zero_share: float = 0.0, zero: int = 0) -> PackedInt32Array:
	var a := PackedInt32Array()
	a.resize(n)
	for i in n:
		a[i] = zero if rng.randf() < zero_share else rng.randi_range(lo, hi)
	return a


func _floats(n: int, lo: float, hi: float, zero_share: float = 0.0) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(n)
	for i in n:
		a[i] = 0.0 if rng.randf() < zero_share else rng.randf_range(lo, hi)
	return a


func _bytes(n: int, hi: int, zero_share: float = 0.0) -> PackedByteArray:
	var a := PackedByteArray()
	a.resize(n)
	for i in n:
		a[i] = 0 if rng.randf() < zero_share else rng.randi_range(0, hi)
	return a


## A series that drifts like a population or price history.
func _series(n: int, start: float, step: float) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(n)
	var v := start
	for i in n:
		v = maxf(0.0, v + rng.randf_range(-step, step * 1.1))
		a[i] = v
	return a


## Ronin Genesis (src/sim/simulation.gd to_dict): a 256 x 160 grid of ten float32 layers and two byte
## layers, people as parallel packed arrays at a capacity of 8192, life histories, a 3,000-entry
## chronicle, population series, 33 civilisations, 33 languages and 144 settlements. A real save of
## this game measured 5.0 MB as JSON with base64 layers.
func _genesis() -> Dictionary:
	rng.seed = 1
	var w := 256
	var h := 160
	var grid := {
		"height": _smooth(w, h, 0.02, -1.0, 1.0), "rain": _smooth(w, h, 0.01, 0.0, 1.0),
		"moisture": _smooth(w, h, 0.03, 0.0, 1.0), "fertility": _smooth(w, h, 0.04, 0.0, 1.0),
		"veg": _smooth(w, h, 0.05, 0.0, 1.0), "water": _patches(w, h, 0.04), "flow": _patches(w, h, 0.2),
		"temp_anom": _patches(w, h, 0.1), "moist_anom": _patches(w, h, 0.1), "ore": _patches(w, h, 0.15),
		"owner": _bytes(w * h, 33, 0.6), "farm": _bytes(w * h, 1, 0.85), "terrain_dirty": false,
	}
	var cap := 8192
	var people := {"cap": cap, "hw": 5908, "alive_count": 5120, "next_uid": 48211, "next_family": 9077,
		"free": _ints(788, 0, cap - 1), "culture": _floats(cap * 4, 0.0, 1.0, 0.3)}
	for name in ["uid", "age", "home", "civ", "lang", "family", "mother", "father", "spouse", "children", "preg",
			"preg_father", "dis_id", "dis_timer", "immune", "dest", "aux"]:
		people[name] = _ints(cap, -1, 40000, 0.4, -1)
	for name in ["px", "py", "ox", "oy", "tx", "ty", "health", "hunger", "carry"]:
		people[name] = _floats(cap, 0.0, 256.0, 0.3)
	for name in ["alive", "sex", "task", "carry_kind", "dis_state"]:
		people[name] = _bytes(cap, 12, 0.3)
	people["hist_offsets"] = _ints(5908, 0, 96000)
	people["hist_data"] = _ints(96030, 0, 30000)
	var chronicle := []
	for i in 3000:
		chronicle.append({"civ": rng.randi_range(0, 32), "kind": KINDS[rng.randi_range(0, KINDS.size() - 1)],
			"notable": rng.randf() < 0.1, "t": i * 9, "text": _sentence(i / 12), "x": rng.randi_range(0, w - 1), "y": rng.randi_range(0, h - 1)})
	var civ_pop := {}
	for c in 33:
		civ_pop[c] = _series(1241, 20.0, 3.0)
	var deaths := []
	for k in 6:
		deaths.append(_series(1241, 0.0, 2.0))
	var history := {"chronicle": chronicle, "civ_pop": civ_pop, "deaths": deaths}
	for name in ["births", "food", "herds", "pop", "sick", "t", "temp", "vegm"]:
		history[name] = _series(1241, 10.0, 1.0)
	var civs := []
	var languages := []
	for c in 33:
		civs.append({"id": c, "name": _name(), "alive": rng.randf() < 0.7, "births": rng.randi_range(0, 20000), "capital": rng.randi_range(0, 143),
			"color": rng.randi_range(0, 15), "culture": [rng.randf(), rng.randf(), rng.randf(), rng.randf()], "founded": rng.randi_range(0, 29000),
			"wealth": rng.randf_range(0.0, 5000.0), "faith": rng.randf(), "tech": _ints(12, 0, 5), "enemies": [rng.randi_range(0, 32)]})
		languages.append({"id": c, "onsets": ["n", "g", "k", "th", "m"], "codas": ["th", "", "st", "rn", "sh"], "demonym_ending": "en",
			"vowels": ["a", "e", "ou"], "seed": rng.randi()})
	var settlements := []
	for s in 144:
		settlements.append({"id": s, "name": _name(), "civ": rng.randi_range(0, 32), "alive": rng.randf() < 0.8,
			"adults": rng.randi_range(0, 400), "births": rng.randi_range(0, 3000), "bride": -1,
			"coast": _ints(rng.randi_range(0, 60), 0, w * h - 1), "x": rng.randi_range(0, w - 1), "y": rng.randi_range(0, h - 1),
			"food": rng.randf_range(0.0, 900.0), "founded": rng.randi_range(0, 29000)})
	return {"format": "ronin-genesis-save", "version": 1, "seed": 1, "preset": "earthlike", "world_name": "Vuth",
		"random_events": true, "tick": 29760, "global_temp_anom": 0.0375, "rng_seed": 1, "rng_state": rng.state,
		"grid": grid, "people": people, "history": history,
		"society": {"civs": civs, "languages": languages, "settlements": settlements},
		"wildlife": {"alive": _bytes(2048, 1, 0.5), "x": _floats(2048, 0.0, 256.0), "y": _floats(2048, 0.0, 160.0)},
		"diseases": {"list": []}, "disasters": {"active": []}, "epochs": {"completed": [537, 9153, 9177, 20313]}}


## Ronin Empires (src/sim/save_io.gd): 208 provinces as 24 parallel packed arrays, 29 realms of about
## 50 fields each, 192 x 192 relation matrices, armies, trade routes, a 2,700-entry chronicle, a war
## log and yearly statistics. A real autosave of this game measured 1.25 MB as JSON.
func _empires() -> Dictionary:
	rng.seed = 2
	var n := 208
	var provinces := {}
	for name in ["owner", "controller", "culture", "religion", "core", "siege_by", "build_type", "build_left",
			"conquered", "plague", "settle_left", "settle_by", "extra_res"]:
		provinces[name] = _ints(n, 0, 28, 0.2, -1)
	for name in ["pop", "dev", "unrest", "devastation", "siege", "food_ratio", "output", "tax_yield", "harvest_mods"]:
		provinces[name] = _floats(n, 0.0, 40.0, 0.2)
	provinces["buildings"] = _bytes(n * 5, 3)
	provinces["is_city"] = _bytes(n, 1, 0.8)
	var realms := []
	for r in 29:
		realms.append({"id": r, "name": _name(), "adjective": _name() + "ine", "gov": rng.randi_range(0, 4), "rank": rng.randi_range(0, 3),
			"alive": rng.randf() < 0.8, "color": Color(rng.randf(), rng.randf(), rng.randf()),
			"arms": {"field": 0, "t1": 2, "t2": 2, "ord": -1, "charge": 6, "count": 1},
			"culture": rng.randi_range(0, 8), "religion": rng.randi_range(0, 5), "capital": rng.randi_range(0, n - 1), "tongue": rng.randi_range(0, 8),
			"ruler": _name(), "ruler_regnal": 1, "ruler_age": rng.randi_range(16, 70), "ruler_since": rng.randi_range(0, 290),
			"ruler_deeds": {"builds": 6, "works": 1}, "dynasty": _name(), "name_counts": {_name(): 1, _name(): 2, _name(): 1},
			"founded": rng.randi_range(-40, 200), "destroyed": -1, "parent": -1, "origin": "founding",
			"treasury": rng.randf_range(0.0, 9000.0), "income_year": rng.randf_range(0.0, 2000.0), "upkeep_year": 0.0,
			"trade_year": rng.randf_range(0.0, 500.0), "patronage_year": rng.randf_range(0.0, 900.0), "manpower": rng.randf_range(0.0, 80.0),
			"manpower_max": 60.0, "policies": PackedInt32Array([1, 1, 1, 1, 1]), "tech": _bytes(30, 1),
			"researching": rng.randi_range(0, 29), "research_progress": rng.randf_range(0.0, 5000.0), "research_rate": rng.randf_range(0.0, 300.0),
			"faction_infl": PackedFloat64Array([rng.randf(), rng.randf(), rng.randf(), rng.randf()]),
			"faction_sat": PackedFloat64Array([rng.randf(), rng.randf(), rng.randf(), rng.randf()]),
			"faction_anger": PackedFloat64Array([0.0, 0.0, 0.0, 0.0]), "stability": rng.randf_range(0.0, 100.0),
			"prestige": rng.randf_range(0.0, 900.0), "culture_points": rng.randf_range(0.0, 4000.0), "great_works": rng.randi_range(0, 12),
			"golden_until": rng.randi_range(0, 300), "war_exhaustion": 0.0, "aggression": rng.randf(), "trust": rng.randf(),
			"is_player": r == 0, "regency": false, "last_rebellion": -100, "last_policy_change": rng.randi_range(0, 290),
			"last_war_end": rng.randi_range(0, 290), "peak_provinces": rng.randi_range(1, 30)})
	var relations := PackedFloat32Array()
	relations.resize(192 * 192)
	var truce := PackedInt32Array()
	truce.resize(192 * 192)
	truce.fill(-1)
	for a in 29:
		for b in 29:
			relations[a * 192 + b] = rng.randf_range(-100.0, 100.0)
			if rng.randf() < 0.05:
				truce[a * 192 + b] = rng.randi_range(200, 400)
	var alliance := PackedByteArray()
	alliance.resize(192 * 192)
	var armies := []
	for i in 20:
		armies.append({"id": i, "realm": rng.randi_range(0, 28), "prov": rng.randi_range(0, n - 1), "path": [], "move_left": 0,
			"men": rng.randf_range(0.5, 9.0), "morale": 1.0, "target": rng.randi_range(0, n - 1), "last_battle": rng.randi_range(0, 3000), "retry_at": -1})
	var routes := []
	for i in 46:
		routes.append({"id": i, "a": rng.randi_range(0, n - 1), "b": rng.randi_range(0, n - 1), "founder": rng.randi_range(0, 28),
			"cost": rng.randf_range(0.5, 3.0), "value": rng.randf_range(0.0, 9.0), "since": rng.randi_range(0, 290), "active": rng.randf() < 0.5})
	var chronicle := []
	for i in 2700:
		var year := i / 9
		chronicle.append({"y": year, "m": i % 12, "kind": KINDS[rng.randi_range(0, KINDS.size() - 1)], "text": _sentence(year),
			"realms": [rng.randi_range(0, 28)], "prov": rng.randi_range(0, n - 1), "imp": rng.randi_range(0, 3)})
	var war_log := []
	for i in 128:
		war_log.append({"id": i, "name": "the %s-%s War" % [_name(), _name()], "kind": "conquest", "start": i * 2, "end": i * 2 + 9,
			"attackers": [rng.randi_range(0, 28)], "defenders": [rng.randi_range(0, 28)], "winner": -1, "provinces": [rng.randi_range(0, n - 1)]})
	var names_used := PackedStringArray()
	for i in 238:
		names_used.append(_name())
	return {"format": "ronin-empires-save", "version": 1, "rules": 1, "seed": "1234", "size": "medium", "initial_realms": 15,
		"world_name": "Dopulesse", "start_year": 1, "year": 293, "month": 0, "end_year": 401, "victory_share": 0.4, "player": 0,
		"rng_seed": 1836581645, "rng_state": rng.state, "names_used": names_used, "provinces": provinces, "realms": realms,
		"relations": relations, "alliance": alliance, "pact": alliance.duplicate(), "truce": truce, "wars": [], "armies": armies,
		"routes": routes, "next_ids": [306, 132, 47], "chronicle": chronicle, "war_log": war_log,
		"snapshots": {"years": _ints(293, 1, 293), "owners": _ints(n * 2, 0, 28), "stats": _series(293 * 29 * 5, 50.0, 5.0)},
		"cooldowns": {"schism": 210, "horde": 49}, "territory_version": 521, "province_dirty": false}


## Ronin Factory (scripts/sim/save_io.gd serialize): buildings as rows of 15 values with inventories,
## changed terrain tiles, belts and the items on them, research progress, a log and production
## statistics. Sized for a large late-game base.
func _factory() -> Dictionary:
	rng.seed = 3
	var buildings := []
	for bid in 2500:
		var inv := []
		for k in rng.randi_range(0, 3):
			inv.append(rng.randi_range(0, 11))
			inv.append(rng.randi_range(1, 200))
		buildings.append([bid, rng.randi_range(1, 14), rng.randi_range(0, 511), rng.randi_range(0, 511), rng.randi_range(0, 3),
			rng.randi_range(-1, 30), rng.randf(), rng.randi_range(0, 4), 0, rng.randi_range(-1, 11), rng.randi_range(0, 20),
			rng.randi_range(0, 100), rng.randi_range(0, 11), rng.randi_range(0, 1), inv])
	var terrain := []
	for i in 3000:
		terrain.append([rng.randi_range(0, 262143), rng.randi_range(0, 4), rng.randi_range(0, 5000)])
	var belts := PackedInt32Array()
	for i in 6000:
		belts.append(rng.randi_range(0, 262143))
		belts.append(rng.randi_range(0, 3))
	var stats := {}
	for name in ["produced", "consumed", "delivered", "spent", "total_produced", "total_consumed", "total_delivered", "total_spent"]:
		stats[name] = _ints(12, 0, 900000)
	for name in ["h_prod", "h_cons", "h_deliv", "l_prod", "l_cons", "l_deliv", "h_demand", "h_supply", "h_drawn", "h_belt_items"]:
		stats[name] = _ints(12 * 60, 0, 5000, 0.3)
	var log := PackedStringArray()
	for i in 100:
		log.append("Tick %d: the %s charter asks for %d %s." % [i * 600, _name(), rng.randi_range(10, 500), ["gears", "plates", "circuits"][i % 3]])
	return {"format": "ronin-factory-save", "version": 1, "seed": 777, "difficulty": 1, "flat": false, "tick": 1234567,
		"stock": _ints(12, 0, 9999), "squall": 0, "terrain": terrain, "buildings": buildings, "b_high": 2500,
		"free_ids": _ints(40, 0, 2499), "belts": belts, "belt_items": _ints(8000, 0, 11, 0.5, -1),
		"prog": {"charter_index": 7, "charter_got": _ints(12, 0, 500), "deadline": 1300000, "seals": 3, "outcome": "",
			"research_done": [0, 1, 2, 3, 5, 8], "research_order": [9, 10, 11], "research_active": 9,
			"research_progress": {9: [12, 40, 0]}, "events": [], "next_event": 1240000, "last_seam": Vector2i(14, -3), "log": log},
		"stats": stats}


## Ronin Startup Wars (src/sim/save_codec.gd): a company simulation with about 60 numbers, weekly
## histories of 432 values, staff, rivals and 89 news items. A real autosave measured 59 KB as JSON.
func _startup() -> Dictionary:
	rng.seed = 4
	var sim := {}
	for i in 60:
		sim["stat_%02d" % i] = rng.randf_range(0.0, 1e6) if i % 2 == 0 else rng.randi_range(0, 500)
	for name in ["hist_cash", "hist_cust", "hist_rival", "hist_burn", "hist_mrr"]:
		var a := []
		var v := 0.0
		for i in 432:
			v = maxf(0.0, v + rng.randf_range(-40.0, 50.0))
			a.append(v)
		sim[name] = a
	var staff := []
	for i in 40:
		staff.append({"name": "%s %s" % [_name(), _name()], "role": ["engineer", "sales", "support", "design"][i % 4],
			"salary": rng.randi_range(30000, 180000), "skill": rng.randf(), "morale": rng.randf(), "hired_week": rng.randi_range(0, 143)})
	var news := []
	for i in 89:
		news.append({"kind": ["company", "market", "rival"][i % 3], "text": _sentence(i).to_upper(), "week": i})
	sim["staff"] = staff
	sim["news"] = news
	sim["rivals"] = [{"name": "Kitchen Table Ltd", "cash": 81000.0, "share": 0.21}, {"name": "Five Year Plan", "cash": 42000.5, "share": 0.13}]
	return {"format": "ronin-startup-wars-save", "version": 1, "game_version": "1", "company": "Ronin Labs", "week": 143,
		"cash": 567500.191150097, "saved_at": "2026-12-25T09:32:00", "sim": sim}


## Ronin Agent Arena (src/league/profile.gd): a player profile with six bot scripts written by the
## player, career numbers, unlocked arenas and recent matches. A real profile measured 12 KB as JSON.
func _arena() -> Dictionary:
	rng.seed = 5
	var bots := []
	for b in 6:
		var src := "# %s, a bot by the player\n\nfunc tick()\n" % _name()
		for line in rng.randi_range(20, 60):
			src += "  if enemy_distance() < %d:\n    turn(%d)\n    fire()\n" % [rng.randi_range(2, 30), rng.randi_range(-90, 90)]
		bots.append({"id": "b%d" % b, "name": _name(), "source": src, "wins": rng.randi_range(0, 90), "losses": rng.randi_range(0, 90)})
	var matches := []
	for i in 50:
		matches.append({"opponent": _name(), "arena": "a%d" % (i % 7), "score": Vector2i(rng.randi_range(0, 5), rng.randi_range(0, 5)),
			"rating_after": 1000 + i * 3, "seed": rng.randi()})
	return {"format": "ronin-arena-profile", "version": 2, "name": "Player One", "rating": 1300, "bots": bots, "matches": matches,
		"career": {"d1": {"won": 5, "lost": 2}, "d2": {"won": 1, "lost": 4}}, "unlocked": ["a0", "a1", "a2", "a3"],
		"settings": {"volume": 0.8, "fullscreen": true, "speed": 2}}


func _emit(line: String) -> void:
	_lines.append(line)
	print(line)


func _wipe(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		_wipe(dir.path_join(sub))
	for f in d.get_files():
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
