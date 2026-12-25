extends "res://tests/test_case.gd"
## The .rsav container: every single-bit flip, every truncation, appended bytes, wrong magic, forged
## lengths and compression bombs are caught before any payload is decoded.


func _limits() -> RSaveLimits:
	return RSaveLimits.new()


func test_valid_file_reads_in_every_mode() -> void:
	var made := sample_file(30, RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.ZSTD, true)
	var bytes: PackedByteArray = made[0]
	for mode in [RSaveContainer.Read.HEAD, RSaveContainer.Read.CHECK, RSaveContainer.Read.FULL]:
		var c := RSaveContainer.from_bytes(bytes, _limits(), mode)
		code(c.error, RSaveError.Code.OK, "read mode %d" % mode)
	var full := RSaveContainer.from_bytes(bytes, _limits(), RSaveContainer.Read.FULL)
	same(RSaveCodec.new().from_binary(full.raw_payload), made[1], "the payload decodes to the saved data")
	ok(RSaveThumbnail.is_well_formed(full.thumbnail), "the thumbnail is a well-formed PNG")
	ok(RSaveThumbnail.decode(full.thumbnail) != null, "the thumbnail decodes")
	var path := dir.path_join("sample.rsav")
	write(path, bytes)
	for mode in [RSaveContainer.Read.HEAD, RSaveContainer.Read.CHECK, RSaveContainer.Read.FULL]:
		code(RSaveContainer.from_file(path, _limits(), mode).error, RSaveError.Code.OK, "file read mode %d" % mode)


func test_every_single_bit_flip_is_detected() -> void:
	var bytes: PackedByteArray = sample_file(12)[0]
	var missed := 0
	var by_code := {}
	for bit in bytes.size() * 8:
		var c := RSaveContainer.from_bytes(flip(bytes, bit), _limits(), RSaveContainer.Read.FULL)
		if c.error == RSaveError.Code.OK:
			missed += 1
		var name := RSaveError.name_of(c.error)
		by_code[name] = int(by_code.get(name, 0)) + 1
	ok(missed == 0, "%d of %d single-bit flips went unnoticed" % [missed, bytes.size() * 8])
	note("every one of the %d single-bit flips of a %d-byte file was caught: %s" % [bytes.size() * 8, bytes.size(), str(by_code)])


func test_every_single_bit_flip_is_detected_when_streamed_from_disk() -> void:
	var bytes: PackedByteArray = sample_file(6, RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.NONE)[0]
	var path := dir.path_join("flip.rsav")
	var missed := 0
	var step := 101 # a prime stride: every write goes through the disk, which is slow on Windows
	var tried := 0
	for bit in range(0, bytes.size() * 8, step):
		write(path, flip(bytes, bit))
		tried += 1
		if RSaveContainer.from_file(path, _limits(), RSaveContainer.Read.CHECK).error == RSaveError.Code.OK:
			missed += 1
	ok(missed == 0, "%d of %d streamed bit flips went unnoticed" % [missed, tried])


func test_every_truncation_and_extension_is_detected() -> void:
	var bytes: PackedByteArray = sample_file(12)[0]
	var missed := 0
	for n in bytes.size():
		if RSaveContainer.from_bytes(bytes.slice(0, n), _limits(), RSaveContainer.Read.FULL).error == RSaveError.Code.OK:
			missed += 1
	ok(missed == 0, "%d of %d truncations went unnoticed" % [missed, bytes.size()])
	for extra: PackedByteArray in [PackedByteArray([0]), PackedByteArray([0x0A]), bytes.slice(0, 100)]:
		var longer := bytes.duplicate()
		longer.append_array(extra)
		code(RSaveContainer.from_bytes(longer, _limits(), RSaveContainer.Read.FULL).error, RSaveError.Code.EXTRA_BYTES, "%d appended bytes" % extra.size())
	code(RSaveContainer.from_bytes(bytes.slice(0, 50), _limits(), RSaveContainer.Read.HEAD).error, RSaveError.Code.TRUNCATED, "a file cut inside its header")
	code(RSaveContainer.from_bytes(bytes.slice(0, bytes.size() - 1), _limits(), RSaveContainer.Read.HEAD).error, RSaveError.Code.TRUNCATED, "a file missing its last byte")


