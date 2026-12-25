class_name RSaveContainer
extends RefCounted
## The .rsav file format: a fixed header, then the metadata, the thumbnail and the payload.
##
## [codeblock]
## offset size field (little-endian)
##   0     8   magic 89 52 53 41 56 45 0D 0A  ("\x89RSAVE\r\n": catches 7-bit and line-ending damage)
##   8     2   container version (1)
##  10     2   header size (104 in version 1; later versions append fields and keep this layout)
##  12     1   payload encoding: 1 binary, 2 JSON
##  13     1   compression: 0 none, 1 FastLZ, 2 Deflate, 3 Zstandard, 4 gzip
##  14     2   flags (0)
##  16     4   schema version of the game's data
##  20     4   metadata length
##  24     4   thumbnail length (PNG, 0 when there is none)
##  28     4   payload length as stored
##  32     4   payload length after decompression
##  36     4   reserved (0)
##  40    32   SHA-256 of the stored payload
##  72    32   SHA-256 of header bytes [0, 72) and [104, header size), the metadata and the thumbnail
## [/codeblock]
## Every byte of a file is covered by one of the two hashes, and the length of the file must equal
## the header size plus the three section lengths, so a truncated file, an appended byte or any bit
## flip is caught before anything is decoded.

const VERSION := 1
const HEADER_SIZE := 104
const HEAD_HASH_AT := 72
const PAYLOAD_HASH_AT := 40

enum Encoding { BINARY = 1, JSON = 2 }
enum Compression { NONE = 0, FASTLZ = 1, DEFLATE = 2, ZSTD = 3, GZIP = 4 }
## How much of a file [method from_file] reads: HEAD checks the header, metadata and thumbnail only;
## CHECK also streams the payload through SHA-256 without keeping it; FULL reads, checks and
## decompresses the payload into [member raw_payload].
enum Read { HEAD, CHECK, FULL }

static var MAGIC := PackedByteArray([0x89, 0x52, 0x53, 0x41, 0x56, 0x45, 0x0D, 0x0A])
const _CHUNK := 1024 * 1024

var container_version: int = 0
var header_size: int = 0
var encoding: int = 0
var compression: int = 0
var flags: int = 0
var schema_version: int = 0
var meta_length: int = 0
var thumbnail_length: int = 0
var payload_length: int = 0
var raw_length: int = 0
var payload_sha256 := PackedByteArray()
var header_sha256 := PackedByteArray()
var file_size: int = 0
var meta_bytes := PackedByteArray()
var thumbnail := PackedByteArray()
## The decompressed payload (FULL reads only).
var raw_payload := PackedByteArray()
## True once the payload hash was checked (CHECK and FULL reads).
var payload_checked: bool = false
## True once the header, metadata and thumbnail matched their SHA-256 and the header was understood
## (a container version, encoding, compression and flags this library reads), so that what it says can
## be trusted. It stays true when a read then stops with [constant RSaveError.Code.OVER_LIMITS] at the
## file or payload size, so the metadata of such a file can still be shown.
var head_checked: bool = false
## The [RSaveLimits] property the file is over when [member error] is
## [constant RSaveError.Code.OVER_LIMITS] ("max_file_bytes", "max_payload_bytes", "max_meta_bytes" or
## "max_thumbnail_bytes"); "" otherwise.
var over_limit: String = ""
## [enum RSaveError.Code], 0 when the file passed every check the read mode asked for.
var error: int = RSaveError.Code.OK
var error_detail: String = ""


