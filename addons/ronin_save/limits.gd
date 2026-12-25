class_name RSaveLimits
extends RefCounted
## Size and depth limits applied to every file before it is read. They bound the memory and time a
## damaged or hostile file can cost: a file larger than [member max_file_bytes] is refused before a
## byte is read, a payload that claims to decompress past [member max_payload_bytes] is refused before
## decompression, and the decoder stops at [member max_depth] and [member max_values].

## Largest file read or written, in bytes.
var max_file_bytes: int = 256 * 1024 * 1024
## Largest payload after decompression, in bytes.
var max_payload_bytes: int = 256 * 1024 * 1024
## Largest metadata section, in bytes (title, times, versions, the game's own summary).
var max_meta_bytes: int = 64 * 1024
## Largest thumbnail, in bytes of PNG.
var max_thumbnail_bytes: int = 2 * 1024 * 1024
## Deepest nesting of arrays and dictionaries.
var max_depth: int = 64
## Most values one decode may produce (a packed array counts as one).
var max_values: int = 4_000_000