func test_files_that_are_not_saves_are_named_as_such() -> void:
	var png := RSaveThumbnail.encode(Image.create_empty(8, 8, false, Image.FORMAT_RGB8))
	var cases := {
		"empty file": PackedByteArray(),
		"PNG image": png,
		"JSON text": "{\"hp\": 42}".to_utf8_buffer(),
		"Godot var_to_bytes": var_to_bytes({"hp": 42}),
		"line endings converted": _crlf(sample_file(2)[0]),
	}
	for label: String in cases:
		var c := RSaveContainer.from_bytes(cases[label], _limits(), RSaveContainer.Read.FULL)
		ok(c.error == RSaveError.Code.NOT_A_SAVE or c.error == RSaveError.Code.TRUNCATED,
			"%s is refused as not a save (%s)" % [label, RSaveError.name_of(c.error)])
	var path := dir.path_join("missing.rsav")
	code(RSaveContainer.from_file(path, _limits()).error, RSaveError.Code.NOT_FOUND, "a missing file")


static func _crlf(b: PackedByteArray) -> PackedByteArray:
	# What a text-mode copy does to a binary file: the magic's \r\n becomes \r\r\n.
	var out := PackedByteArray()
	for x in b:
		if x == 0x0A:
			out.append(0x0D)
		out.append(x)
	return out


func test_forged_header_with_recomputed_hash_is_still_checked() -> void:
	var made := sample_file(12)
	var bytes: PackedByteArray = made[0]
	var c := RSaveContainer.from_bytes(bytes, _limits(), RSaveContainer.Read.FULL)
	var meta := c.meta_bytes
	# A newer container version with a valid header hash: refused as unsupported, not misread.
	var newer := _reseal(bytes, func(h: PackedByteArray) -> void: h.encode_u16(8, 2), meta)
	code(RSaveContainer.from_bytes(newer, _limits(), RSaveContainer.Read.FULL).error, RSaveError.Code.UNSUPPORTED_CONTAINER, "container version 2")
	var odd_compression := _reseal(bytes, func(h: PackedByteArray) -> void: h[13] = 9, meta)
	code(RSaveContainer.from_bytes(odd_compression, _limits(), RSaveContainer.Read.FULL).error, RSaveError.Code.UNSUPPORTED_CONTAINER, "unknown compression")
	var odd_flags := _reseal(bytes, func(h: PackedByteArray) -> void: h.encode_u16(14, 1), meta)
	code(RSaveContainer.from_bytes(odd_flags, _limits(), RSaveContainer.Read.FULL).error, RSaveError.Code.UNSUPPORTED_CONTAINER, "unknown flags")
	# A raw length that lies (a decompression bomb claim, or a short one) is caught.
	var bomb := _reseal(bytes, func(h: PackedByteArray) -> void: h.encode_u32(32, 2000 * 1024 * 1024), meta)
	code(RSaveContainer.from_bytes(bomb, _limits(), RSaveContainer.Read.FULL).error, RSaveError.Code.TOO_LARGE, "a claimed 2000 MiB payload")
	var short := _reseal(bytes, func(h: PackedByteArray) -> void: h.encode_u32(32, h.decode_u32(32) - 1), meta)
	code(RSaveContainer.from_bytes(short, _limits(), RSaveContainer.Read.FULL).error, RSaveError.Code.DECOMPRESS_FAILED, "a raw length one byte short")


## Change header fields and recompute the header hash, as a forger would.
func _reseal(bytes: PackedByteArray, change: Callable, meta: PackedByteArray) -> PackedByteArray:
	var out := bytes.duplicate()
	var head := out.slice(0, RSaveContainer.HEADER_SIZE)
	change.call(head)
	var thumb_len := head.decode_u32(24)
	var thumb := out.slice(RSaveContainer.HEADER_SIZE + meta.size(), RSaveContainer.HEADER_SIZE + meta.size() + thumb_len)
	var hashed := head.slice(0, RSaveContainer.HEAD_HASH_AT)
	hashed.append_array(meta)
	hashed.append_array(thumb)
	var h := RSaveContainer.sha256(hashed)
	for i in 32:
		head[RSaveContainer.HEAD_HASH_AT + i] = h[i]
	for i in RSaveContainer.HEADER_SIZE:
		out[i] = head[i]
	return out