## Build the bytes of a file. Compression is skipped (and recorded as NONE) when it would not make the
## payload smaller.
static func pack(schema: int, payload_encoding: int, compression_mode: int, meta: PackedByteArray,
		thumb: PackedByteArray, raw: PackedByteArray) -> PackedByteArray:
	var mode := compression_mode
	var stored := raw
	if mode != Compression.NONE and raw.size() > 0:
		stored = raw.compress(godot_mode(mode))
		if stored.is_empty() or stored.size() >= raw.size():
			stored = raw
			mode = Compression.NONE
	else:
		mode = Compression.NONE
	var head := PackedByteArray()
	head.resize(HEADER_SIZE)
	for i in MAGIC.size():
		head[i] = MAGIC[i]
	head.encode_u16(8, VERSION)
	head.encode_u16(10, HEADER_SIZE)
	head[12] = payload_encoding
	head[13] = mode
	head.encode_u16(14, 0)
	head.encode_u32(16, schema)
	head.encode_u32(20, meta.size())
	head.encode_u32(24, thumb.size())
	head.encode_u32(28, stored.size())
	head.encode_u32(32, raw.size())
	head.encode_u32(36, 0)
	var ph := sha256(stored)
	for i in 32:
		head[PAYLOAD_HASH_AT + i] = ph[i]
	var hh := _head_hash(head, meta, thumb)
	for i in 32:
		head[HEAD_HASH_AT + i] = hh[i]
	var out := head
	out.append_array(meta)
	out.append_array(thumb)
	out.append_array(stored)
	return out


## Read and check a file. Never prints an engine error: every problem lands in [member error].
## A file over [param limits] fails with [constant RSaveError.Code.OVER_LIMITS], never with a damage
## code: sections over their limit are not read, so damage inside them cannot be seen. Damage that the
## read does see first (a wrong length, a header or payload that fails its hash) is reported as such.
static func from_file(path: String, limits: RSaveLimits, mode: int = Read.FULL) -> RSaveContainer:
	var c := RSaveContainer.new()
	if not FileAccess.file_exists(path):
		return c._failed(RSaveError.Code.NOT_FOUND, "no file at %s" % path.get_file())
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return c._failed(RSaveError.Code.IO_ERROR, "could not open %s (error %d)" % [path.get_file(), FileAccess.get_open_error()])
	c.file_size = f.get_length()
	var head := f.get_buffer(mini(c.file_size, HEADER_SIZE))
	if not c._parse_head(head) or not c._sections_within(limits):
		return c
	var ext := _read_exactly(f, c.header_size - HEADER_SIZE)
	c.meta_bytes = _read_exactly(f, c.meta_length)
	c.thumbnail = _read_exactly(f, c.thumbnail_length)
	if ext.size() != c.header_size - HEADER_SIZE or c.meta_bytes.size() != c.meta_length or c.thumbnail.size() != c.thumbnail_length:
		return c._failed(RSaveError.Code.IO_ERROR, "the header sections could not be read")
	if not c._check_head_hash(head, ext):
		return c
	# The file limit bounds what is read: the payload of a file over it is not read, not even hashed.
	if c.file_size > limits.max_file_bytes:
		return c._over("max_file_bytes", "the file is %d bytes, over the limit of %d" % [c.file_size, limits.max_file_bytes])
	if mode == Read.HEAD:
		c._payload_within(limits)
		return c
	if mode == Read.CHECK:
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		var left := c.payload_length
		while left > 0:
			var piece := f.get_buffer(mini(left, _CHUNK))
			if piece.is_empty():
				return c._failed(RSaveError.Code.IO_ERROR, "the payload could not be read")
			ctx.update(piece)
			left -= piece.size()
		if ctx.finish() != c.payload_sha256:
			return c._failed(RSaveError.Code.PAYLOAD_CORRUPT, "the payload does not match its SHA-256")
		c.payload_checked = true
		c._payload_within(limits)
		return c
	var stored := _read_exactly(f, c.payload_length)
	if stored.size() != c.payload_length:
		return c._failed(RSaveError.Code.IO_ERROR, "the payload could not be read")
	c._finish_payload(stored, limits)
	return c


static func _read_exactly(f: FileAccess, n: int) -> PackedByteArray:
	if n <= 0:
		return PackedByteArray()
	return f.get_buffer(n)


