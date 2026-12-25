extends "res://tests/test_case.gd"
## Fuzzing with a fixed seed: thousands of mutated files, resealed files whose checksums were fixed up
## after the change (so the decoder itself is attacked), and random damage to whole slot folders. The
## properties: no crash, no engine error, and never a successful load of data other than what was saved.

const SEED := 20261225
const FILE_MUTANTS := 50000
const RESEALED := 10000
const SLOT_ROUNDS := 300

var rng := RandomNumberGenerator.new()


func _bases() -> Array:
	var out := []
	out.append(sample_file(40, RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.ZSTD, true))
	out.append(sample_file(15, RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.NONE))
	out.append(sample_file(15, RSaveContainer.Encoding.JSON, RSaveContainer.Compression.NONE))
	out.append(sample_file(25, RSaveContainer.Encoding.JSON, RSaveContainer.Compression.DEFLATE))
	out.append(sample_file(25, RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.GZIP))
	out.append(sample_file(25, RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.FASTLZ))
	out.append([fixture("expedition-v1.rsav"), golden("expedition-v1-as-v3.json")])
	out.append([fixture("expedition-v2.rsav"), golden("expedition-v2-as-v3.json")])
	return out


func _mutate(b: PackedByteArray, other: PackedByteArray) -> PackedByteArray:
	var m := b.duplicate()
	for round in rng.randi_range(1, 3):
		var n := m.size()
		match rng.randi_range(0, 9):
			0: # flip 1 to 8 bits
				if n > 0:
					for i in rng.randi_range(1, 8):
						m = flip(m, rng.randi_range(0, n * 8 - 1))
			1: # overwrite bytes
				if n > 0:
					for i in rng.randi_range(1, 6):
						m[rng.randi_range(0, n - 1)] = rng.randi() & 0xFF
			2: # truncate
				m = m.slice(0, rng.randi_range(0, n))
			3: # append
				for i in rng.randi_range(1, 64):
					m.append(rng.randi() & 0xFF)
			4: # insert
				var at := rng.randi_range(0, n)
				var ins := PackedByteArray()
				for i in rng.randi_range(1, 16):
					ins.append(rng.randi() & 0xFF)
				var head := m.slice(0, at)
				head.append_array(ins)
				head.append_array(m.slice(at))
				m = head
			5: # delete a range
				if n > 0:
					var at := rng.randi_range(0, n - 1)
					var head := m.slice(0, at)
					head.append_array(m.slice(mini(n, at + rng.randi_range(1, 32))))
					m = head
			6: # splice with another file
				var cut := rng.randi_range(0, mini(n, other.size()))
				var head := m.slice(0, cut)
				head.append_array(other.slice(cut))
				m = head
			7: # header field set to an edge value
				if n >= 40:
					var at: int = [8, 10, 16, 20, 24, 28, 32, 36][rng.randi_range(0, 7)]
					var values: Array[int] = [0, 1, 0xFFFFFFFF, 0x7FFFFFFF, n, n + 1, n - 1, rng.randi()]
					m.encode_u32(at, values[rng.randi_range(0, values.size() - 1)])
			8: # zero a range
				if n > 0:
					var at := rng.randi_range(0, n - 1)
					for i in range(at, mini(n, at + rng.randi_range(1, 64))):
						m[i] = 0
			9: # random bytes, sometimes keeping the magic
				var junk := PackedByteArray()
				for i in rng.randi_range(0, 400):
					junk.append(rng.randi() & 0xFF)
				if rng.randf() < 0.5:
					var magic := RSaveContainer.MAGIC.duplicate()
					magic.append_array(junk)
					junk = magic
				m = junk
	return m