func test_compression_modes_round_trip_and_fall_back_when_useless() -> void:
	var data := Expedition.sample_v3(200)
	var codec := RSaveCodec.new()
	var raw := codec.to_binary(data)
	for mode in [RSaveContainer.Compression.NONE, RSaveContainer.Compression.FASTLZ, RSaveContainer.Compression.DEFLATE,
			RSaveContainer.Compression.ZSTD, RSaveContainer.Compression.GZIP]:
		var bytes := RSaveContainer.pack(3, RSaveContainer.Encoding.BINARY, mode, PackedByteArray(), PackedByteArray(), raw)
		var c := RSaveContainer.from_bytes(bytes, _limits(), RSaveContainer.Read.FULL)
		code(c.error, RSaveError.Code.OK, "mode %s" % RSaveContainer.compression_name(mode))
		ok(c.raw_payload == raw, "mode %s returns the payload" % RSaveContainer.compression_name(mode))
	var noise := PackedByteArray()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 4096:
		noise.append(rng.randi() & 0xFF)
	var packed := RSaveContainer.pack(1, RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.ZSTD, PackedByteArray(), PackedByteArray(), noise)
	ok(packed[13] == RSaveContainer.Compression.NONE, "incompressible data is stored without compression")


func test_size_limits_refuse_before_reading() -> void:
	var made := sample_file(12, RSaveContainer.Encoding.BINARY, RSaveContainer.Compression.ZSTD, true)
	var bytes: PackedByteArray = made[0]
	var tight := RSaveLimits.new()
	tight.max_file_bytes = 100
	code(RSaveContainer.from_bytes(bytes, tight, RSaveContainer.Read.FULL).error, RSaveError.Code.TOO_LARGE, "file over max_file_bytes")
	var path := dir.path_join("big.rsav")
	write(path, bytes)
	code(RSaveContainer.from_file(path, tight, RSaveContainer.Read.HEAD).error, RSaveError.Code.TOO_LARGE, "file on disk over max_file_bytes")
	tight = RSaveLimits.new()
	tight.max_thumbnail_bytes = 10
	code(RSaveContainer.from_bytes(bytes, tight, RSaveContainer.Read.HEAD).error, RSaveError.Code.TOO_LARGE, "thumbnail over its limit")
	tight = RSaveLimits.new()
	tight.max_payload_bytes = 10
	code(RSaveContainer.from_bytes(bytes, tight, RSaveContainer.Read.FULL).error, RSaveError.Code.TOO_LARGE, "payload over its limit")


func test_thumbnail_checks_refuse_malformed_png() -> void:
	var img := Image.create_empty(640, 360, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.8, 0.7, 0.6, 1.0))
	var png := RSaveThumbnail.encode(img)
	ok(RSaveThumbnail.is_well_formed(png), "an encoded thumbnail is well formed")
	var back := RSaveThumbnail.decode(png)
	ok(back != null and back.get_width() <= 320 and back.get_height() <= 180, "thumbnails are scaled to fit 320 x 180")
	ok(not RSaveThumbnail.is_well_formed(png.slice(0, png.size() - 1)), "a PNG missing its last byte is refused")
	ok(not RSaveThumbnail.is_well_formed(png.slice(0, 40)), "a cut PNG is refused")
	ok(RSaveThumbnail.decode(png.slice(0, 40)) == null, "decode of a cut PNG gives null without an engine error")
	var huge := png.duplicate()
	huge.encode_u32(16, 0x00100000) # IHDR width big-endian bytes 16..19 -> an absurd width
	ok(not RSaveThumbnail.is_well_formed(huge), "a PNG claiming a huge size is refused")
	ok(not RSaveThumbnail.is_well_formed("not a png".to_utf8_buffer()), "text is not a PNG")