## Check a file held in memory, in the given read mode.
static func from_bytes(bytes: PackedByteArray, limits: RSaveLimits, mode: int = Read.FULL) -> RSaveContainer:
	var c := RSaveContainer.new()
	c.file_size = bytes.size()
	var head := bytes.slice(0, mini(c.file_size, HEADER_SIZE))
	if not c._parse_head(head) or not c._sections_within(limits):
		return c
	var at := c.header_size
	var ext := bytes.slice(HEADER_SIZE, at)
	c.meta_bytes = bytes.slice(at, at + c.meta_length)
	at += c.meta_length
	c.thumbnail = bytes.slice(at, at + c.thumbnail_length)
	at += c.thumbnail_length
	if not c._check_head_hash(head, ext):
		return c
	if c.file_size > limits.max_file_bytes:
		return c._over("max_file_bytes", "the file is %d bytes, over the limit of %d" % [c.file_size, limits.max_file_bytes])
	if mode == Read.HEAD:
		c._payload_within(limits)
		return c
	var stored := bytes.slice(at, at + c.payload_length)
	if mode == Read.CHECK:
		if sha256(stored) != c.payload_sha256:
			return c._failed(RSaveError.Code.PAYLOAD_CORRUPT, "the payload does not match its SHA-256")
		c.payload_checked = true
		c._payload_within(limits)
		return c
	c._finish_payload(stored, limits)
	return c


## Godot's FileAccess compression mode for a container compression code.
static func godot_mode(mode: int) -> int:
	match mode:
		Compression.FASTLZ:
			return FileAccess.COMPRESSION_FASTLZ
		Compression.DEFLATE:
			return FileAccess.COMPRESSION_DEFLATE
		Compression.GZIP:
			return FileAccess.COMPRESSION_GZIP
	return FileAccess.COMPRESSION_ZSTD


static func compression_name(mode: int) -> String:
	match mode:
		Compression.NONE:
			return "none"
		Compression.FASTLZ:
			return "FastLZ"
		Compression.DEFLATE:
			return "Deflate"
		Compression.ZSTD:
			return "Zstandard"
		Compression.GZIP:
			return "gzip"
	return "unknown (%d)" % mode


static func encoding_name(mode: int) -> String:
	match mode:
		Encoding.BINARY:
			return "binary"
		Encoding.JSON:
			return "JSON"
	return "unknown (%d)" % mode