func test_mutated_files_never_crash_or_load_wrong_data() -> void:
	rng.seed = SEED
	var store := make_store()
	var bases := _bases()
	var wrong := 0
	var accepted := 0
	var outcomes := {}
	for i in FILE_MUTANTS:
		var base: Array = bases[rng.randi_range(0, bases.size() - 1)]
		var other: Array = bases[rng.randi_range(0, bases.size() - 1)]
		var mutant := _mutate(base[0], other[0])
		var r := store.read_bytes(mutant)
		var name := r.error_name()
		outcomes[name] = int(outcomes.get(name, 0)) + 1
		if r.ok:
			accepted += 1
			if not (exact(r.data, base[1]) or exact(r.data, other[1])):
				wrong += 1
				if wrong <= 3:
					failures.append("mutant %d loaded data that was never saved" % i)
	ok(wrong == 0, "%d mutants loaded wrong data" % wrong)
	note("fuzz: %d mutated files (seed %d): 0 crashes, %d wrong successes, %d loaded the original data (a mutation that changed nothing that matters, e.g. a splice of two identical files), outcomes %s" % [FILE_MUTANTS, SEED, wrong, accepted, str(outcomes)])


func test_resealed_payloads_reach_the_decoder_safely() -> void:
	# A forger fixes the checksums after the change, so every mutant gets past the container and the
	# codec, migrations and schema face it directly. Only zstd, FastLZ and stored payloads are used
	# here; Deflate and gzip are covered below.
	rng.seed = SEED + 1
	var store := make_store()
	var codec := RSaveCodec.new()
	var sources: Array = []
	for s in [Expedition.sample_v3(30), Expedition.sample_v1()]:
		sources.append([codec.to_binary(s), RSaveContainer.Encoding.BINARY, 3 if s.has("map_size") else 1])
		sources.append([codec.to_json(s).to_utf8_buffer(), RSaveContainer.Encoding.JSON, 3 if s.has("map_size") else 1])
	var outcomes := {}
	var loaded := 0
	var bad_loads := 0
	for i in RESEALED:
		var src: Array = sources[rng.randi_range(0, sources.size() - 1)]
		var other: Array = sources[rng.randi_range(0, sources.size() - 1)]
		var raw := _mutate(src[0], other[0])
		var mode: int = [RSaveContainer.Compression.NONE, RSaveContainer.Compression.ZSTD, RSaveContainer.Compression.FASTLZ][i % 3]
		var meta := RSaveMeta.new()
		meta.schema_version = src[2]
		var file := RSaveContainer.pack(src[2], src[1], mode, codec.to_binary(meta.to_dict()), PackedByteArray(), raw)
		var r := store.read_bytes(file)
		outcomes[r.error_name()] = int(outcomes.get(r.error_name(), 0)) + 1
		if r.ok:
			loaded += 1
			if not Expedition.schema().validate(r.data).is_empty():
				bad_loads += 1
	ok(bad_loads == 0, "%d resealed mutants loaded data outside the schema" % bad_loads)
	note("fuzz: %d resealed payload mutants (seed %d): %d loaded and every one matched the schema, outcomes %s" % [RESEALED, SEED + 1, loaded, str(outcomes)])


func test_resealed_compressed_garbage_fails_cleanly() -> void:
	# Garbage in place of a compressed stream, with valid checksums. zstd and FastLZ fail silently;
	# Godot's own Deflate and gzip decoders print one engine error per bad stream (not a crash), so this
	# test declares them.
	rng.seed = SEED + 2
	var store := make_store()
	var codec := RSaveCodec.new()
	var meta_bytes := codec.to_binary(RSaveMeta.new().to_dict())
	var raw := codec.to_binary(Expedition.sample_v3(30))
	var noisy := 0
	var cases := 0
	for mode in [RSaveContainer.Compression.ZSTD, RSaveContainer.Compression.FASTLZ, RSaveContainer.Compression.DEFLATE, RSaveContainer.Compression.GZIP]:
		var good := RSaveContainer.pack(3, RSaveContainer.Encoding.BINARY, mode, meta_bytes, PackedByteArray(), raw)
		var stored_len := good.decode_u32(28)
		for i in 60:
			var garbage := PackedByteArray()
			for j in rng.randi_range(1, stored_len + 50):
				garbage.append(rng.randi() & 0xFF)
			if rng.randf() < 0.5:
				garbage = _mutate(good.slice(good.size() - stored_len), garbage)
			var file := _repack_stored(good, garbage, meta_bytes)
			var noisy_mode: bool = mode == RSaveContainer.Compression.DEFLATE or mode == RSaveContainer.Compression.GZIP
			# Godot's Deflate and gzip decoders print an engine error for a bad stream; pause printing for
			# those calls only, so the console of a test run stays readable.
			Engine.print_error_messages = not noisy_mode
			var r := store.read_bytes(file)
			Engine.print_error_messages = true
			cases += 1
			ok(not r.ok or exact(r.data, Expedition.sample_v3(30)), "garbage %s stream %d never loads other data" % [RSaveContainer.compression_name(mode), i])
			if mode == RSaveContainer.Compression.DEFLATE or mode == RSaveContainer.Compression.GZIP:
				noisy += 1
	allowed_engine_errors = noisy
	note("fuzz: %d garbage compressed streams with valid checksums (seed %d), all refused cleanly; for the %d Deflate/gzip ones Godot's own decoder reports an engine error (printing paused for those calls)" % [cases, SEED + 2, noisy])