static func sha256(bytes: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty():
		ctx.update(bytes)
	return ctx.finish()


static func _head_hash(head: PackedByteArray, meta: PackedByteArray, thumb: PackedByteArray,
		ext: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(head.slice(0, HEAD_HASH_AT))
	for part in [ext, meta, thumb]:
		if not (part as PackedByteArray).is_empty():
			ctx.update(part)
	return ctx.finish()


func _parse_head(head: PackedByteArray) -> bool:
	var n := head.size()
	for i in mini(n, MAGIC.size()):
		if head[i] != MAGIC[i]:
			_failed(RSaveError.Code.NOT_A_SAVE, "the file does not start with the Ronin Save signature")
			return false
	if n < HEADER_SIZE:
		_failed(RSaveError.Code.TRUNCATED, "the file is %d bytes, shorter than a header" % file_size)
		return false
	container_version = head.decode_u16(8)
	header_size = head.decode_u16(10)
	encoding = head[12]
	compression = head[13]
	flags = head.decode_u16(14)
	schema_version = head.decode_u32(16)
	meta_length = head.decode_u32(20)
	thumbnail_length = head.decode_u32(24)
	payload_length = head.decode_u32(28)
	raw_length = head.decode_u32(32)
	payload_sha256 = head.slice(PAYLOAD_HASH_AT, PAYLOAD_HASH_AT + 32)
	header_sha256 = head.slice(HEAD_HASH_AT, HEAD_HASH_AT + 32)
	if header_size < HEADER_SIZE:
		_failed(RSaveError.Code.HEADER_CORRUPT, "header size %d is smaller than %d" % [header_size, HEADER_SIZE])
		return false
	var expected := header_size + meta_length + thumbnail_length + payload_length
	if expected > file_size:
		_failed(RSaveError.Code.TRUNCATED, "the file is %d bytes, its header describes %d" % [file_size, expected])
		return false
	if expected < file_size:
		_failed(RSaveError.Code.EXTRA_BYTES, "the file is %d bytes, its header describes %d" % [file_size, expected])
		return false
	return true


# The metadata and thumbnail are read whole to check the header hash, so their limits apply before
# that check: a file with a section over its limit is reported OVER_LIMITS, unchecked.
func _sections_within(limits: RSaveLimits) -> bool:
	if meta_length > limits.max_meta_bytes:
		_over("max_meta_bytes", "the metadata is %d bytes, over the limit of %d" % [meta_length, limits.max_meta_bytes])
		return false
	if thumbnail_length > limits.max_thumbnail_bytes:
		_over("max_thumbnail_bytes", "the thumbnail is %d bytes, over the limit of %d" % [thumbnail_length, limits.max_thumbnail_bytes])
		return false
	return true


func _payload_within(limits: RSaveLimits) -> bool:
	if raw_length > limits.max_payload_bytes:
		_over("max_payload_bytes", "the payload decompresses to %d bytes, over the limit of %d" % [raw_length, limits.max_payload_bytes])
		return false
	return true


func _check_head_hash(head: PackedByteArray, ext: PackedByteArray) -> bool:
	if _head_hash(head, meta_bytes, thumbnail, ext) != header_sha256:
		_failed(RSaveError.Code.HEADER_CORRUPT, "the header, metadata or thumbnail do not match their SHA-256")
		return false
	# The header is now known to be what a writer wrote; what it says can be trusted.
	if container_version != VERSION:
		_failed(RSaveError.Code.UNSUPPORTED_CONTAINER, "container version %d (this library reads %d)" % [container_version, VERSION])
		return false
	if encoding != Encoding.BINARY and encoding != Encoding.JSON:
		_failed(RSaveError.Code.UNSUPPORTED_CONTAINER, "unknown payload encoding %d" % encoding)
		return false
	if compression < Compression.NONE or compression > Compression.GZIP:
		_failed(RSaveError.Code.UNSUPPORTED_CONTAINER, "unknown compression %d" % compression)
		return false
	if flags != 0:
		_failed(RSaveError.Code.UNSUPPORTED_CONTAINER, "unknown flags %d" % flags)
		return false
	if compression == Compression.NONE and raw_length != payload_length:
		_failed(RSaveError.Code.HEADER_CORRUPT, "an uncompressed payload with two different lengths")
		return false
	head_checked = true
	return true


func _finish_payload(stored: PackedByteArray, limits: RSaveLimits) -> void:
	if sha256(stored) != payload_sha256:
		_failed(RSaveError.Code.PAYLOAD_CORRUPT, "the payload does not match its SHA-256")
		return
	payload_checked = true
	# Refused before decompression: the stated length is what the decompressor would allocate.
	if not _payload_within(limits):
		return
	if compression == Compression.NONE:
		raw_payload = stored
		return
	if stored.is_empty() or raw_length == 0:
		_failed(RSaveError.Code.DECOMPRESS_FAILED, "an empty compressed payload")
		return
	raw_payload = stored.decompress(raw_length, godot_mode(compression))
	if raw_payload.size() != raw_length:
		var got := raw_payload.size()
		raw_payload = PackedByteArray()
		_failed(RSaveError.Code.DECOMPRESS_FAILED, "the payload decompressed to %d bytes, not %d" % [got, raw_length])


func _failed(code: int, detail: String) -> RSaveContainer:
	error = code
	error_detail = detail
	return self


func _over(limit: String, detail: String) -> RSaveContainer:
	over_limit = limit
	return _failed(RSaveError.Code.OVER_LIMITS, detail)