## A file whose stored payload is replaced, with the payload length and both hashes fixed up.
func _repack_stored(good: PackedByteArray, stored: PackedByteArray, meta_bytes: PackedByteArray) -> PackedByteArray:
	var head := good.slice(0, RSaveContainer.HEADER_SIZE)
	head.encode_u32(28, stored.size())
	var ph := RSaveContainer.sha256(stored)
	for i in 32:
		head[RSaveContainer.PAYLOAD_HASH_AT + i] = ph[i]
	var hashed := head.slice(0, RSaveContainer.HEAD_HASH_AT)
	hashed.append_array(meta_bytes)
	var hh := RSaveContainer.sha256(hashed)
	for i in 32:
		head[RSaveContainer.HEAD_HASH_AT + i] = hh[i]
	var out := head
	out.append_array(meta_bytes)
	out.append_array(stored)
	return out


func test_random_damage_to_a_slot_folder_never_loads_wrong_data() -> void:
	rng.seed = SEED + 3
	var store := make_store()
	var states := {}
	var counts := {"loaded own file": 0, "recovered": 0, "nothing loaded": 0}
	var missed := 0
	for round in SLOT_ROUNDS:
		store.delete_slot("slot")
		for i in store.autosave_count:
			store.delete_slot("autosave-%d" % i)
		# Three saves of the slot and two autosaves, each a distinct state.
		for k in 3:
			var s := Expedition.sample_v3(5 + k)
			s["clock"]["day"] = round * 10 + k + 1
			states[s["clock"]["day"]] = s
			store.save_slot("slot", s)
		for k in 2:
			var s := Expedition.sample_v3(9 + k)
			s["clock"]["day"] = round * 10 + 5 + k
			states[s["clock"]["day"]] = s
			store.autosave(s)
		var path := store.slot_path("slot")
		var intact := {}
		for p in [path, path + ".bak", store.slot_path("autosave-0"), store.slot_path("autosave-1")]:
			var roll := rng.randf()
			if roll < 0.25:
				DirAccess.remove_absolute(p)
			elif roll < 0.6:
				var b := read(p)
				write(p, _mutate(b, b))
			else:
				intact[p] = true
		var r := store.load_slot("slot")
		if r.ok:
			var day := int(r.data["clock"]["day"])
			if not states.has(day) or not exact(r.data, states[day]):
				failures.append("round %d loaded data that was never saved" % round)
			counts["recovered" if r.recovered_from != "" else "loaded own file"] += 1
		else:
			counts["nothing loaded"] += 1
			if intact.has(path) or intact.has(path + ".bak"):
				missed += 1
				if missed <= 3:
					failures.append("round %d: an intact file of the slot was there but nothing loaded (%s)" % [round, r.detail])
	note("fuzz: %d slot folders with random deletions and damage to the file, backup and autosaves (seed %d): %s, no wrong data" % [SLOT_ROUNDS, SEED + 3, str(counts)])
